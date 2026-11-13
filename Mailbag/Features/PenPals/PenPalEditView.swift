import SwiftUI
import SwiftData

/// Add a pen pal, or change one's name, country, address and notes.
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

                field("Name") {
                    TextField("Aino Virtanen", text: $name)
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .country }
                        .mailbagFont(.body)
                        .fieldChrome()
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
    }

    private func save() {
        let target = penPal ?? {
            let created = PenPal(name: trimmedName, country: "")
            modelContext.insert(created)
            return created
        }()
        target.name = trimmedName
        target.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        target.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        try? modelContext.save()
        onSave(target)
        dismiss()
    }
}
