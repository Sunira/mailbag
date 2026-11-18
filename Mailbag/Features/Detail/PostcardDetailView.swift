import SwiftUI
import SwiftData

/// Screen 4 of the design: one card. Front, title, back, message, then registration.
struct PostcardDetailView: View {
    @Bindable var postcard: Postcard

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(AppSettings.useMailbagAlbum) private var useMailbagAlbum = false

    @State private var front: UIImage?
    @State private var back: UIImage?
    @State private var photoState: PhotoSaveState = .idle
    @State private var isEditing = false
    /// Set when the card is deleted from the Edit sheet: once the sheet closes we leave
    /// this screen, and only delete after it's gone so nothing reads a deleted card.
    @State private var isDeleting = false
    @Environment(\.dismiss) private var dismissScreen
    @Environment(\.modelContext) private var modelContext
    @State private var registering: CardID.Kind?
    @State private var uploadURL: UploadPage?
    @State private var zoomSide: PostcardSide?
    @State private var copiedID = false
    @State private var sharing: SharedImages?
    @State private var stampCutout: StampCutout?

    /// The title runs below the 34pt display size so the card itself stays the focus.
    private static let titleScale: CGFloat = 22.0 / 34.0

    private enum PhotoSaveState: Equatable {
        case idle, saving, saved
        case failed(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PostcardFullImage(image: front, maxHeight: 460)  // portrait cards stay portrait without filling the whole screen
                    .zoomOnTap(front != nil) { zoomSide = .front }
                    .frame(maxWidth: .infinity)
                    .shadow(color: Palette.ink.opacity(0.35), radius: 16, y: 14)
                    .rotationEffect(.degrees(-2))
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    .accessibilityLabel("Front of the postcard")
                    .accessibilityHint(front != nil ? "Opens it full screen to zoom in" : "")

                titleBlock
                    .padding(.horizontal, 24)
                    .padding(.top, 28)

                if back != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        MonoLabel("Back of the card")
                        AirmailFrame {
                            PostcardFullImage(image: back, maxHeight: 420)
                        }
                        .zoomOnTap(true) { zoomSide = .back }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Back of the postcard")
                        .accessibilityHint("Opens it full screen to zoom in")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)

                    stampCard
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                }

                if !postcard.message.isEmpty {
                    messageCard
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                }

                registrationCard
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
            }
            .padding(.bottom, 32)
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(postcard.postcrossingID.isEmpty ? "Postcard" : postcard.postcrossingID)
                    .mailbagFont(.monoLarge)
                    .foregroundStyle(Palette.ink)
            }
            if let front {
                ToolbarItem(placement: .topBarTrailing) {
                    if let back {
                        shareMenu(front: front, back: back)
                    } else {
                        ShareLink(
                            item: Image(uiImage: front),
                            preview: SharePreview(shareTitle, image: Image(uiImage: front))
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share postcard")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                moreMenu
            }
        }
        .stampCutout($stampCutout)
        .sheet(item: $sharing) { share in
            ActivitySheet(items: share.images)
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $zoomSide) { side in
            ZoomViewer(images: [.front: front, .back: back].compactMapValues { $0 }, side: side)
        }
        .sheet(isPresented: $isEditing, onDismiss: {
            if isDeleting { dismissScreen() }
        }) {
            EditPostcardView(postcard: postcard) {
                isDeleting = true
            }
        }
        .sheet(item: $registering) { kind in
            RegisterSheet(
                kind: kind,
                postcardID: trimmedID,
                frontImageData: postcard.frontImageData
            ) {
                postcard.isRegistered = true
            }
        }
        .sheet(item: $uploadURL) { page in
            UploadPhotoSheet(url: page.url, postcardID: trimmedID, frontImageData: postcard.frontImageData)
        }
        .onDisappear {
            guard isDeleting else { return }
            modelContext.delete(postcard)
            modelContext.saveReportingFailure()
        }
        .task(id: postcard.imageRevision) {
            front = postcard.frontImageData.flatMap(UIImage.init(data:))
            back = postcard.backImageData.flatMap(UIImage.init(data:))
        }
        .sensoryFeedback(.success, trigger: photoState) { _, newState in newState == .saved }
        .alert(
            "Couldn’t save to Photos",
            isPresented: Binding(
                get: {
                    if case .failed = photoState { return true }
                    return false
                },
                set: { if !$0 { photoState = .idle } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            if case .failed(let message) = photoState { Text(message) }
        }
    }

    // MARK: Sections

    private var shareTitle: String {
        postcard.country.isEmpty ? "A postcard" : "A postcard from \(postcard.country)"
    }

    private var trimmedID: String {
        postcard.postcrossingID.trimmingCharacters(in: .whitespaces)
    }

    /// Both sides as one image (stacked on Paper with a caption), as two images, or the front alone.
    /// Each opens the share sheet, which also has Save Image.
    private func shareMenu(front: UIImage, back: UIImage) -> some View {
        Menu {
            Button {
                let caption = CardExport.Caption(leading: captionLeading, trailing: trimmedID)
                Task {
                    let combined = await Task.detached(priority: .userInitiated) {
                        CardExport.combined(front: front, back: back, caption: caption)
                    }.value
                    sharing = SharedImages(images: [combined])
                }
            } label: {
                Label("Front and back, one image", systemImage: "rectangle.split.1x2")
            }
            Button {
                sharing = SharedImages(images: [front, back])
            } label: {
                Label("Front and back, two images", systemImage: "rectangle.on.rectangle")
            }
            Button {
                sharing = SharedImages(images: [front])
            } label: {
                Label("Front only", systemImage: "rectangle")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel("Share postcard")
    }

    /// "From Finland · 12 Oct 2026" for the combined image's caption.
    private var captionLeading: String {
        let date = postcard.date.formatted(.dateTime.day().month(.abbreviated).year())
        guard !postcard.country.isEmpty else { return "\(postcard.direction.title) · \(date)" }
        return "\(postcard.direction == .received ? "From" : "To") \(postcard.country) · \(date)"
    }

    /// Edit, Move to, Save to Photos, and undoing a registration all live here.
    private var moreMenu: some View {
        Menu {
            Button {
                isEditing = true
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Menu {
                MoveToGroupMenuItems(postcard: postcard)
            } label: {
                Label("Move to", systemImage: "arrow.right.arrow.left")
            }
            Button {
                Task { await saveToPhotos() }
            } label: {
                Label(photoButtonTitle, systemImage: photoState == .saved ? "checkmark" : "square.and.arrow.down")
            }
            .disabled(photoState == .saving || front == nil)
            if postcard.isRegistered {
                Divider()
                Button(role: .destructive) {
                    postcard.isRegistered = false
                } label: {
                    Label(postcard.direction == .received ? "Mark as not registered" : "Mark as not arrived", systemImage: "xmark.seal")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            let place = Text(postcard.country.isEmpty ? "somewhere" : postcard.country)
                .font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize, scale: Self.titleScale))
            Text("\(postcard.direction == .received ? "From" : "To") \(place)")
                .font(MailbagTextStyle.title.font(for: dynamicTypeSize, scale: Self.titleScale))
                .foregroundStyle(Palette.ink)
            MonoLabel("\(postcard.direction.title) · \(postcard.date.formatted(date: .abbreviated, time: .omitted))")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The stamps cut from the back: one shown large with Adjust and Remove, several
    /// in a row (tap to adjust, hold for more), and a way to cut out one that was missed.
    private var stampCard: some View {
        let stamps = postcard.sortedStamps
        return VStack(alignment: .leading, spacing: 8) {
            MonoLabel(stamps.count > 1 ? "The stamps" : "The stamp")
            VStack(alignment: .leading, spacing: 12) {
                if stamps.count == 1, let stamp = stamps.first {
                    HStack(spacing: 20) {
                        StampImage(stamp: stamp, width: 112)
                            .rotationEffect(.degrees(-3))
                            .accessibilityLabel("Stamp from the back of the card")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Kept on the Stamps page.")
                                .mailbagFont(.handwriting)
                                .foregroundStyle(Palette.inkMuted)
                            Button("Adjust") { openStampCutout(stamp) }
                                .buttonStyle(OutlineButtonStyle())
                                .padding(.top, 6)
                            Button("Remove stamp", role: .destructive) {
                                withAnimation(.snappy) { postcard.removeStamp(stamp) }
                            }
                            .mailbagFont(.label)
                            .foregroundStyle(Palette.airmailRed)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }
                } else if stamps.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .center, spacing: 16) {
                            ForEach(Array(stamps.enumerated()), id: \.element.persistentModelID) { index, stamp in
                                Button {
                                    openStampCutout(stamp)
                                } label: {
                                    StampImage(stamp: stamp, width: 84)
                                        .rotationEffect(.degrees(index.isMultiple(of: 2) ? -2.5 : 2))
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Stamp \(index + 1) of \(stamps.count)")
                                .accessibilityHint("Opens it to adjust")
                                .contextMenu {
                                    Button("Adjust", systemImage: "crop") { openStampCutout(stamp) }
                                    Button("Remove stamp", systemImage: "trash", role: .destructive) {
                                        withAnimation(.snappy) { postcard.removeStamp(stamp) }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    Text("Tap a stamp to adjust it, or hold it to remove it.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                } else {
                    Text(postcard.stampsSearched ? "No stamp found on the back." : "Looking for stamps…")
                        .mailbagFont(.handwriting)
                        .foregroundStyle(Palette.inkMuted)
                }
                Button {
                    openStampCutout(nil)
                } label: {
                    Label(stamps.isEmpty ? "Cut out the stamp" : "Add a stamp", systemImage: "scissors")
                }
                .buttonStyle(OutlineButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .cardBox()
        }
    }

    private func openStampCutout(_ stamp: Stamp?) {
        Task { stampCutout = await StampCutout.make(for: postcard, stamp: stamp) }
    }

    private var messageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            MonoLabel("Message")
            Text(postcard.message)
                .mailbagFont(.message)
                .lineSpacing(3)
                .foregroundStyle(Palette.airmailBlue)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardBox()
    }

    /// The ID, then the one next step: register (received), mark as arrived (sent),
    /// or a postmark once that's done.
    private var registrationCard: some View {
        let offersMarkLink = !postcard.isRegistered && (postcard.direction == .received || travellingUploadURL != nil)
        return VStack(alignment: .leading, spacing: 8) {
            if !postcard.postcrossingID.isEmpty {
                idRow
            }
            if postcard.isRegistered {
                registeredBadge
                    .padding(.vertical, 6)
            } else if postcard.direction == .received {
                registerButton
                Button("Already registered? Mark it") {
                    postcard.isRegistered = true
                }
                .mailbagFont(.label)
                .foregroundStyle(Palette.airmailBlue)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            } else {
                Button {
                    postcard.isRegistered = true
                } label: {
                    capsuleLabel("Mark as arrived")
                }
                .buttonStyle(.plain)
                if let url = travellingUploadURL {
                    Button {
                        uploadURL = UploadPage(url: url)
                    } label: {
                        Label("Upload the front to Postcrossing", systemImage: "arrow.up.circle")
                            .mailbagFont(.label)
                            .foregroundStyle(Palette.airmailBlue)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("Opens Postcrossing’s upload page for this card with the front scan attached")
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.top, 10)
        .padding(.bottom, offersMarkLink ? 4 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBox()
        .sensoryFeedback(.success, trigger: postcard.isRegistered) { _, isNowRegistered in isNowRegistered }
    }

    private var idRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel(CardID.fieldLabel(for: postcard.postcrossingID))
                Text(postcard.postcrossingID)
                    .mailbagFont(.monoLarge)
                    .foregroundStyle(Palette.ink)
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                UIPasteboard.general.string = postcard.postcrossingID
                copiedID = true
            } label: {
                Label(copiedID ? "Copied" : "Copy", systemImage: copiedID ? "checkmark" : "doc.on.doc")
                    .mailbagFont(.monoLarge)
                    .foregroundStyle(copiedID ? Palette.success : Palette.airmailBlue)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(copiedID ? "Copied" : "Copy \(CardID.fieldLabel(for: postcard.postcrossingID))")
            .sensoryFeedback(.success, trigger: copiedID) { _, isNowCopied in isNowCopied }
        }
        .task(id: copiedID) {
            guard copiedID else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copiedID = false
        }
    }

    /// Copies the ID and opens the register page of the site it belongs to, inside the app.
    /// When the ID doesn't say which site, the user picks one.
    @ViewBuilder
    private var registerButton: some View {
        let id = trimmedID
        if let kind = CardID.kind(of: id) {
            Button {
                register(on: kind, id: id)
            } label: {
                capsuleLabel("Register on \(kind.title)", trailingSystemImage: "arrow.up.right")
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens \(kind.title) with the ID filled in")
        } else {
            Menu {
                ForEach(CardID.Kind.allCases, id: \.self) { kind in
                    Button(kind.title) { register(on: kind, id: id) }
                }
            } label: {
                capsuleLabel("Register on…", trailingSystemImage: "arrow.up.right")
            }
            .accessibilityHint(id.isEmpty ? "Choose Postcrossing or Cardzilla" : "Opens Postcrossing or Cardzilla with the ID filled in")
        }
    }

    /// A compact airmail-red capsule; a Menu label can't take `PrimaryButtonStyle`, so it's drawn here.
    private func capsuleLabel(_ title: String, trailingSystemImage: String? = nil) -> some View {
        HStack(spacing: 10) {
            Text(title)
            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .accessibilityHidden(true)
            }
        }
        .mailbagFont(.button)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 46)
        .padding(.horizontal, 16)
        .background(Capsule().fill(Palette.airmailRed))
        .shadow(color: Palette.airmailRed.opacity(0.25), radius: 8, y: 4)
        .contentShape(Capsule())
    }

    /// A postmark-style stamp once the card is registered (or has arrived).
    private var registeredBadge: some View {
        Label(postcard.direction == .received ? "Registered" : "Arrived", systemImage: "checkmark.seal.fill")
            .mailbagFont(.mono)
            .textCase(.uppercase)
            .tracking(2)
            .foregroundStyle(Palette.success)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(Capsule().strokeBorder(Palette.success, lineWidth: 2))
            .rotationEffect(.degrees(-3))
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
    }

    /// Postcrossing takes a sender's picture only while the card is travelling.
    private var travellingUploadURL: URL? {
        guard postcard.direction != .received, !postcard.isRegistered,
              postcard.frontImageData != nil else { return nil }
        return CardID.uploadURL(for: trimmedID)
    }

    private func register(on kind: CardID.Kind, id: String) {
        if !id.isEmpty {
            UIPasteboard.general.string = id
            copiedID = true
        }
        registering = kind
    }

    private var photoButtonTitle: String {
        switch photoState {
        case .saving: "Saving…"
        case .saved: "Saved to Photos"
        case .idle, .failed: "Save to Photos"
        }
    }

    private func saveToPhotos() async {
        let images = [front, back].compactMap { $0 }
        photoState = .saving
        do {
            try await PhotoLibrarySaver().save(images, toAlbum: useMailbagAlbum)
            photoState = .saved
        } catch {
            photoState = .failed(error.localizedDescription)
        }
    }
}

/// What the share sheet is about to send.
private struct SharedImages: Identifiable {
    let id = UUID()
    let images: [UIImage]
}

/// The system share sheet; SwiftUI's `ShareLink` can't be fed an image rendered on tap.
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [UIImage]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private extension View {
    /// Makes a card image tappable to open the zoom viewer.
    @ViewBuilder
    func zoomOnTap(_ enabled: Bool, action: @escaping () -> Void) -> some View {
        if enabled {
            contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            self
        }
    }

    /// The Card-colored box with a hairline border used for the message and registration.
    func cardBox() -> some View {
        background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

/// The upload page a sheet is showing.
private struct UploadPage: Identifiable {
    let url: URL
    var id: URL { url }
}
