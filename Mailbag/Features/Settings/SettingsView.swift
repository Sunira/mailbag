import SwiftUI
import SwiftData

/// Settings: scan size and storage, and AI reading (provider, API key, model).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var modelContext

    @Query private var postcards: [Postcard]
    @AppStorage(AppSettings.scanSize) private var scanSizeRaw = ScanSize.defaultSize.rawValue
    @State private var bytesUsed: Int64?
    @State private var confirmingResize = false
    @State private var resizeProgress: (done: Int, total: Int)?
    @State private var resizeResult: String?

    @AppStorage(AppSettings.showSentStamps) private var showSentStamps = false
    @AppStorage(AppSettings.aiProvider) private var providerRaw = AIProvider.off.rawValue
    @State private var apiKey = ""
    @State private var model = ""
    @State private var check: CheckState = .idle

    private enum CheckState: Equatable {
        case idle, checking, ok
        case failed(String)
    }

    private var provider: AIProvider { AIProvider(rawValue: providerRaw) ?? .off }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                Text("Settings")
                    .mailbagFont(.title)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 16)

                storageSection
                    .padding(.top, 20)

                stampsSection
                    .padding(.top, 20)

                section
                    .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper.ignoresSafeArea())
        .onAppear(perform: loadProviderSettings)
        .task { await refreshStorage() }
        .confirmationDialog(
            "Shrink saved cards to \(scanSize.title)?",
            isPresented: $confirmingResize,
            titleVisibility: .visible
        ) {
            Button("Shrink to \(Int(scanSize.longEdge)) px") {
                Task { await shrinkSavedCards() }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Scans larger than \(Int(scanSize.longEdge)) pixels on the long edge are made smaller. This can’t be undone, so copies you’ve saved to Photos are a good backup.")
        }
        .onChange(of: providerRaw) { _, _ in loadProviderSettings() }
    }

    private var topBar: some View {
        HStack {
            Spacer()
            MonoLabel("Settings")
            Spacer()
        }
        .overlay(alignment: .trailing) {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close settings") { dismiss() }
        }
        .padding(.top, 16)
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Read cards and letters with AI")
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.ink)
                Text("Choose how Mailbag reads the ID and message off the back of your cards, and the pages of your letters.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }

            PillPicker(options: AIProvider.allCases, selection: $providerRaw.asProvider) { $0.title }

            modeExplanation

            if provider != .off {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        MonoLabel("\(provider.title) API key")
                        Spacer()
                        if let url = provider.keysURL {
                            Button("Get a key") { openURL(url) }
                                .mailbagFont(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(Palette.airmailBlue)
                                .frame(minHeight: 44)
                        }
                    }
                    SecureField(provider.keyPlaceholder, text: $apiKey)
                        .mailbagFont(.monoLarge)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                        .fieldChrome()
                        .onChange(of: apiKey) { _, newValue in
                            let saved = KeychainStore.set(newValue, for: provider.keychainAccount)
                            check = saved ? .idle : .failed("The key couldn’t be saved to the Keychain. Try again.")
                        }
                    Text("Stored in the Keychain on this iPhone only.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }

                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Model")
                    HStack(spacing: 8) {
                        TextField(provider.defaultModel, text: $model)
                            .mailbagFont(.monoLarge)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .fieldChrome()
                            .onChange(of: model) { _, newValue in
                                UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: provider.modelSettingKey)
                                check = .idle
                            }
                        Menu {
                            ForEach(provider.suggestedModels, id: \.id) { suggestion in
                                Button(suggestion.label) { model = suggestion.id }
                            }
                        } label: {
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.airmailBlue)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Suggested models")
                    }
                }

                checkRow

                Text("Each read sends the back of the card, shrunk to 1280 pixels on its long side (about 1,400 image tokens), to \(provider.title). That includes any address written on it. Cards you already saved are only sent when you tap “Read with \(provider.title)” while editing. A letter’s text (not its scans) is also sent once, to write the one-line summary shown on your pen pal’s timeline.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: provider)
    }

    // MARK: Scan size & storage

    private var scanSize: ScanSize { ScanSize(rawValue: scanSizeRaw) ?? ScanSize.defaultSize }

    private var stampsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Stamps")
                .mailbagFont(.cardTitle)
                .foregroundStyle(Palette.ink)
            Toggle(isOn: $showSentStamps) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include stamps on cards I sent")
                        .mailbagFont(.label)
                        .foregroundStyle(Palette.ink)
                    Text("The Stamps page shows stamps from cards sent to you. Turn this on to add the ones you put on your own cards.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Palette.success)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Scan size")
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.ink)
                Text("Mailbag can save each side of a card at up to 3,200 pixels on the long edge. Choose a smaller size to save space on your iPhone. Even Small keeps at least 1,280 pixels, plenty for reading handwriting on screen.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PillPicker(options: ScanSize.allCases, selection: $scanSizeRaw.asScanSize) { $0.title }

            VStack(alignment: .leading, spacing: 4) {
                Text("\(scanSize.title): \(Int(scanSize.longEdge).formatted()) px long edge, \(scanSize.approximatePerCard) per card")
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.ink)
                Text("\(scanSize.summary) Applies to new scans and edits.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.paper))
            .accessibilityElement(children: .combine)

            Divider().overlay(Palette.hairline)

            HStack(alignment: .firstTextBaseline) {
                MonoLabel("Space used")
                Spacer()
                Group {
                    if let bytesUsed {
                        Text("\(bytesUsed.formatted(.byteCount(style: .file))) · \(postcards.count) \(postcards.count == 1 ? "card" : "cards")")
                    } else {
                        Text("Measuring…")
                    }
                }
                .mailbagFont(.label)
                .foregroundStyle(Palette.ink)
            }
            .accessibilityElement(children: .combine)

            if scanSize != .large && !postcards.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        confirmingResize = true
                    } label: {
                        if let progress = resizeProgress {
                            Text("Shrinking \(progress.done) of \(progress.total)…")
                        } else {
                            Text("Shrink saved cards to \(scanSize.title)")
                        }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(resizeProgress != nil)

                    if let resizeResult {
                        Text(resizeResult)
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.success)
                    }
                }
            }

            Text("For the full picture, including the app itself, open the Settings app › General › iPhone Storage › Mailbag. Copies you save to Photos count toward your Photos library, not Mailbag.")
                .mailbagFont(.caption)
                .foregroundStyle(Palette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: scanSize)
    }

    private func refreshStorage() async {
        bytesUsed = await StorageMeter.bytesUsed()
    }

    /// Re-saves any scan larger than the chosen size, one card at a time off the main actor.
    private func shrinkSavedCards() async {
        let maxEdge = scanSize.longEdge
        let before = await StorageMeter.bytesUsed()
        let cards = postcards
        resizeResult = nil
        var changed = 0
        for (index, card) in cards.enumerated() {
            resizeProgress = (index + 1, cards.count)
            for side in PostcardSide.allCases {
                guard let data = card.imageData(for: side) else { continue }
                let smaller = await Task.detached(priority: .userInitiated) {
                    ImageProcessing.downsizedData(data, maxDimension: maxEdge)
                }.value
                if let smaller, smaller.count < data.count {
                    card.setImageData(smaller, for: side)
                    changed += 1
                }
            }
            if index % 5 == 4 { modelContext.saveReportingFailure() }
        }
        let saved = modelContext.saveReportingFailure()
        resizeProgress = nil
        await refreshStorage()
        let freed = max(0, before - (bytesUsed ?? before))
        guard saved else {
            resizeResult = "The smaller scans couldn’t be saved yet. Mailbag will try again; your cards are unchanged until then."
            return
        }
        resizeResult = changed == 0
            ? "Everything was already \(scanSize.title) or smaller."
            : "Shrank \(changed) \(changed == 1 ? "scan" : "scans") and freed about \(freed.formatted(.byteCount(style: .file)))."
    }

    /// Plain-language summary of what the current choice means: free and on-device,
    /// or more accurate but billed to the user's own account.
    private var modeExplanation: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: provider == .off ? "iphone" : "sparkles")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(provider == .off ? Palette.success : Palette.airmailBlue)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(provider == .off ? "Off: reads on your iPhone" : "On: reads with \(provider.title)")
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.ink)
                Text(provider == .off
                     ? "Mailbag uses your iPhone’s built-in text recognition. It’s free and nothing leaves your phone. It does well with printed text and neat handwriting, but can stumble on messy or stylized writing."
                     : "Each new card and letter is read by \(provider.title), which is much more accurate with handwriting. Every read uses \(provider.title) tokens billed to your own account: roughly half a cent per card, and a cent or two per letter page, with the recommended model. Your iPhone still reads everything first, and that reading is kept if \(provider.title) can’t be reached.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.paper))
        .accessibilityElement(children: .combine)
    }

    private var checkRow: some View {
        HStack(spacing: 12) {
            Button {
                Task { await checkKey() }
            } label: {
                Text(check == .checking ? "Checking…" : "Check key")
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(apiKey.isEmpty || check == .checking)
            .frame(maxWidth: 160)

            switch check {
            case .idle, .checking:
                EmptyView()
            case .ok:
                Label("Works", systemImage: "checkmark.circle.fill")
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.success)
            case .failed(let message):
                Text(message)
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.airmailRed)
            }
        }
    }

    private func loadProviderSettings() {
        guard provider != .off else { return }
        apiKey = KeychainStore.string(for: provider.keychainAccount) ?? ""
        model = UserDefaults.standard.string(forKey: provider.modelSettingKey) ?? provider.defaultModel
        check = .idle
    }

    private func checkKey() async {
        check = .checking
        let reader = AIReader(provider: provider, model: model.isEmpty ? provider.defaultModel : model, apiKey: apiKey)
        do {
            try await reader.verify()
            check = .ok
        } catch {
            check = .failed(error.localizedDescription)
        }
    }
}

private extension Binding where Value == String {
    var asScanSize: Binding<ScanSize> {
        Binding<ScanSize>(
            get: { ScanSize(rawValue: wrappedValue) ?? ScanSize.defaultSize },
            set: { wrappedValue = $0.rawValue }
        )
    }

    /// Bridges the stored raw value to the provider enum for the pill picker.
    var asProvider: Binding<AIProvider> {
        Binding<AIProvider>(
            get: { AIProvider(rawValue: wrappedValue) ?? .off },
            set: { wrappedValue = $0.rawValue }
        )
    }
}
