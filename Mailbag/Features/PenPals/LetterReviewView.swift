import SwiftUI
import SwiftData

/// Check a freshly scanned letter: put the pages in order, say who it's from or
/// to and when, look over what was read, then file it with the pen pal.
struct LetterReviewView: View {
    @Bindable var draft: LetterDraft

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<PenPal> { !$0.isArchived }, sort: \PenPal.name) private var penPals: [PenPal]
    @State private var addingPenPal = false
    @State private var confirmingDiscard = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                pagesStrip.padding(.top, 18)
                penPalField.padding(.top, 24)
                directionField.padding(.top, 20)
                datesField.padding(.top, 20)
                transcriptField.padding(.top, 24)

                Button {
                    Task { await save() }
                } label: {
                    if draft.isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Text("Tuck it into the mailbag")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!draft.canSave)
                .opacity(draft.canSave ? 1 : 0.5)
                .padding(.top, 28)

                if draft.penPal == nil {
                    Text("Choose who the letter is from or to first.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .background(Palette.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .task { await draft.readPages() }
        .onDisappear { draft.cancelReading() }
        // A swipe shouldn't throw away a scanned letter; the X asks first.
        .interactiveDismissDisabled()
        .saveFailureAlert($draft.saveError)
        .confirmationDialog("Discard this letter?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard \(draft.pages.count) \(draft.pages.count == 1 ? "page" : "pages")", role: .destructive) { dismiss() }
            Button("Keep reviewing", role: .cancel) {}
        } message: {
            Text("The scanned pages aren’t saved anywhere else.")
        }
        .sheet(isPresented: $addingPenPal) {
            PenPalEditView(penPal: nil) { created in
                draft.penPal = created
            }
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                MonoLabel("Review")
                Spacer()
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Discard this scan") { confirmingDiscard = true }
            }
            .padding(.top, 16)
            Text("A letter of \(draft.pages.count) \(draft.pages.count == 1 ? "page" : "pages")")
                .mailbagFont(.title)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The pages in order, each with buttons to move it or take it out.
    private var pagesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(draft.pages.enumerated()), id: \.offset) { index, page in
                    VStack(spacing: 6) {
                        ThumbnailImage(image: page, contentMode: .fit)
                            .frame(height: 150)
                            .background(Palette.card)
                            .shadow(color: Palette.ink.opacity(0.15), radius: 4, y: 2)
                            .accessibilityLabel("Page \(index + 1)")
                        MonoLabel("Page \(index + 1)")
                        HStack(spacing: 0) {
                            pageButton("chevron.left", label: "Move page \(index + 1) earlier", disabled: index == 0) {
                                draft.movePage(at: index, by: -1)
                            }
                            pageButton("trash", label: "Remove page \(index + 1)", disabled: draft.pages.count == 1) {
                                draft.removePage(at: index)
                            }
                            pageButton("chevron.right", label: "Move page \(index + 1) later", disabled: index == draft.pages.count - 1) {
                                draft.movePage(at: index, by: 1)
                            }
                        }
                        if draft.canUndoCrop(at: index) {
                            pageButton("crop", label: "Undo crop on page \(index + 1)", disabled: false) {
                                Task { await draft.undoCrop(at: index) }
                            }
                        }
                    }
                }
                ForEach(Array(draft.envelope.enumerated()), id: \.offset) { index, side in
                    VStack(spacing: 6) {
                        ThumbnailImage(image: side, contentMode: .fit)
                            .frame(height: 150)
                            .padding(4)
                            .background(AirmailFrame { Color.clear })
                            .accessibilityLabel(index == 0 ? "Envelope front" : "Envelope back")
                        MonoLabel(index == 0 ? "Envelope" : "Envelope back")
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func pageButton(_ systemName: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.airmailBlue)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
        .accessibilityLabel(label)
    }

    private var penPalField: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Pen pal")
            Menu {
                ForEach(penPals) { penPal in
                    Button(penPal.name) { draft.penPal = penPal }
                }
                Divider()
                Button("New pen pal…", systemImage: "plus") { addingPenPal = true }
            } label: {
                HStack {
                    Text(draft.penPal?.name ?? "Choose a pen pal")
                        .mailbagFont(.body)
                        .foregroundStyle(draft.penPal == nil ? Palette.inkMuted : Palette.ink)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .fieldChrome()
            }
            .accessibilityLabel("Pen pal")
            .accessibilityValue(draft.penPal?.name ?? "None chosen")
        }
    }

    private var directionField: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Whose letter")
            PillPicker(
                options: PostcardDirection.allCases,
                selection: Binding { draft.direction } set: { draft.setDirection($0) }
            ) { direction in
                guard direction == .received else { return "My letter" }
                return draft.penPal.map { "\($0.firstName)’s letter" } ?? "Their letter"
            }
        }
    }

    private var datesField: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Dates")
            dateRow(
                title: draft.direction == .received ? "Postmarked" : "Posted",
                isOn: $draft.knowsSentDate,
                date: $draft.sentDate
            )
            dateRow(
                title: draft.direction == .received ? "Arrived" : "Arrived there",
                isOn: $draft.knowsReceivedDate,
                date: $draft.receivedDate
            )
        }
    }

    private func dateRow(title: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        HStack {
            Toggle(isOn: isOn.animation(.snappy)) {
                Text(title)
                    .mailbagFont(.body)
                    .foregroundStyle(Palette.ink)
            }
            .toggleStyle(.switch)
            .tint(Palette.airmailBlue)
            .fixedSize()
            Spacer()
            if isOn.wrappedValue {
                DatePicker(title, selection: date, in: ...Date.now, displayedComponents: .date)
                    .labelsHidden()
            } else {
                Text("Not known")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .frame(minHeight: 48)
    }

    private var transcriptField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                MonoLabel("Transcript")
                Spacer()
                if draft.isReading {
                    ProgressView().controlSize(.small)
                    MonoLabel("Reading")
                } else {
                    switch draft.aiStatus {
                    case .reading(let provider):
                        ProgressView().controlSize(.small)
                        MonoLabel("Reading with \(provider)")
                    case .done(let provider):
                        MonoLabel("Read by \(provider) · edit freely", color: Palette.success)
                    case .off, .failed:
                        MonoLabel("Read on this iPhone · edit freely")
                    }
                }
            }
            if case .failed(let provider, let message) = draft.aiStatus {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(provider) couldn’t read it: \(message) Using on-device reading.")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.airmailRed)
                    Spacer(minLength: 0)
                    Button("Try again") {
                        Task { await draft.readPages() }
                    }
                    .mailbagFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
                }
            }
            TextEditor(text: $draft.transcript)
                .mailbagFont(.message)
                .foregroundStyle(Palette.airmailBlue)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 160)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.rule.opacity(0.8), lineWidth: 1))
                .accessibilityLabel("Transcript")
        }
    }

    // MARK: Saving

    private func save() async {
        guard await draft.saveLetter(in: modelContext) != nil else { return }
        dismiss()
    }
}
