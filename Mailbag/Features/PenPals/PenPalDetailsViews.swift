import SwiftUI
import SwiftData

extension PenPalDetail.Kind {
    var heading: String {
        switch self {
        case .preference: "Likes and interests"
        case .lifeEvent: "Life events"
        case .date: "Dates to remember"
        }
    }
}

extension PenPal {
    var sortedDetails: [PenPalDetail] {
        (details ?? []).sorted { a, b in
            if a.kind == .date, b.kind == .date, (a.month, a.day) != (b.month, b.day) {
                // Dates in calendar order, ones without a month last.
                return (a.month == 0 ? 13 : a.month, a.day) < (b.month == 0 ? 13 : b.month, b.day)
            }
            return a.createdAt > b.createdAt
        }
    }
}

/// On a letter from a pen pal: asks the AI reader for what's worth remembering
/// about them, then lets you pick which details go on their profile.
struct LetterDetailsSection: View {
    @Bindable var letter: Letter
    @Environment(\.modelContext) private var modelContext

    private enum Phase: Equatable {
        case idle
        case finding(provider: String)
        case found([FoundDetail])
        case failed(String)
    }

    @State private var phase: Phase = .idle
    @State private var chosen: Set<UUID> = []
    /// Looked up when the section appears, not on every redraw (it reads the Keychain).
    @State private var reader: AIReader?

    private var name: String { letter.penPal?.firstName ?? "your pen pal" }
    private var fromThisLetter: Int { letter.details?.count ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MonoLabel("For \(name)’s profile")
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
        .onAppear { reader = AIReader.configured() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle, .failed:
            if fromThisLetter > 0 {
                Text("\(fromThisLetter) \(fromThisLetter == 1 ? "detail" : "details") from this letter \(fromThisLetter == 1 ? "is" : "are") on \(name)’s profile.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.success)
            }
            if case .failed(let message) = phase {
                Text(message)
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.airmailRed)
            }
            if let reader {
                Text("\(reader.provider.title) can pick out what \(name) likes, what’s happening in their life, and dates worth remembering. You choose what to keep.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Button(fromThisLetter > 0 ? "Look again" : "Find details about \(name)") {
                    Task { await find(with: reader) }
                }
                .buttonStyle(OutlineButtonStyle())
                .disabled(letter.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Text("Turn on Claude or OpenAI in Settings to pick out what \(name) likes, what’s happening in their life, and dates worth remembering.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .finding(let provider):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                MonoLabel("Reading with \(provider)")
            }
            .frame(minHeight: 44)

        case .found(let details):
            if details.isEmpty {
                Text("Nothing new about \(name) in this letter.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                Button("OK") { phase = .idle }
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(minHeight: 44)
            } else {
                ForEach(details) { detail in
                    suggestionRow(detail)
                }
                Button(chosen.isEmpty ? "Choose details to add" : "Add \(chosen.count) to \(name)’s profile") {
                    add(details.filter { chosen.contains($0.id) })
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(chosen.isEmpty)
                .padding(.top, 4)
                Button("Not now") { phase = .idle }
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private func suggestionRow(_ detail: FoundDetail) -> some View {
        let isOn = chosen.contains(detail.id)
        return Button {
            if isOn { chosen.remove(detail.id) } else { chosen.insert(detail.id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundStyle(isOn ? Palette.airmailBlue : Palette.rule)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.text)
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    MonoLabel([detail.kind.heading, detail.date.formatted].compactMap { $0 }.joined(separator: " · "))
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func find(with reader: AIReader) async {
        phase = .finding(provider: reader.provider.title)
        let known = (letter.penPal?.details ?? []).map(\.text)
        do {
            let found = try await reader.findDetails(
                in: letter.transcript,
                from: letter.penPal?.name ?? "my pen pal",
                letterDate: letter.sentDate ?? letter.date,
                alreadyKnown: known
            )
            chosen = Set(found.map(\.id))
            phase = .found(found)
        } catch {
            phase = .failed("\(reader.provider.title) couldn’t read it: \(error.localizedDescription)")
        }
    }

    private func add(_ details: [FoundDetail]) {
        guard let penPal = letter.penPal else { return }
        for found in details {
            let detail = PenPalDetail(kind: found.kind, text: found.text, date: found.date)
            modelContext.insert(detail)
            detail.penPal = penPal
            detail.letter = letter
        }
        modelContext.saveReportingFailure()
        chosen = []
        phase = .idle
    }
}

/// On a pen pal's page: everything you've kept about them, grouped.
struct PenPalDetailsCard: View {
    let penPal: PenPal
    var showsTitle = true
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let details = penPal.sortedDetails
        if !details.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                if showsTitle {
                    Text("About \(penPal.firstName)")
                        .mailbagFont(.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(PenPalDetail.Kind.allCases, id: \.self) { kind in
                    let group = details.filter { $0.kind == kind }
                    if !group.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            MonoLabel(kind.heading)
                            ForEach(group) { detail in
                                row(detail)
                            }
                        }
                    }
                }
                Text("Hold a detail to remove it.")
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    private func row(_ detail: PenPalDetail) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if detail.kind == .preference {
                Image(systemName: InterestIcon.symbol(for: detail.text) ?? "circle.fill")
                    .font(.system(size: InterestIcon.symbol(for: detail.text) == nil ? 6 : 15, weight: .medium))
                    .foregroundStyle(Palette.airmailBlue)
                    .frame(width: 22)
                    .accessibilityHidden(true)
            }
            Text(detail.text)
                .mailbagFont(.body)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            if let date = detail.partialDate.formatted {
                MonoLabel(date, color: Palette.ink)
            }
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { remove(detail) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Remove") { remove(detail) }
    }

    private func remove(_ detail: PenPalDetail) {
        modelContext.delete(detail)
        modelContext.saveReportingFailure()
    }
}

/// Drag a saved letter's pages into the right order.
struct ReorderPagesView: View {
    let letter: Letter
    @Environment(\.dismiss) private var dismiss
    @State private var order: [LetterPage] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(order.enumerated()), id: \.element.persistentModelID) { index, page in
                    HStack(spacing: 14) {
                        Group {
                            if let thumbnail = page.thumbnail {
                                Image(uiImage: thumbnail).resizable().scaledToFill()
                            } else {
                                Palette.card
                            }
                        }
                        .frame(width: 44, height: 60)
                        .clipped()
                        .overlay(Rectangle().strokeBorder(Palette.rule, lineWidth: 1))
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Page \(index + 1)")
                                .mailbagFont(.label)
                                .foregroundStyle(Palette.ink)
                            let firstLine = page.recognizedText.split(separator: "\n").first.map(String.init) ?? ""
                            if !firstLine.isEmpty {
                                Text(firstLine)
                                    .mailbagFont(.caption)
                                    .foregroundStyle(Palette.inkMuted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(Palette.card)
                }
                .onMove { from, to in order.move(fromOffsets: from, toOffset: to) }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper.ignoresSafeArea())
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        LetterPages.reorder(letter, to: order)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .onAppear { order = letter.sortedPages }
    }
}

enum LetterPages {
    /// Renumbers the pages. A transcript that's still just the pages' text, in the
    /// old order, follows the new order; one you've edited is left alone.
    @MainActor
    static func reorder(_ letter: Letter, to order: [LetterPage]) {
        let before = LetterText.transcript(fromPages: letter.sortedPages.map(\.recognizedText))
        let followsPages = letter.transcript.trimmingCharacters(in: .whitespacesAndNewlines) == before.trimmingCharacters(in: .whitespacesAndNewlines)
        for (index, page) in order.enumerated() { page.index = index }
        if followsPages {
            letter.transcript = LetterText.transcript(fromPages: order.map(\.recognizedText)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
