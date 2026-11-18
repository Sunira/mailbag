import SwiftUI
import SwiftData

/// Screen 3 of the design: check what was read, then file the card.
struct ReviewView: View {
    @Bindable var draft: ReviewDraft
    var onRetake: () -> Void
    /// "See the map" on the new-country moment; the caller opens the map once Review closes.
    var onShowMap: () -> Void = {}

    @Environment(\.modelContext) private var modelContext
    /// For the "new country" check, which ignores cards swapped with pen pals.
    @Query(filter: #Predicate<Postcard> { $0.penPal == nil }) private var postcards: [Postcard]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @AppStorage(AppSettings.saveScansToPhotos) private var saveToPhotos = true
    @AppStorage(AppSettings.useMailbagAlbum) private var useMailbagAlbum = false

    @State private var isSaving = false
    @State private var cropRequest: CropRequest?
    @State private var messageAreaRequest: MessageAreaRequest?
    @State private var photoErrorMessage: String?
    @State private var saveErrorMessage: String?
    /// Shown after saving when the card adds a country; waits behind a Photos error alert.
    @State private var newCountry: NewCountryMoment?
    @State private var pendingNewCountry: NewCountryMoment?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                title
                    .padding(.top, 16)
                scans
                    .padding(.top, 20)
                trimNote
                    .padding(.top, 4)
                aiNote
                fields
                    .padding(.top, 22)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .task { await draft.prepare() }
        // Review is closing, not just covered by the crop screen or the new-country
        // moment (a full-screen cover can make this fire), so stop any AI reading.
        .onDisappear {
            guard cropRequest == nil, newCountry == nil, messageAreaRequest == nil else { return }
            draft.cancelReading()
        }
        .fullScreenCover(item: $cropRequest) { request in
            CardCropView(request: request) { cropped in
                Task { await draft.applyCrop(cropped, to: request.side) }
            }
        }
        .interactiveDismissDisabled(isSaving || newCountry != nil)
        .saveFailureAlert($saveErrorMessage)
        .fullScreenCover(item: $newCountry) { moment in
            NewCountryView(moment: moment) {
                dismiss()
            } onShowMap: {
                onShowMap()
                dismiss()
            }
        }
        .alert(
            "Saved to your mailbag",
            isPresented: Binding(
                get: { photoErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        photoErrorMessage = nil
                        finishSaving()
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("But it couldn’t be saved to Photos. \(photoErrorMessage ?? "")")
        }
    }

    // MARK: Sections

    private var topBar: some View {
        HStack {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Discard this scan") { dismiss() }
            Spacer()
            MonoLabel("Review")
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.top, 16)
    }

    private var title: some View {
        let accent = Text("we found")
            .font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize))
            .foregroundStyle(Palette.airmailRed)
        return Text("Here’s what \(accent)")
            .mailbagFont(.title)
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var scans: some View {
        HStack(alignment: .top, spacing: 12) {
            scanThumbnail("Front", image: draft.front)
            scanThumbnail("Back", image: draft.back)
        }
    }

    @ViewBuilder
    private var aiNote: some View {
        switch draft.aiStatus {
        case .off:
            EmptyView()
        case .reading(let provider):
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                MonoLabel("Reading with \(provider)")
            }
            .frame(minHeight: 44)
        case .done(let provider):
            MonoLabel("Read by \(provider)", color: Palette.success)
                .frame(minHeight: 32)
        case .failed(let provider, let message):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(provider) couldn’t read it: \(message) Using on-device reading.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.airmailRed)
                Spacer(minLength: 0)
                Button("Try again") {
                    Task { await draft.refreshReading() }
                }
                .mailbagFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Palette.airmailBlue)
                .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var trimNote: some View {
        if draft.isTrimming {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                MonoLabel("Trimming the back")
            }
            .frame(minHeight: 44)
        } else if draft.backWasTrimmed {
            HStack(spacing: 8) {
                Text("We trimmed the back to just the card.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                Spacer(minLength: 0)
                Button("Undo") {
                    Task { await draft.undoTrim() }
                }
                .mailbagFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(Palette.airmailBlue)
                .frame(minHeight: 44)
                .accessibilityLabel("Undo trimming the back")
            }
        }
    }

    private func scanThumbnail(_ side: String, image: UIImage?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PostcardTileImage(image: image)
                .overlay {
                    if image == nil {
                        Text("Not scanned")
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
            HStack(spacing: 0) {
                Text(side).mailbagFont(.caption).foregroundStyle(Palette.inkMuted)
                Spacer(minLength: 0)
                Button(image == nil ? "Scan" : "Retake", action: onRetake)
                    .mailbagFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
                    .accessibilityLabel(image == nil ? "Scan the \(side.lowercased())" : "Retake the \(side.lowercased())")
            }
            if image != nil, let postcardSide = PostcardSide(rawValue: side.lowercased()) {
                HStack(spacing: 4) {
                    RotateButton(side: postcardSide) { turns in
                        Task { await draft.rotate(postcardSide, quarterTurns: turns) }
                    }
                    CropButton(side: postcardSide) {
                        Task {
                            if let source = await draft.cropSource(for: postcardSide) {
                                cropRequest = CropRequest(side: postcardSide, image: source)
                            }
                        }
                    }
                }
                .disabled(draft.isRotating || draft.isTrimming)
                .padding(.leading, -12)  // line the icons up with the text above
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var fields: some View {
        fieldStack
            .fullScreenCover(item: $messageAreaRequest) { request in
                MessageAreaView(request: request) { region, message in
                    draft.useMessageRegion(region, message: message)
                }
            }
    }

    private var fieldStack: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    MonoLabel(CardID.fieldLabel(for: draft.postcrossingID))
                    Spacer()
                    idStatus
                }
                TextField(CardID.placeholder, text: $draft.postcrossingID)
                    .mailbagFont(.monoLarge)
                    .foregroundStyle(Palette.ink)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .fieldChrome()
            }

            PillPicker(options: PostcardDirection.allCases, selection: $draft.direction) { $0.title }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(draft.direction == .received ? "From" : "To")
                    TextField("Country", text: $draft.country)
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.ink)
                        .textContentType(.countryName)
                        .fieldChrome()
                }
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(draft.direction.title)
                    DatePicker(draft.direction.title, selection: $draft.date, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fieldChrome()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    MonoLabel("Message, transcribed")
                    Spacer()
                    Button("Choose area") {
                        messageAreaRequest = MessageAreaRequest(
                            image: draft.readImage, lines: draft.readLines, region: draft.messageRegion
                        )
                    }
                    .mailbagFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
                    .disabled(draft.isReading || draft.isTrimming)
                    .accessibilityHint("Pick which part of the card holds the message")
                }
                TextEditor(text: $draft.message)
                    .mailbagFont(.handwriting)
                    .foregroundStyle(Palette.ink)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.hairline, lineWidth: 1))
                    .overlay(alignment: .topLeading) {
                        if draft.message.isEmpty {
                            Text(draft.isReading ? "Reading the back…" : "Type the message, or leave it blank")
                                .mailbagFont(.handwriting)
                                .foregroundStyle(Palette.inkMuted)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Message")
            }
        }
    }

    @ViewBuilder
    private var idStatus: some View {
        if draft.isReading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                MonoLabel("Reading")
            }
        } else if draft.idWasDetected {
            MonoLabel("Read from the back", color: Palette.success)
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            PhotosSaveRow(saveToPhotos: $saveToPhotos, useMailbagAlbum: $useMailbagAlbum)
            Button {
                Task { await save() }
            } label: {
                Text(isSaving ? "Tucking it in…" : "Tuck it into the mailbag")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSaving)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.paper)
    }

    // MARK: Saving

    private func save() async {
        isSaving = true
        pendingNewCountry = newCountryMoment()
        let postcard = await draft.makePostcard()
        modelContext.insert(postcard)
        postcard.penPal = draft.penPal  // linked after inserting, as SwiftData needs
        do {
            try modelContext.save()
        } catch {
            // Take it back out, so trying again doesn't save the card twice. Review stays open.
            modelContext.delete(postcard)
            pendingNewCountry = nil
            isSaving = false
            saveErrorMessage = "The card wasn’t saved. \(error.localizedDescription) Try again."
            return
        }
        // Cut the stamps off the back for the Stamps page; it finishes after Review closes.
        let back = draft.back
        Task { await postcard.findStamps(in: back) }

        if saveToPhotos {
            do {
                let images = [draft.front, draft.back].compactMap { $0 }
                try await PhotoLibrarySaver().save(images, toAlbum: useMailbagAlbum)
            } catch {
                isSaving = false
                photoErrorMessage = error.localizedDescription
                return
            }
        }
        isSaving = false
        finishSaving()
    }

    /// Closes Review, or first shows the new-country moment when there is one.
    private func finishSaving() {
        if let moment = pendingNewCountry {
            pendingNewCountry = nil
            newCountry = moment
        } else {
            dismiss()
        }
    }

    /// The moment to show if this card's country isn't in the mailbag yet (for its direction).
    private func newCountryMoment() -> NewCountryMoment? {
        // Pen pal cards stay off the map, so they never add a country.
        guard draft.penPal == nil else { return nil }
        let existing = postcards.map(\.counted)
        let card = CountedCard(country: draft.country, direction: draft.direction, date: draft.date)
        guard let code = CountryStats.newCountry(card, among: existing) else { return nil }
        let others = Set(CountryStats.tally(existing, direction: draft.direction).map(\.code))
        return NewCountryMoment(
            code: code,
            direction: draft.direction,
            number: others.count + 1,
            postcrossingID: draft.postcrossingID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            date: draft.date,
            others: others
        )
    }
}

/// "Also save to Photos" row, with the album choice revealed underneath.
private struct PhotosSaveRow: View {
    @Binding var saveToPhotos: Bool
    @Binding var useMailbagAlbum: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.paper))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also save to Photos")
                        .mailbagFont(.label)
                        .foregroundStyle(Palette.ink)
                    Text(useMailbagAlbum ? "Both sides, in a Mailbag album" : "Both sides, in your library")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                Spacer(minLength: 8)
                Toggle("Also save to Photos", isOn: $saveToPhotos)
                    .labelsHidden()
                    .tint(Palette.success)
            }

            if saveToPhotos {
                Divider()
                    .overlay(Palette.hairline)
                    .padding(.vertical, 10)
                Toggle(isOn: $useMailbagAlbum) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep them in a Mailbag album")
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.ink)
                        Text("Asks for full Photos access")
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .tint(Palette.success)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: saveToPhotos)
    }
}
