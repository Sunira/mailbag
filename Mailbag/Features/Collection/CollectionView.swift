import SwiftUI
import SwiftData
import PhotosUI

enum CollectionFilter: String, CaseIterable, Hashable {
    case received, sent, travelling

    var title: String { rawValue.capitalized }

    func includes(_ postcard: Postcard) -> Bool {
        switch self {
        case .received: postcard.direction == .received
        // Each card lives on exactly one page: Sent means it has arrived.
        case .sent: postcard.direction == .sent && postcard.isRegistered
        case .travelling: postcard.direction == .sent && !postcard.isRegistered
        }
    }

    /// The one group a card belongs to, for "Move to" menus.
    /// Travelling is a sent card that hasn't arrived yet; Sent here means it has arrived.
    static func group(of postcard: Postcard) -> CollectionFilter {
        switch (postcard.direction, postcard.isRegistered) {
        case (.received, _): .received
        case (.sent, true): .sent
        case (.sent, false): .travelling
        }
    }

    /// Re-files a misgrouped card. Changing direction clears the registered/arrived
    /// flag, because it means something different for received and sent cards.
    func move(_ postcard: Postcard) {
        switch self {
        case .received:
            if postcard.direction != .received { postcard.isRegistered = false }
            postcard.direction = .received
        case .sent:
            postcard.direction = .sent
            postcard.isRegistered = true
        case .travelling:
            postcard.direction = .sent
            postcard.isRegistered = false
        }
    }

    var moveSystemImage: String {
        switch self {
        case .received: "tray.and.arrow.down"
        case .sent: "paperplane"
        case .travelling: "airplane"
        }
    }
}

/// The Mailbag's pages: the three card groups, then the stamps cut from their backs.
enum MailbagPage: String, CaseIterable, Hashable {
    case received, sent, travelling, stamps

    var title: String { rawValue.capitalized }

    /// The card group this page shows; nil for the Stamps page.
    var filter: CollectionFilter? {
        switch self {
        case .received: .received
        case .sent: .sent
        case .travelling: .travelling
        case .stamps: nil
        }
    }
}

/// "Move to" menu items for a postcard, shared by the grid's context menu and the Postcard screen.
struct MoveToGroupMenuItems: View {
    let postcard: Postcard
    @Query(filter: #Predicate<PenPal> { !$0.isArchived }, sort: \PenPal.name) private var penPals: [PenPal]

    var body: some View {
        // A pen pal card isn't on any Mailbag page; moving it to one takes it back from the pen pal.
        let current: CollectionFilter? = postcard.penPal == nil ? CollectionFilter.group(of: postcard) : nil
        ForEach(CollectionFilter.allCases, id: \.self) { group in
            Button {
                withAnimation(.snappy) {
                    postcard.penPal = nil
                    group.move(postcard)
                }
            } label: {
                Label(group == current ? "\(group.title) (current)" : group.title, systemImage: group.moveSystemImage)
            }
            .disabled(group == current)
        }
        if !penPals.isEmpty {
            Menu("Pen pal", systemImage: "envelope") {
                ForEach(penPals) { penPal in
                    Button {
                        withAnimation(.snappy) { postcard.penPal = penPal }
                    } label: {
                        Text(postcard.penPal == penPal ? "\(penPal.name) (current)" : penPal.name)
                    }
                    .disabled(postcard.penPal == penPal)
                }
            }
        }
    }
}

/// Screen 1 of the design: the Mailbag.
struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    /// Cards swapped with a pen pal live only on that pen pal's screen.
    @Query(filter: #Predicate<Postcard> { $0.penPal == nil }, sort: \Postcard.date, order: .reverse) private var postcards: [Postcard]

    @State private var page: MailbagPage = .received
    /// True while saved cards are being searched for stamps they don't have yet.
    @State private var isFindingStamps = false
    @AppStorage(AppSettings.showSentStamps) private var showSentStamps = false
    @State private var isSearching = false
    @State private var searchText = ""

    // Scan → Review flow
    @State private var isScanning = false
    @State private var scannedPages: [UIImage]?
    @State private var draft: ReviewDraft?
    @State private var rescanAfterReview = false

    @State private var editingPostcard: Postcard?
    @State private var showingSettings = false
    /// Pen pals is pushed by value, not `isPresented`, so the pen pal and letter
    /// screens pushed from it stay on the stack instead of popping straight back.
    @State private var path = NavigationPath()
    /// Everything pushed here goes through `path`: mixing `isPresented` destinations with a
    /// path-driven stack sends SwiftUI into an endless update loop (the app froze on the map).
    private enum Route: Hashable { case penPals, countries }
    @Query(filter: #Predicate<PenPal> { !$0.isArchived }) private var penPals: [PenPal]

    /// Pen pals whose letter you haven't answered yet, for the badge on the envelope button.
    private var repliesOwed: Int {
        let now = Date.now
        return penPals.filter { $0.status(now: now).section == .yourTurn }.count
    }
    /// Set by the new-country moment's "See the map", acted on once Review closes.
    @State private var showMapAfterReview = false

    // Collapsing header: how far each page is scrolled, and the label's natural height.
    @State private var scrollOffsets: [MailbagPage: CGFloat] = [:]
    @State private var eyebrowHeight: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Scroll distance over which the header goes from full size to the slim bar.
    private static let collapseDistance: CGFloat = 90

    /// 0 = full header, 1 = slim bar. Follows whichever page is showing.
    private var collapse: CGFloat {
        min(1, max(0, (scrollOffsets[page] ?? 0) / Self.collapseDistance))
    }

    private func lerp(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * collapse }

    // Import fallback (and the only option in the Simulator, which has no document camera)
    @State private var isImporting = false
    @State private var importItems: [PhotosPickerItem] = []

    private static let tilts: [Double] = [-1.5, 1.2, 0.8, -1, 1.6, -0.6]

    private func postcards(on page: CollectionFilter) -> [Postcard] {
        postcards.filter { page.includes($0) && matchesSearch($0) }
    }

    /// Every stamp, newest card first, for the Stamps page: from cards sent to you,
    /// plus your own sent cards' stamps when that's turned on in Settings.
    private var stamps: [Stamp] {
        postcards
            .filter { (showSentStamps || $0.direction == .received) && matchesSearch($0) }
            .flatMap(\.sortedStamps)
    }

    private func matchesSearch(_ card: Postcard) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return query.isEmpty
            || card.country.localizedCaseInsensitiveContains(query)
            || card.postcrossingID.localizedCaseInsensitiveContains(query)
    }

    /// Cards saved before stamps were kept (or whose search never ran) get searched once.
    private func findMissingStamps() async {
        let cards = postcards.filter { !$0.stampsSearched && $0.backImageData != nil }
        guard !cards.isEmpty else { return }
        isFindingStamps = true
        for card in cards {
            guard !Task.isCancelled else { break }
            await card.findStamps()
        }
        isFindingStamps = false
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(alignment: .leading, spacing: 0) {
                AirmailStripe().frame(height: 8)
                header
                if isSearching { searchField }
                pills
                Divider().overlay(Palette.hairline)

                TabView(selection: $page) {
                    ForEach(MailbagPage.allCases, id: \.self) { page in
                        ScrollView {
                            if let filter = page.filter {
                                let cards = postcards(on: filter)
                                if cards.isEmpty {
                                    emptyState(for: filter)
                                } else {
                                    grid(cards)
                                        .padding(.top, 20)
                                }
                            } else {
                                StampsPage(stamps: stamps, isSearching: !searchText.isEmpty, isLooking: isFindingStamps)
                            }
                        }
                        .onScrollGeometryChange(for: CGFloat.self) { geometry in
                            geometry.contentOffset.y + geometry.contentInsets.top
                        } action: { _, offset in
                            // Only the first stretch of scrolling moves the header, so stop
                            // updating past it: otherwise the whole screen (pen pal badge
                            // included) is recomputed on every frame of a scroll.
                            let clamped = min(max(offset, 0), Self.collapseDistance)
                            if scrollOffsets[page] != clamped { scrollOffsets[page] = clamped }
                        }
                        .tag(page)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .background(Palette.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { scanBar }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Postcard.self) { PostcardDetailView(postcard: $0) }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .penPals: PenPalsView()
                case .countries: CountriesView()
                }
            }
            .navigationDestination(for: PenPal.self) { PenPalView(penPal: $0) }
            .navigationDestination(for: Letter.self) { LetterView(letter: $0) }
            .navigationDestination(for: PenPalProfileRoute.self) { PenPalProfileView(penPal: $0.penPal, fromLetters: $0.fromLetters) }
        }
        .fullScreenCover(isPresented: $isScanning, onDismiss: beginReviewOfScan) {
            DocumentScanner(onFinish: { pages in
                scannedPages = pages
                isScanning = false
            }, onCancel: {
                isScanning = false
            })
        }
        .sheet(item: $draft, onDismiss: restartScanIfRequested) { draft in
            ReviewView(draft: draft, onRetake: {
                rescanAfterReview = true
                self.draft = nil
            }, onShowMap: {
                showMapAfterReview = true
            })
        }
        .sheet(item: $editingPostcard) { postcard in
            EditPostcardView(postcard: postcard) {
                modelContext.delete(postcard)
                modelContext.saveReportingFailure()
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .task(id: postcards.count) { await findMissingStamps() }
        .photosPicker(isPresented: $isImporting, selection: $importItems, maxSelectionCount: 2, matching: .images)
        .onChange(of: importItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPhotos(items) }
        }
    }

    // MARK: Sections

    /// Full masthead at the top of a page; shrinks into a slim bar as the page scrolls.
    private var header: some View {
        let wordmarkScale = lerp(1, 0.46)  // 52pt → about 24pt
        return HStack(alignment: .top, spacing: lerp(10, 4)) {
            VStack(alignment: .leading, spacing: lerp(6, 0)) {
                MonoLabel("Postcard scanner")
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { eyebrowHeight = $0 }
                    .frame(height: eyebrowHeight * (1 - collapse), alignment: .top)
                    .opacity(1 - collapse * 1.6)
                    .clipped()
                    .accessibilityHidden(collapse > 0.5)
                Text("Mailbag")
                    .font(MailbagTextStyle.wordmark.font(for: dynamicTypeSize, scale: wordmarkScale))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)  // room for four buttons, at large text sizes too
                    .padding(.top, lerp(0, 6))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            CircleIconButton(
                systemName: "envelope",
                accessibilityLabel: repliesOwed == 0 ? "Pen pals" : "Pen pals, \(repliesOwed) waiting on your reply",
                visualSize: lerp(44, 32)
            ) {
                path.append(Route.penPals)
            }
            .overlay(alignment: .topTrailing) {
                if repliesOwed > 0 {
                    Text("\(repliesOwed)")
                        .mailbagFont(.mono)
                        .foregroundStyle(Palette.card)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(Palette.airmailRed))
                        .offset(x: -2, y: 2)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, lerp(4, 0))
            CircleIconButton(systemName: "globe.europe.africa", accessibilityLabel: "Countries map", visualSize: lerp(44, 32)) {
                path.append(Route.countries)
            }
            .padding(.top, lerp(4, 0))
            CircleIconButton(systemName: "gearshape", accessibilityLabel: "Settings", visualSize: lerp(44, 32)) {
                showingSettings = true
            }
            .padding(.top, lerp(4, 0))
            CircleIconButton(
                systemName: isSearching ? "xmark" : "magnifyingglass",
                accessibilityLabel: isSearching ? "Close search" : "Search your postcards",
                visualSize: lerp(44, 32)
            ) {
                withAnimation(.snappy) {
                    isSearching.toggle()
                    if !isSearching { searchText = "" }
                }
            }
            .padding(.top, lerp(4, 0))
        }
        .padding(.leading, 24)
        .padding(.trailing, lerp(24, 16))
        .padding(.top, lerp(28, 6))
        .padding(.bottom, lerp(12, 4))
    }


    /// Tapping a pill slides to its page; swiping between pages moves the pill.
    /// Four pills don't fit across a phone, so the row scrolls to keep the current one in view.
    private var pills: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                PillPicker(options: MailbagPage.allCases, selection: $page.animation(.snappy)) { $0.title }
                    .padding(.horizontal, 24)
            }
            .padding(.top, 8)
            .padding(.bottom, 12)
            .onChange(of: page) { _, newPage in
                withAnimation(.snappy) { proxy.scrollTo(newPage, anchor: .center) }
            }
        }
    }

    private var searchField: some View {
        TextField("Country or postcard ID", text: $searchText)
            .mailbagFont(.body)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .fieldChrome()
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func grid(_ cards: [Postcard]) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)],
            spacing: 22
        ) {
            ForEach(Array(cards.enumerated()), id: \.element.persistentModelID) { index, postcard in
                NavigationLink(value: postcard) {
                    PostcardTile(postcard: postcard, tilt: Self.tilts[index % Self.tilts.count])
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit", systemImage: "pencil") {
                        editingPostcard = postcard
                    }
                    Menu("Move to", systemImage: "arrow.right.arrow.left") {
                        MoveToGroupMenuItems(postcard: postcard)
                    }
                    RotateMenu(postcard: postcard)
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        modelContext.delete(postcard)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }

    private func emptyState(for page: CollectionFilter) -> some View {
        VStack(spacing: 10) {
            Text(searchText.isEmpty ? emptyTitle(for: page) : "Nothing matches that")
                .mailbagFont(.hint)
                .foregroundStyle(Palette.ink)
            Text(searchText.isEmpty ? emptyHint(for: page) : "Try another country or ID, or swipe to another page.")
                .mailbagFont(.body)
                .foregroundStyle(Palette.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 60)
    }

    private func emptyTitle(for page: CollectionFilter) -> String {
        switch page {
        case .received: "Your mailbag is empty"
        case .sent: "Nothing has arrived yet"
        case .travelling: "Nothing in transit"
        }
    }

    private func emptyHint(for page: CollectionFilter) -> String {
        switch page {
        case .received: "Scan the picture side first, then the back. We’ll read the postcard ID for you."
        case .sent: "Sent cards land here once you mark them as arrived."
        case .travelling: "Cards you’ve sent wait here until they arrive."
        }
    }

    private var scanBar: some View {
        HStack(spacing: 12) {
            Button {
                isImporting = true
            } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Palette.paper))
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Import from Photos")

            Button(action: startScan) {
                Label("Scan a postcard", systemImage: "camera")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.paper.opacity(0.94))
    }

    // MARK: Flow

    private func startScan() {
        if DocumentScanner.isSupported {
            isScanning = true
        } else {
            isImporting = true
        }
    }

    private func beginReviewOfScan() {
        guard let pages = scannedPages, let front = pages.first else { return }
        scannedPages = nil
        draft = ReviewDraft(front: front, back: pages.dropFirst().first)
    }

    private func restartScanIfRequested() {
        if showMapAfterReview {
            showMapAfterReview = false
            path.append(Route.countries)
            return
        }
        guard rescanAfterReview else { return }
        rescanAfterReview = false
        startScan()
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                // Redrawn upright off the main actor, so the screen doesn't stall.
                images.append(await Task.detached(priority: .userInitiated) { ImageProcessing.normalized(image) }.value)
            }
        }
        importItems = []
        guard let front = images.first else { return }
        draft = ReviewDraft(front: front, back: images.dropFirst().first)
    }
}

private struct PostcardTile: View {
    let postcard: Postcard
    let tilt: Double
    @State private var thumbnail: UIImage?

    /// A received card that hasn't been registered on Postcrossing yet.
    private var needsRegistering: Bool {
        postcard.direction == .received && !postcard.isRegistered
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PostcardTileImage(image: thumbnail)
                .shadow(color: Palette.ink.opacity(0.28), radius: 7, y: 6)
                .overlay(alignment: .bottomTrailing) {
                    if needsRegistering {
                        UnregisteredStamp()
                            .offset(x: 4, y: -10)
                    }
                }
                .rotationEffect(.degrees(tilt))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(postcard.country.isEmpty ? "Somewhere" : postcard.country)
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(postcard.postcrossingID)
                    .mailbagFont(.mono)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(needsRegistering ? "Unregistered" : "")
        .task(id: postcard.thumbnailData) {
            thumbnail = postcard.thumbnailData.flatMap(UIImage.init(data:))
        }
    }
}

/// Red ink stamp on a tile whose card still needs registering. It's the counterpart
/// of the green "Registered" stamp on the Postcard screen.
private struct UnregisteredStamp: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text("Unregistered")
            .textCase(.uppercase)
            .font(MailbagTextStyle.mono.font(for: dynamicTypeSize, scale: 0.85))
            .tracking(1.4)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Palette.airmailRed)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Palette.card.opacity(0.88)))
            .overlay(Capsule().strokeBorder(Palette.airmailRed, lineWidth: 1.5))
            .rotationEffect(.degrees(-6))
            .accessibilityHidden(true)  // the tile reads it as its value
    }
}

/// "Rotate" submenu for the grid's context menu: each side, either direction.
private struct RotateMenu: View {
    let postcard: Postcard

    var body: some View {
        Menu("Rotate", systemImage: "rotate.right") {
            ForEach(PostcardSide.allCases, id: \.self) { side in
                if postcard.imageData(for: side) != nil {
                    Section(side.title) {
                        Button("Rotate \(side.title.lowercased()) left", systemImage: "rotate.left") {
                            Task { await postcard.rotate(side, quarterTurns: -1) }
                        }
                        Button("Rotate \(side.title.lowercased()) right", systemImage: "rotate.right") {
                            Task { await postcard.rotate(side, quarterTurns: 1) }
                        }
                    }
                }
            }
        }
    }
}
