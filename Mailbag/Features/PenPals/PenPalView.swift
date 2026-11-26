import SwiftUI
import SwiftData
import PhotosUI

/// One pen pal's letters: a slim header that opens their profile, then every
/// letter (and postcard) back and forth, newest first, theirs on the left and yours on the right.
struct PenPalView: View {
    let penPal: PenPal

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    /// Set when the pen pal is deleted (true keeps their postcards). We leave the screen
    /// first and only delete once it's gone, so nothing redraws from a deleted pen pal.
    @State private var pendingDelete: Bool?
    @State private var scanRequest: LetterScanRequest?
    /// Letters the AI reader couldn't summarise this time, so they aren't retried in a loop.
    @State private var summaryFailures: Set<PersistentIdentifier> = []

    // Scanning a postcard swapped with this pen pal
    @State private var scanningPostcard = false
    @State private var importingPostcard = false
    @State private var postcardImportItems: [PhotosPickerItem] = []
    @State private var scannedPostcard: [UIImage]?
    @State private var postcardDraft: ReviewDraft?
    @State private var rescanPostcard = false

    private enum Item: Identifiable {
        case letter(Letter)
        case postcard(Postcard)

        var id: PersistentIdentifier {
            switch self {
            case .letter(let letter): letter.persistentModelID
            case .postcard(let postcard): postcard.persistentModelID
            }
        }

        var exchange: Exchange {
            switch self {
            case .letter(let letter): letter.exchange
            case .postcard(let postcard): postcard.exchange
            }
        }
    }

    /// Newest first, like the mockup's timeline.
    private var items: [Item] {
        let letters = (penPal.letters ?? []).map(Item.letter)
        let postcards = (penPal.postcards ?? []).map(Item.postcard)
        return (letters + postcards).sorted { $0.exchange.date > $1.exchange.date }
    }

    var body: some View {
        let status = penPal.status()
        let items = self.items
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(status: status, since: items.last?.exchange.date)
                if items.isEmpty {
                    Text("Start with your own letter to \(penPal.firstName) or with theirs. Every letter lines up here, back and forth.")
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                        .padding(.horizontal, 16)
                } else {
                    timeline(items)
                        .padding(.top, 20)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Palette.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { scanBar(status: status) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        .confirmationDialog("Delete \(penPal.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            if (penPal.postcards ?? []).isEmpty {
                Button("Delete pen pal and letters", role: .destructive) { delete(keepingPostcards: false) }
            } else {
                Button("Delete, move postcards to the Mailbag", role: .destructive) { delete(keepingPostcards: true) }
                Button("Delete with postcards too", role: .destructive) { delete(keepingPostcards: false) }
            }
        } message: {
            Text("Their letters and every scanned page are deleted too.")
        }
        .onDisappear {
            guard let keepingPostcards = pendingDelete else { return }
            performDelete(keepingPostcards: keepingPostcards)
        }
        .letterScanFlow($scanRequest)
        .task(id: letterToSummarize?.persistentModelID) { await summarizeNextLetter() }
        .fullScreenCover(isPresented: $scanningPostcard, onDismiss: beginPostcardReview) {
            DocumentScanner(onFinish: { pages in
                scannedPostcard = pages
                scanningPostcard = false
            }, onCancel: {
                scanningPostcard = false
            })
        }
        .photosPicker(isPresented: $importingPostcard, selection: $postcardImportItems, maxSelectionCount: 2, matching: .images)
        .onChange(of: postcardImportItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPostcard(items) }
        }
        .sheet(item: $postcardDraft, onDismiss: restartPostcardScanIfRequested) { draft in
            ReviewView(draft: draft, onRetake: {
                rescanPostcard = true
                postcardDraft = nil
            })
        }
    }

    // MARK: Sections

    /// Small portrait, name, where they live and since when. Opens the profile.
    private func header(status: CorrespondenceStatus, since: Date?) -> some View {
        let location = PenPalLocation.text(address: penPal.address, country: penPal.country)
        let sinceText = since.map { "Since \($0.formatted(.dateTime.month(.abbreviated).year()))" }
        // By value, like every other push: the Mailbag's stack is driven by a path.
        return NavigationLink(value: PenPalProfileRoute(penPal: penPal, fromLetters: true)) {
            HStack(spacing: 12) {
                PenPalPortrait(penPal: penPal, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(penPal.name)
                        .mailbagFont(.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    if !location.isEmpty {
                        MonoLabel(location)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    if let sinceText {
                        MonoLabel(sinceText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let badge = status.badge {
                    StatusBadge(text: badge.text, color: badge.color)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.bottom, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens \(penPal.firstName)’s profile")
        }
        .buttonStyle(.plain)
    }

    private func timeline(_ items: [Item]) -> some View {
        let replyGaps = Dictionary(
            Correspondence.replyGaps(items.map(\.exchange)).map { ($0.after.date, $0.days) },
            uniquingKeysWith: { first, _ in first }
        )
        return VStack(spacing: 10) {
            MonoLabel("Newest first")
            ForEach(items) { item in
                let exchange = item.exchange
                let isTheirs = exchange.direction == .received
                Group {
                    switch item {
                    case .letter(let letter):
                        NavigationLink(value: letter) { letterCard(letter) }
                    case .postcard(let postcard):
                        NavigationLink(value: postcard) { postcardCard(postcard) }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: isTheirs ? .leading : .trailing)

                if exchange.direction == .sent, let gap = replyGaps[exchange.date] {
                    connector("Replied after \(gap) \(gap == 1 ? "day" : "days")")
                }
            }
        }
    }

    private func connector(_ text: String) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(.clear).frame(width: 40, height: 1)
                .overlay(Rectangle().stroke(Palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            MonoLabel(text)
            Rectangle().fill(.clear).frame(width: 40, height: 1)
                .overlay(Rectangle().stroke(Palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func letterCard(_ letter: Letter) -> some View {
        let isTheirs = letter.direction == .received
        let who = isTheirs ? "From \(penPal.firstName)" : "You"
        let date = letter.date.formatted(.dateTime.month(.abbreviated).day())
        let pages = "\(letter.pageCount) pp"
        let transit = Correspondence.transitDays(letter.exchange).map { " · \($0)d en route" } ?? ""
        let firstLine = letter.summary.isEmpty
            ? letter.transcript.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            : letter.summary
        return HStack(alignment: .top, spacing: 12) {
            PageStack(thumbnails: letter.pageThumbnails)
            VStack(alignment: .leading, spacing: 4) {
                MonoLabel("\(who) · \(date) · \(pages)\(transit)")
                if !firstLine.isEmpty {
                    Text(firstLine)
                        .mailbagFont(.message)
                        .foregroundStyle(isTheirs ? Palette.airmailBlue : Palette.ink)
                        // A summary is shown whole, the card growing to fit; a first line is cut at two.
                        .lineLimit(letter.summary.isEmpty ? 2 : nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: 300)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isTheirs ? Palette.hairline : Palette.rule, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(isTheirs ? "Letter from \(penPal.firstName)" : "Your letter"), \(letter.date.formatted(date: .long, time: .omitted)), \(letter.pageCount) \(letter.pageCount == 1 ? "page" : "pages")")
    }

    private func postcardCard(_ postcard: Postcard) -> some View {
        let isTheirs = postcard.direction == .received
        return HStack(spacing: 12) {
            PostcardTileImage(image: postcard.thumbnailData.flatMap(UIImage.init(data:)))
                .frame(width: 72)
                .rotationEffect(.degrees(isTheirs ? -2 : 2))
            VStack(alignment: .leading, spacing: 4) {
                MonoLabel("\(isTheirs ? "Postcard from \(penPal.firstName)" : "Your postcard") · \(postcard.date.formatted(.dateTime.month(.abbreviated).day()))")
                if !postcard.message.isEmpty {
                    Text(postcard.message)
                        .mailbagFont(.message)
                        .foregroundStyle(isTheirs ? Palette.airmailBlue : Palette.ink)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: 300)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var moreMenu: some View {
        Menu {
            Button("Scan a postcard", systemImage: "camera") { startPostcardScan() }
            Button("Import my letter from Photos", systemImage: "photo.on.rectangle") {
                scanRequest = LetterScanRequest(penPal: penPal, direction: .sent, fromPhotos: true)
            }
            Button("Import their letter from Photos", systemImage: "photo.on.rectangle") {
                scanRequest = LetterScanRequest(penPal: penPal, direction: .received, fromPhotos: true)
            }
            Button(penPal.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox") {
                penPal.isArchived.toggle()
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }

    /// Two scan buttons, mine and theirs, so the direction is always a clear choice.
    /// The likelier one is red: yours when it's your turn or nothing has been sent yet.
    private func scanBar(status: CorrespondenceStatus) -> some View {
        let mineIsLikelier: Bool = {
            switch status {
            case .yourTurn, .new: true
            case .onItsWay, .quiet: false
            }
        }()
        return HStack(spacing: 12) {
            scanButton("My letter", direction: .sent, primary: mineIsLikelier,
                       accessibilityLabel: "Scan my letter to \(penPal.firstName)")
            scanButton("Their letter", direction: .received, primary: !mineIsLikelier,
                       accessibilityLabel: "Scan \(penPal.firstName)’s letter")
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.paper.opacity(0.94))
    }

    @ViewBuilder
    private func scanButton(_ title: String, direction: PostcardDirection, primary: Bool, accessibilityLabel: String) -> some View {
        let button = Button {
            scanRequest = LetterScanRequest(penPal: penPal, direction: direction)
        } label: {
            Label(title, systemImage: "camera")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityLabel(accessibilityLabel)
        if primary {
            button.buttonStyle(PrimaryButtonStyle())
        } else {
            button.buttonStyle(OutlineButtonStyle())
        }
    }

    // MARK: Actions

    /// The newest letter whose summary is missing or out of date, if any.
    private var letterToSummarize: Letter? {
        (penPal.letters ?? [])
            .filter { !summaryFailures.contains($0.persistentModelID) }
            .filter { LetterSummary.needsSummary(transcript: $0.transcript, fingerprint: $0.summaryFingerprint) }
            .max { $0.date < $1.date }
    }

    /// Asks the AI reader (when one is set up in Settings) for a one-sentence summary of
    /// one letter. Saving it changes `letterToSummarize`, which runs this again for the next.
    private func summarizeNextLetter() async {
        guard let letter = letterToSummarize, let reader = AIReader.configured() else { return }
        let transcript = letter.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let summary = try await reader.summarizeLetter(transcript, direction: letter.direction, penPalName: penPal.firstName)
            guard !Task.isCancelled, letter.transcript.trimmingCharacters(in: .whitespacesAndNewlines) == transcript else { return }
            if summary.isEmpty {
                summaryFailures.insert(letter.persistentModelID)
                return
            }
            letter.summary = summary
            letter.summaryFingerprint = LetterSummary.fingerprint(transcript)
            modelContext.saveReportingFailure()
        } catch {
            guard !Task.isCancelled else { return }
            summaryFailures.insert(letter.persistentModelID)
        }
    }

    private func delete(keepingPostcards: Bool) {
        pendingDelete = keepingPostcards
        dismiss()
    }

    private func performDelete(keepingPostcards: Bool) {
        for postcard in penPal.postcards ?? [] {
            if keepingPostcards {
                postcard.penPal = nil
            } else {
                modelContext.delete(postcard)
            }
        }
        modelContext.delete(penPal)
        modelContext.saveReportingFailure()
    }

    private func startPostcardScan() {
        if DocumentScanner.isSupported {
            scanningPostcard = true
        } else {
            importingPostcard = true
        }
    }

    private func beginPostcardReview() {
        guard let pages = scannedPostcard, let front = pages.first else { return }
        scannedPostcard = nil
        let draft = ReviewDraft(front: front, back: pages.dropFirst().first)
        draft.penPal = penPal
        postcardDraft = draft
    }

    private func importPostcard(_ items: [PhotosPickerItem]) async {
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                // Redrawn upright off the main actor, so the screen doesn't stall.
                images.append(await Task.detached(priority: .userInitiated) { ImageProcessing.normalized(image) }.value)
            }
        }
        postcardImportItems = []
        scannedPostcard = images.isEmpty ? nil : images
        beginPostcardReview()
    }

    private func restartPostcardScanIfRequested() {
        guard rescanPostcard else { return }
        rescanPostcard = false
        startPostcardScan()
    }
}
