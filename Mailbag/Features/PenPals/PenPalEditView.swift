import SwiftUI
import SwiftData
import PhotosUI

/// Add a pen pal, or change their portrait, name, gender, country, address and notes.
struct PenPalEditView: View {
    /// Nil to add a new pen pal.
    let penPal: PenPal?
    var onSave: (PenPal) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var country = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var gender: PenPalGender = .notSet
    @State private var photoData: Data?
    @State private var avatarChoice = -1
    @State private var photoItem: PhotosPickerItem?
    @State private var saveErrorMessage: String?
    /// Stands in for "when they were added", so a new pen pal's automatic portrait doesn't change on save.
    @State private var seed = Date.now
    @State private var hasLoaded = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, country, address, notes }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var countryIsUnknown: Bool {
        !country.trimmingCharacters(in: .whitespaces).isEmpty && CountryCode.code(for: country) == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    MonoLabel(penPal == nil ? "New pen pal" : "Edit pen pal")
                    Spacer()
                    CircleIconButton(systemName: "xmark", accessibilityLabel: "Cancel") { dismiss() }
                }
                .padding(.top, 16)

                portraitSection

                field("Name") {
                    TextField("Aino Virtanen", text: $name)
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .country }
                        .mailbagFont(.body)
                        .fieldChrome()
                }
                field("Gender") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        PillPicker(options: PenPalGender.allCases, selection: $gender) { $0.title }
                    }
                    .scrollClipDisabled()
                    Text("Picks which drawn portraits fit, when there’s no photo.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                field("Country") {
                    TextField("Finland", text: $country)
                        .textContentType(.countryName)
                        .focused($focus, equals: .country)
                        .submitLabel(.next)
                        .onSubmit { focus = .address }
                        .mailbagFont(.body)
                        .fieldChrome()
                    if countryIsUnknown {
                        Text("Mailbag doesn’t know that country, so it won’t show a stamp code.")
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                field("Address") {
                    TextField("Street, city, postcode", text: $address, axis: .vertical)
                        .textContentType(.fullStreetAddress)
                        .lineLimit(2...5)
                        .focused($focus, equals: .address)
                        .mailbagFont(.body)
                        .padding(.vertical, 12)
                        .fieldChrome()
                }
                field("Notes") {
                    TextField("Likes stamps with birds, has a cat called Kuu", text: $notes, axis: .vertical)
                        .lineLimit(2...6)
                        .focused($focus, equals: .notes)
                        .mailbagFont(.body)
                        .padding(.vertical, 12)
                        .fieldChrome()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        // The button sits in a bar under the form, so it rides up with the keyboard.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(penPal == nil ? "Add pen pal" : "Save", action: save)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(trimmedName.isEmpty)
                .opacity(trimmedName.isEmpty ? 0.5 : 1)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .background(Palette.paper)
        }
        .background(Palette.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: load)
        .saveFailureAlert($saveErrorMessage)
    }

    private var portraitSection: some View {
        VStack(spacing: 14) {
            Group {
                if let photoData, let image = UIImage(data: photoData) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(Avatar.assetName(gender: gender, choice: avatarChoice, seed: seed)).resizable().scaledToFill()
                }
            }
            .frame(width: 104, height: 104)
            .clipShape(Circle())
            .padding(4)
            .background(Circle().fill(Palette.card))
            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            .accessibilityHidden(true)

            if photoData == nil {
                HStack(spacing: 10) {
                    ForEach(0..<Avatar.count, id: \.self) { index in
                        let isChosen = Avatar.index(choice: avatarChoice, seed: seed) == index
                        Button {
                            avatarChoice = index
                        } label: {
                            Image("Avatars/\(Avatar.group(for: gender))-\(index + 1)")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(isChosen ? Palette.ink : .clear, lineWidth: 2).padding(-3))
                                .frame(minWidth: 48, minHeight: 48)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Portrait \(index + 1)")
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }

            // Read here, since the picker's label is built outside the main actor.
            let pickerTitle = photoData == nil ? "Use a photo" : "Choose another photo"
            HStack(spacing: 16) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text(pickerTitle)
                }
                if photoData != nil {
                    Button("Remove photo", role: .destructive) {
                        photoData = nil
                        photoItem = nil
                    }
                }
            }
            .mailbagFont(.label)
            .foregroundStyle(Palette.airmailBlue)
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
    }

    /// A square-ish, small copy is plenty for a portrait.
    private func loadPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let small = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let image = UIImage(data: data) else { return nil }
            return ImageProcessing.storageData(for: image, maxDimension: 800)
        }.value
        if let small { photoData = small }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel(title)
            content()
        }
    }

    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        guard let penPal else { return }
        name = penPal.name
        country = penPal.country
        address = penPal.address
        notes = penPal.notes
        gender = penPal.gender
        photoData = penPal.photoData
        avatarChoice = penPal.avatarChoice
        seed = penPal.createdAt
    }

    private func save() {
        let target = penPal ?? {
            let created = PenPal(name: trimmedName, country: "")
            created.createdAt = seed
            modelContext.insert(created)
            return created
        }()
        target.name = trimmedName
        target.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        target.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        target.gender = gender
        if target.photoData != photoData { target.photoData = photoData }
        target.avatarChoice = avatarChoice
        do {
            try modelContext.save()
        } catch {
            // A new pen pal is taken back out, so trying again doesn't add them twice.
            if penPal == nil { modelContext.delete(target) }
            saveErrorMessage = "\(target.name.isEmpty ? "This pen pal" : target.name) wasn’t saved. \(error.localizedDescription) Try again."
            return
        }
        onSave(target)
        dismiss()
    }
}
