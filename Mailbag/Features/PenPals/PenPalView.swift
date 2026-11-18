import SwiftUI
import SwiftData
import PhotosUI

/// One pen pal: every letter (and postcard) back and forth, newest first,
/// theirs on the left and yours on the right.
struct PenPalView: View {
    let penPal: PenPal

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var scanRequest: LetterScanRequest?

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
                header(letterCount: penPal.letters?.count ?? 0, cardCount: penPal.postcards?.count ?? 0)
                if case .yourTurn(let days) = status {
                    yourTurnBanner(days: days)
                        .padding(.top, 16)
                }
                PenPalDetailsCard(penPal: penPal)
                    .padding(.top, 16)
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
            ToolbarItem(placement: .principal) {
                if let first = items.last {
                    MonoLabel("Since \(first.exchange.date.formatted(.dateTime.month(.abbreviated).year()))")
                }
            }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        .sheet(isPresented: $editing) { PenPalEditView(penPal: penPal) }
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
        .letterScanFlow($scanRequest)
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

    private func header(letterCount: Int, cardCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(penPal.name)
                .mailbagFont(.title)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            MonoLabel([
                penPal.country.isEmpty ? nil : penPal.country,
                "\(letterCount) \(letterCount == 1 ? "letter" : "letters")",
                cardCount == 0 ? nil : "\(cardCount) \(cardCount == 1 ? "postcard" : "postcards")",
            ].compactMap { $0 }.joined(separator: " · "))
            if let average = Correspondence.averageTransitDays(penPal.exchanges) {
                Text("Letters take about \(average) \(average == 1 ? "day" : "days") in the post")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
    }

    private func yourTurnBanner(days: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                MonoLabel("Your turn", color: Palette.airmailRed)
                Text("\(penPal.firstName)’s letter came \(CorrespondenceStatus.ago(days))")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Scan my reply") {
                scanRequest = LetterScanRequest(penPal: penPal, direction: .sent)
            }
            .mailbagFont(.label)
            .foregroundStyle(Palette.paper)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Capsule().fill(Palette.airmailRed))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.airmailRed, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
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
        let firstLine = letter.transcript
            .split(whereSeparator: \.isNewline)
            .first.map(String.init) ?? ""
        return HStack(alignment: .top, spacing: 12) {
            PageStack(thumbnails: letter.pageThumbnails)
            VStack(alignment: .leading, spacing: 4) {
                MonoLabel("\(who) · \(date) · \(pages)\(transit)")
                if !firstLine.isEmpty {
                    Text(firstLine)
                        .mailbagFont(.message)
                        .foregroundStyle(isTheirs ? Palette.airmailBlue : Palette.ink)
                        .lineLimit(2)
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
            Button("Edit", systemImage: "pencil") { editing = true }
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

    private func delete(keepingPostcards: Bool) {
        for postcard in penPal.postcards ?? [] {
            if keepingPostcards {
                postcard.penPal = nil
            } else {
                modelContext.delete(postcard)
            }
        }
        modelContext.delete(penPal)
        try? modelContext.save()
        dismiss()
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
                images.append(ImageProcessing.normalized(image))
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
