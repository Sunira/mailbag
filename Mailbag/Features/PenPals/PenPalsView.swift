import SwiftUI
import SwiftData

/// The Pen pals screen: everyone you write to, sorted by their last letter or by name.
struct PenPalsView: View {
    @Query(sort: \PenPal.name) private var allPenPals: [PenPal]
    @State private var addingPenPal = false
    @State private var scanRequest: LetterScanRequest?
    @State private var showingArchived = false
    @AppStorage("penPalSort") private var sort: PenPalSort = .recent
    /// Set by the bottom bar's buttons: ask whose letter it is, then scan (or import, when true).
    @State private var askingWhoseLetter: Bool?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var penPals: [PenPal] { allPenPals.filter { !$0.isArchived } }
    private var archived: [PenPal] { allPenPals.filter(\.isArchived) }

    private var sortedPenPals: [PenPal] {
        sort.sorted(penPals, name: \.name, lastDate: \.lastExchangeDate)
    }

    var body: some View {
        let now = Date.now
        let letterCount = penPals.reduce(0) { $0 + ($1.letters?.count ?? 0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MonoLabel("\(penPals.count) \(penPals.count == 1 ? "correspondent" : "correspondents") · \(letterCount) \(letterCount == 1 ? "letter" : "letters")")
                Text("Pen \(Text("pals").font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize)))")
                    .mailbagFont(.title)
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)

                if penPals.isEmpty {
                    emptyState
                } else {
                    PillPicker(options: PenPalSort.allCases, selection: $sort, title: \.title)
                        .padding(.top, 18)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Sort by")
                    ForEach(sortedPenPals) { penPal in
                        row(penPal, status: penPal.status(now: now))
                    }
                }
                if !archived.isEmpty {
                    Button(showingArchived ? "Hide archived" : "Show archived (\(archived.count))") {
                        withAnimation(.snappy) { showingArchived.toggle() }
                    }
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
                    .padding(.top, 20)
                    if showingArchived {
                        ForEach(archived) { penPal in
                            row(penPal, status: penPal.status(now: now))
                                .opacity(0.7)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Palette.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { scanBar }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { MonoLabel("Pen pals") }
            ToolbarItem(placement: .topBarTrailing) {
                CircleIconButton(systemName: "plus", accessibilityLabel: "Add a pen pal", visualSize: 36) {
                    addingPenPal = true
                }
            }
        }
        .sheet(isPresented: $addingPenPal) { PenPalEditView(penPal: nil) }
        .letterScanFlow($scanRequest)
    }

    @ViewBuilder
    private func scanMenu(for penPal: PenPal) -> some View {
        Button("Scan my letter to \(penPal.firstName)", systemImage: "camera") {
            scanRequest = LetterScanRequest(penPal: penPal, direction: .sent)
        }
        Button("Scan \(penPal.firstName)’s letter", systemImage: "camera") {
            scanRequest = LetterScanRequest(penPal: penPal, direction: .received)
        }
    }

    /// The portrait opens their profile; the rest of the row opens your letters.
    private func row(_ penPal: PenPal, status: CorrespondenceStatus) -> some View {
        HStack(spacing: 14) {
            NavigationLink(value: PenPalProfileRoute(penPal: penPal)) {
                PenPalRowPortrait(penPal: penPal)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(penPal.name)’s profile")

            NavigationLink(value: penPal) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(penPal.name)
                            .mailbagFont(.cardTitle)
                            .foregroundStyle(Palette.ink)
                        Text(status.summary(firstName: penPal.firstName))
                            .mailbagFont(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let badge = status.badge {
                        StatusBadge(text: badge.text, color: badge.color)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens your letters")
            }
            .buttonStyle(.plain)
            .contextMenu { scanMenu(for: penPal) }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("No pen pals yet")
                .mailbagFont(.hint)
                .foregroundStyle(Palette.ink)
            Text("Add someone you write to, then scan their letters and yours. Every page is kept, in order.")
                .mailbagFont(.body)
                .foregroundStyle(Palette.inkMuted)
            Button("Add a pen pal") { addingPenPal = true }
                .buttonStyle(OutlineButtonStyle())
                .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 60)
    }

    private var scanBar: some View {
        HStack(spacing: 12) {
            Button {
                askingWhoseLetter = true
            } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Palette.paper))
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Import a letter from Photos")

            Button {
                askingWhoseLetter = false
            } label: {
                Label("Scan a letter", systemImage: "camera")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.paper.opacity(0.94))
        // On the bar, so the question points at the buttons that asked it.
        .confirmationDialog(
            "Whose letter is it?",
            isPresented: Binding { askingWhoseLetter != nil } set: { if !$0 { askingWhoseLetter = nil } },
            titleVisibility: .visible,
            presenting: askingWhoseLetter
        ) { fromPhotos in
            Button("My letter to a pen pal") {
                scanRequest = LetterScanRequest(direction: .sent, fromPhotos: fromPhotos)
            }
            Button("A letter from a pen pal") {
                scanRequest = LetterScanRequest(direction: .received, fromPhotos: fromPhotos)
            }
        }
    }
}
