import SwiftUI
import SwiftData

/// Edits the details of a postcard that's already in the mailbag.
/// Laid out like the Review screen so the fields feel familiar.
struct EditPostcardView: View {
    let postcard: Postcard

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var edits: PostcardEdits
    @State private var previews: [PostcardSide: UIImage] = [:]
    /// Pending quarter turns per side; applied to the stored scans on Save.
    @State private var turns: [PostcardSide: Int] = [:]
    /// Full-size replacements from manual crops; written on Save.
    @State private var croppedImages: [PostcardSide: UIImage] = [:]
    @State private var cropRequest: CropRequest?
    @State private var messageAreaRequest: MessageAreaRequest?
    @State private var isLoadingMessageArea = false
    @State private var aiState: AIState = .idle

    private enum AIState: Equatable {
        case idle, reading, done
        case failed(String)
    }
    @State private var confirmingDiscard = false
    @State private var isSaving = false
    @State private var saveErrorMessage: String?
    /// True after a save failed: the edits are already on the card in memory, so
    /// Save stays available to retry, and Discard puts the card back as it was.
    @State private var hasUnsavedApply = false

    /// Called after the user confirms deleting the card and this sheet has closed.
    /// The presenter does the deleting, since it may need to leave the card's screen first.
    var onDelete: () -> Void

    @State private var confirmingDelete = false

    init(postcard: Postcard, onDelete: @escaping () -> Void) {
        self.postcard = postcard
        self.onDelete = onDelete
        _edits = State(initialValue: PostcardEdits(postcard))
    }

    private var hasRotation: Bool { turns.values.contains { ((($0 % 4) + 4) % 4) != 0 } }
    private var hasChanges: Bool { hasUnsavedApply || edits != PostcardEdits(postcard) || hasRotation || !croppedImages.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                title
                    .padding(.top, 16)
                sides
                    .padding(.top, 20)
                fields
                    .padding(.top, 22)
                deleteButton
                    .padding(.top, 28)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .interactiveDismissDisabled(hasChanges || isSaving)
        .saveFailureAlert($saveErrorMessage)
        .task { await loadPreviews() }
        .fullScreenCover(item: $cropRequest) { request in
            CardCropView(request: request) { cropped in
                croppedImages[request.side] = cropped
                turns[request.side] = 0  // the crop source already had the pending turns applied
                previews[request.side] = ImageProcessing.normalized(cropped, maxDimension: 640)
            }
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) {
                // After a failed save the edits are already on the card; undo them.
                if hasUnsavedApply { modelContext.rollback() }
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        }
    }

    // MARK: Sections

    private var topBar: some View {
        HStack {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Cancel editing") {
                if hasChanges { confirmingDiscard = true } else { dismiss() }
            }
            Spacer()
            MonoLabel("Edit")
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.top, 16)
    }

    private var title: some View {
        let accent = Text("this card")
            .font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize))
            .foregroundStyle(Palette.airmailRed)
        return Text("Tidy up \(accent)")
            .mailbagFont(.title)
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
    }

    /// Both scans, each with a rotate button. Rotation previews here and is saved with the rest.
    private var sides: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(PostcardSide.allCases, id: \.self) { side in
                VStack(spacing: 0) {
                    Text(side.title)
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 6)
                        .accessibilityAddTraits(.isHeader)
                    PostcardTileImage(image: previews[side])
                        .overlay {
                            if postcard.imageData(for: side) == nil {
                                Text("Not scanned")
                                    .mailbagFont(.caption)
                                    .foregroundStyle(Palette.inkMuted)
                            }
                        }
                        .accessibilityHidden(true)
                    if previews[side] != nil {
                        // Centered under the card; the 44pt targets sit right against its edge.
                        HStack(spacing: 8) {
                            RotateButton(side: side) { rotatePreview(side, by: $0) }
                            CropButton(side: side) {
                                Task { await openCrop(side) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }


    private func rotatePreview(_ side: PostcardSide, by quarterTurns: Int) {
        guard let image = previews[side] else { return }
        withAnimation(.snappy) {
            previews[side] = ImageProcessing.rotated(image, quarterTurns: quarterTurns)
        }
        turns[side, default: 0] += quarterTurns
    }

    private func aiRow(_ reader: AIReader) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await readWithAI(reader) }
            } label: {
                Label(aiState == .reading ? "Reading with \(reader.provider.title)…" : "Read with \(reader.provider.title)",
                      systemImage: "sparkles")
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(aiState == .reading)

            switch aiState {
            case .idle, .reading:
                EmptyView()
            case .done:
                Text("Filled in from \(reader.provider.title). Check it over, then save.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.success)
            case .failed(let message):
                Text(message)
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.airmailRed)
            }
        }
    }

    /// Reads the back again with AI. An explicit request, so it replaces the fields it
    /// returns; nothing is stored until Save.
    private func readWithAI(_ reader: AIReader) async {
        aiState = .reading
        let side: PostcardSide = postcard.imageData(for: .back) != nil || croppedImages[.back] != nil ? .back : .front
        guard let image = await currentFullImage(side) else {
            aiState = .failed("There’s no scan to read.")
            return
        }
        do {
            let reading = try await reader.read(image)
            if let id = reading.postcrossingID { edits.postcrossingID = id }
            if let name = reading.countryName(for: edits.direction) { edits.country = name }
            if let text = reading.message, !text.isEmpty { edits.message = text }
            aiState = .done
        } catch {
            aiState = .failed(error.localizedDescription)
        }
    }

    /// Full-size image of a side as it will be saved: an unsaved crop or the stored
    /// scan, turned by any rotation that hasn't been saved yet.
    private func currentFullImage(_ side: PostcardSide) async -> UIImage? {
        let pending = croppedImages[side]
        let stored = postcard.imageData(for: side)
        let quarterTurns = turns[side, default: 0]
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let image = pending ?? stored.flatMap(UIImage.init(data:)) else { return nil }
            return ImageProcessing.rotated(image, quarterTurns: quarterTurns)
        }.value
    }

    /// Opens the message-area picker on the back (or the front if there's no back).
    private func openMessageArea() async {
        isLoadingMessageArea = true
        defer { isLoadingMessageArea = false }
        let side: PostcardSide = postcard.imageData(for: .back) != nil || croppedImages[.back] != nil ? .back : .front
        if let image = await currentFullImage(side) {
            messageAreaRequest = MessageAreaRequest(image: image, lines: nil, region: nil)
        }
    }

    /// Opens the crop screen on the full-size scan (or an earlier unsaved crop),
    /// turned by any rotation that hasn't been saved yet.
    private func openCrop(_ side: PostcardSide) async {
        let pending = croppedImages[side]
        let stored = postcard.imageData(for: side)
        let quarterTurns = turns[side, default: 0]
        let source = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let image = pending ?? stored.flatMap(UIImage.init(data:)) else { return nil }
            return ImageProcessing.rotated(image, quarterTurns: quarterTurns)
        }.value
        if let source { cropRequest = CropRequest(side: side, image: source) }
    }

    /// Small copies for previewing; the full scans are only touched on Save.
    private func loadPreviews() async {
        let front = postcard.thumbnailData
        let back = postcard.backImageData
        let loaded = await Task.detached(priority: .userInitiated) { () -> (UIImage?, UIImage?) in
            (
                front.flatMap(UIImage.init(data:)),
                back.flatMap(UIImage.init(data:)).map { ImageProcessing.normalized($0, maxDimension: 640) }
            )
        }.value
        previews[.front] = loaded.0
        previews[.back] = loaded.1
    }

    private var fields: some View {
        fieldStack
            .fullScreenCover(item: $messageAreaRequest) { request in
                MessageAreaView(request: request) { _, message in
                    edits.message = message
                }
            }
    }

    private var fieldStack: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel(CardID.fieldLabel(for: edits.postcrossingID))
                TextField(CardID.placeholder, text: $edits.postcrossingID)
                    .mailbagFont(.monoLarge)
                    .foregroundStyle(Palette.ink)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .fieldChrome()
            }

            PillPicker(options: PostcardDirection.allCases, selection: $edits.direction) { $0.title }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(edits.direction == .received ? "From" : "To")
                    TextField("Country", text: $edits.country)
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.ink)
                        .textContentType(.countryName)
                        .fieldChrome()
                }
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(edits.direction.title)
                    DatePicker(edits.direction.title, selection: $edits.date, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fieldChrome()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    MonoLabel("Message, transcribed")
                    Spacer()
                    Button(isLoadingMessageArea ? "Opening…" : "Read from area") {
                        Task { await openMessageArea() }
                    }
                    .mailbagFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
                    .disabled(isLoadingMessageArea || postcard.imageData(for: .back) == nil && postcard.imageData(for: .front) == nil)
                    .accessibilityHint("Pick which part of the card holds the message and read it again")
                }
                TextEditor(text: $edits.message)
                    .mailbagFont(.handwriting)
                    .foregroundStyle(Palette.ink)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.hairline, lineWidth: 1))
                    .overlay(alignment: .topLeading) {
                        if edits.message.isEmpty {
                            Text("Type the message, or leave it blank")
                                .mailbagFont(.handwriting)
                                .foregroundStyle(Palette.inkMuted)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Message")
            }

            if let reader = AIReader.configured() {
                aiRow(reader)
            }

            if edits.direction != postcard.direction && postcard.isRegistered {
                Text(postcard.direction == .received
                     ? "Switching to Sent clears “Registered”."
                     : "Switching to Received clears “Arrived”.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete postcard", systemImage: "trash")
                .mailbagFont(.label)
                .foregroundStyle(Palette.airmailRed)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .confirmationDialog("Delete this postcard?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete postcard", role: .destructive) {
                dismiss()
                onDelete()
            }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Both scans and everything you’ve written about it are removed from Mailbag. This can’t be undone. Copies saved to Photos aren’t affected.")
        }
    }

    private var footer: some View {
        Button(isSaving ? "Saving…" : "Save changes") {
            Task { await save() }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!hasChanges || isSaving)
        .opacity(hasChanges ? 1 : 0.5)
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.paper)
    }

    private func save() async {
        isSaving = true
        edits.apply(to: postcard)
        for side in PostcardSide.allCases {
            let quarterTurns = turns[side, default: 0]
            if let cropped = croppedImages[side] {
                let final = await Task.detached(priority: .userInitiated) {
                    ImageProcessing.rotated(cropped, quarterTurns: quarterTurns)
                }.value
                await postcard.replaceImage(side, with: final)
            } else {
                await postcard.rotate(side, quarterTurns: quarterTurns)
            }
            // Applied to the card now, so a retry after a failed save doesn't turn it again.
            croppedImages[side] = nil
            turns[side] = 0
        }
        do {
            try modelContext.save()
        } catch {
            // The changes stay on the card (and are saved again later); stay open so they can be retried.
            hasUnsavedApply = true
            isSaving = false
            saveErrorMessage = "Your changes weren’t saved. \(error.localizedDescription) Try again."
            return
        }
        isSaving = false
        dismiss()
    }
}
