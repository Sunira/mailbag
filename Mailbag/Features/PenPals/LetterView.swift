import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// One letter: swipe through its pages, see the envelope, read and edit the transcript.
struct LetterView: View {
    @Bindable var letter: Letter

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var pageIndex = 0
    @State private var zooming: ZoomTarget?
    @State private var confirmingDelete = false
    /// Set when the letter is deleted: we leave the screen first and only delete once
    /// it's gone, so nothing redraws from a deleted letter.
    @State private var isDeleting = false
    @State private var editingDates = false
    @FocusState private var transcriptFocused: Bool
    @State private var reordering = false
    @State private var confirmingReread = false
    /// Who is reading the letter again ("Claude", or "this iPhone"), while it's happening.
    @State private var rereadingWith: String?
    @State private var rereadError: String?
    /// "Claude" or "OpenAI" when AI reading is set up in Settings, otherwise the iPhone itself.
    /// Looked up when the screen appears, not on every redraw (it reads the Keychain).
    @State private var rereadProviderName = "this iPhone"

    private struct ZoomTarget: Identifiable {
        let id = UUID()
        let images: [UIImage]
        let start: Int
        let titles: [String]
    }

    private var pages: [LetterPage] { letter.sortedPages }
    private var name: String { letter.penPal?.firstName ?? "your pen pal" }

    var body: some View {
        let pages = self.pages
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                pager(pages)
                filmstrip(pages)
                    .padding(.top, 12)

                VStack(alignment: .leading, spacing: 6) {
                    Text(letter.direction == .received ? "From \(name)" : "To \(name)")
                        .mailbagFont(.title)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    MonoLabel(dateLine)
                    Button("Change dates") { editingDates = true }
                        .mailbagFont(.label)
                        .foregroundStyle(Palette.airmailBlue)
                        .frame(minHeight: 44)
                }
                .padding(.top, 20)

                transcript
                    .padding(.top, 12)

                if letter.direction == .received {
                    LetterDetailsSection(letter: letter)
                        .padding(.top, 16)
                }

                if letter.direction == .sent, letter.receivedDate == nil {
                    Button("Mark as arrived today") {
                        letter.receivedDate = .now
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .background(Palette.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear { rereadProviderName = AIReader.configured()?.provider.title ?? "this iPhone" }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                MonoLabel("\(letter.pageCount) \(letter.pageCount == 1 ? "page" : "pages")", color: Palette.ink)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // The stored JPEG is shared as it is, so nothing is decoded until it's used.
                    if let share = currentPageShare {
                        ShareLink(item: share, preview: SharePreview(share.title, image: share.preview)) {
                            Label("Share this page", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Rotate this page", systemImage: "rotate.right") {
                        Task { await rotateCurrentPage() }
                    }
                    if letter.pageCount > 1 {
                        Button("Reorder pages", systemImage: "arrow.up.arrow.down") { reordering = true }
                    }
                    Button("Read again with \(rereadProviderName)", systemImage: "text.viewfinder") {
                        if letter.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Task { await reread() }
                        } else {
                            confirmingReread = true
                        }
                    }
                    .disabled(rereadingWith != nil)
                    Divider()
                    Button("Delete letter", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .disabled(rereadingWith != nil)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { transcriptFocused = false }
            }
        }
        .confirmationDialog("Delete this letter?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete letter and pages", role: .destructive) {
                isDeleting = true
                dismiss()
            }
        } message: {
            Text("Every scanned page of it is deleted too.")
        }
        .confirmationDialog("Read the letter again?", isPresented: $confirmingReread, titleVisibility: .visible) {
            Button("Read again with \(rereadProviderName)") { Task { await reread() } }
        } message: {
            Text("The transcript is replaced with a fresh reading, including any changes you made to it.")
        }
        .sheet(isPresented: $reordering) {
            ReorderPagesView(letter: letter)
        }
        .fullScreenCover(item: $zooming) { target in
            PageZoomViewer(images: target.images, titles: target.titles, index: target.start)
        }
        .sheet(isPresented: $editingDates) {
            LetterDatesView(letter: letter)
                .presentationDetents([.medium])
        }
        .onDisappear {
            guard isDeleting else { return }
            modelContext.delete(letter)
            modelContext.saveReportingFailure()
        }
    }

    private var dateLine: String {
        let direction = letter.direction == .received ? "Received" : "Sent"
        var parts = ["\(direction) · \(letter.date.formatted(date: .abbreviated, time: .omitted))"]
        if let days = Correspondence.transitDays(letter.exchange) {
            parts.append("\(days) \(days == 1 ? "day" : "days") en route")
        } else if letter.direction == .sent, letter.receivedDate == nil {
            parts.append("Not arrived yet")
        }
        return parts.joined(separator: " · ")
    }

    private var currentPageShare: SharedPage? {
        let pages = self.pages
        guard pages.indices.contains(pageIndex), let data = pages[pageIndex].imageData else { return nil }
        let preview = pages[pageIndex].thumbnail.map(Image.init(uiImage:)) ?? Image(systemName: "doc")
        return SharedPage(data: data, title: "Page \(pageIndex + 1)", preview: preview)
    }

    // MARK: Sections

    private func pager(_ pages: [LetterPage]) -> some View {
        TabView(selection: $pageIndex) {
            ForEach(Array(pages.enumerated()), id: \.element.persistentModelID) { index, page in
                PageImage(page: page)
                    .rotationEffect(.degrees(index.isMultiple(of: 2) ? -1.5 : 1.2))
                    .padding(.horizontal, 36)
                    .padding(.vertical, 18)
                    .onTapGesture { zoom(from: index) }
                    .accessibilityLabel("Page \(index + 1) of \(pages.count)")
                    .accessibilityHint("Opens it full screen")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { zoom(from: index) }
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 420)
        .overlay(alignment: .bottom) {
            if pages.count > 1 {
                MonoLabel("Page \(pageIndex + 1) of \(pages.count)", color: Palette.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Palette.paper)
            }
        }
    }

    /// Centred when every thumbnail fits; otherwise it scrolls sideways and keeps
    /// the current page in view, so a long letter never widens the screen.
    private func filmstrip(_ pages: [LetterPage]) -> some View {
        ViewThatFits(in: .horizontal) {
            filmstripRow(pages)
                .frame(maxWidth: .infinity)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    filmstripRow(pages)
                        .padding(.horizontal, 2)
                }
                .onAppear { proxy.scrollTo(pageIndex, anchor: .center) }
                .onChange(of: pageIndex) { _, index in
                    withAnimation(.snappy) { proxy.scrollTo(index, anchor: .center) }
                }
            }
        }
    }

    private func filmstripRow(_ pages: [LetterPage]) -> some View {
        HStack(spacing: 10) {
            ForEach(Array(pages.enumerated()), id: \.element.persistentModelID) { index, page in
                let isCurrent = index == pageIndex
                Button {
                    withAnimation(.snappy) { pageIndex = index }
                } label: {
                    Group {
                        if let thumbnail = page.thumbnail {
                            Image(uiImage: thumbnail).resizable().scaledToFill()
                        } else {
                            Palette.card
                        }
                    }
                    .frame(width: 40, height: 54)
                    .clipped()
                    .overlay(Rectangle().strokeBorder(isCurrent ? Palette.ink : Palette.rule, lineWidth: isCurrent ? 2 : 1.5))
                    .frame(minWidth: 44, minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(index + 1)")
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                .id(index)
            }
            if letter.envelopeFrontData != nil {
                Button(action: zoomEnvelope) {
                    MonoLabel("Env", color: Palette.ink)
                        .frame(width: 64, height: 46)
                        .background(AirmailFrame { Color.clear })
                        .frame(minHeight: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Envelope")
                .accessibilityHint("Opens the envelope full screen")
            }
        }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                MonoLabel("Transcript")
                Spacer()
                if let rereadingWith {
                    ProgressView().controlSize(.small)
                    MonoLabel("Reading with \(rereadingWith)")
                } else {
                    MonoLabel("Tap to edit")
                }
            }
            if let rereadError {
                Text(rereadError)
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.airmailRed)
            }
            TextField("Nothing read yet. Type it here if you like.", text: $letter.transcript, axis: .vertical)
                // Locked while it's being read again, since the new reading replaces it.
                .disabled(rereadingWith != nil)
                .mailbagFont(.message)
                .foregroundStyle(letter.direction == .received ? Palette.airmailBlue : Palette.ink)
                .focused($transcriptFocused)
                .accessibilityLabel("Transcript")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    // MARK: Actions

    private func zoom(from index: Int) {
        let images = pages.compactMap { $0.imageData.flatMap(UIImage.init(data:)) }
        guard !images.isEmpty else { return }
        zooming = ZoomTarget(images: images, start: min(index, images.count - 1), titles: images.indices.map { "Page \($0 + 1)" })
    }

    private func zoomEnvelope() {
        let sides = [letter.envelopeFrontData, letter.envelopeBackData].compactMap { $0.flatMap(UIImage.init(data:)) }
        guard !sides.isEmpty else { return }
        zooming = ZoomTarget(images: sides, start: 0, titles: ["Envelope front", "Envelope back"])
    }

    /// Reads every page again with whatever Settings has chosen, and replaces the transcript.
    private func reread() async {
        transcriptFocused = false
        let pages = self.pages
        let reader = AIReader.configured()
        let providerName = reader?.provider.title ?? "this iPhone"
        rereadingWith = providerName
        rereadError = nil
        defer { rereadingWith = nil }

        let datas = pages.map(\.imageData)
        let images = await Task.detached(priority: .userInitiated) { datas.compactMap { $0.flatMap(UIImage.init(data:)) } }.value
        guard !images.isEmpty, images.count == pages.count else {
            rereadError = "Some pages couldn’t be opened, so the letter wasn’t read again."
            return
        }
        let texts: [String]
        if let reader {
            do {
                texts = try await LetterReader.withAI(images, reader: reader)
            } catch {
                rereadError = "\(providerName) couldn’t read it: \(error.localizedDescription) The transcript wasn’t changed."
                return
            }
        } else {
            texts = await LetterReader.onDevice(images)
        }
        for (page, text) in zip(pages, texts) { page.recognizedText = text }
        letter.transcript = LetterText.transcript(fromPages: texts).trimmingCharacters(in: .whitespacesAndNewlines)
        modelContext.saveReportingFailure()
    }

    private func rotateCurrentPage() async {
        let pages = self.pages
        guard pages.indices.contains(pageIndex), let data = pages[pageIndex].imageData else { return }
        let page = pages[pageIndex]
        let maxEdge = ScanSize.current.longEdge
        let (stored, thumbnail) = await Task.detached(priority: .userInitiated) { () -> (Data?, Data?) in
            guard let image = UIImage(data: data) else { return (nil, nil) }
            let turned = ImageProcessing.rotated(image, quarterTurns: 1)
            return (ImageProcessing.storageData(for: turned, maxDimension: maxEdge), ImageProcessing.thumbnailData(for: turned))
        }.value
        guard let stored else { return }
        page.imageData = stored
        page.thumbnailData = thumbnail
        page.imageRevision += 1
    }
}

/// One page's stored JPEG, for the share sheet.
private struct SharedPage: Transferable {
    let data: Data
    let title: String
    let preview: Image

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { $0.data }
            .suggestedFileName { $0.title }
    }
}

/// A page scan drawn like paper lying on the table. Decodes off the main actor
/// and reloads when the page is rotated.
private struct PageImage: View {
    let page: LetterPage
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Rectangle().fill(Palette.card).aspectRatio(210.0 / 297.0, contentMode: .fit)
            }
        }
        .shadow(color: Palette.ink.opacity(0.18), radius: 12, y: 8)
        .task(id: page.imageRevision) {
            let data = page.imageData
            image = await Task.detached(priority: .userInitiated) { data.flatMap(UIImage.init(data:)) }.value
        }
    }
}

/// Full-screen pages: pinch or double-tap to zoom, swipe between pages.
private struct PageZoomViewer: View {
    let images: [UIImage]
    let titles: [String]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(images.indices, id: \.self) { i in
                    ZoomableImage(image: images[i])
                        .ignoresSafeArea()
                        .tag(i)
                        .accessibilityLabel(titles.indices.contains(i) ? titles[i] : "Page \(i + 1)")
                        .accessibilityHint("Pinch or double-tap to zoom")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never))
            .ignoresSafeArea()

            HStack {
                MonoLabel(titles.indices.contains(index) ? titles[index] : "", color: .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.45)))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
    }
}

/// Change when a letter was posted and when it arrived.
private struct LetterDatesView: View {
    @Bindable var letter: Letter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                MonoLabel("Dates")
                Spacer()
                Button("Done") { dismiss() }
                    .mailbagFont(.label)
                    .frame(minHeight: 44)
            }
            row("Posted", date: $letter.sentDate)
            row("Arrived", date: $letter.receivedDate)
            Spacer()
        }
        .padding(24)
        .background(Palette.paper.ignoresSafeArea())
    }

    private func row(_ title: String, date: Binding<Date?>) -> some View {
        HStack {
            Toggle(isOn: Binding { date.wrappedValue != nil } set: { date.wrappedValue = $0 ? (date.wrappedValue ?? .now) : nil }) {
                Text(title).mailbagFont(.body).foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .tint(Palette.airmailBlue)
            .fixedSize()
            Spacer()
            if let value = date.wrappedValue {
                DatePicker(title, selection: Binding { value } set: { date.wrappedValue = $0 }, in: ...Date.now, displayedComponents: .date)
                    .labelsHidden()
            } else {
                Text("Not known").mailbagFont(.caption).foregroundStyle(Palette.inkMuted)
            }
        }
        .frame(minHeight: 48)
    }
}
