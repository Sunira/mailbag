import SwiftUI
import SwiftData

/// Pushes a pen pal's profile (see `CollectionView`'s destinations). From the
/// letters screen, its "Letters" button goes back instead of pushing them again.
struct PenPalProfileRoute: Hashable {
    let penPal: PenPal
    var fromLetters = false
}

/// Who a pen pal is: portrait, last letters each way, address, and what you've
/// learned from their letters. The letters themselves are on `PenPalView`.
struct PenPalProfileView: View {
    let penPal: PenPal
    var fromLetters = false

    @Environment(\.dismiss) private var dismiss
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PenPalProfileHeader(penPal: penPal)
                LastLettersRow(penPal: penPal)
                    .padding(.top, 20)
                PenPalAddressTile(penPal: penPal, onEdit: { editing = true })
                    .padding(.top, 12)
                PenPalDetailsList(penPal: penPal)
                    .padding(.top, 26)
                lettersButton
                    .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Palette.paper.ignoresSafeArea())
        .containerBackground(Palette.paper, for: .navigation)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = true } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Edit \(penPal.firstName)")
            }
        }
        .sheet(isPresented: $editing) { PenPalEditView(penPal: penPal) }
    }

    @ViewBuilder
    private var lettersButton: some View {
        let count = penPal.letters?.count ?? 0
        let title = count == 0 ? "Letters with \(penPal.firstName)" : "Letters with \(penPal.firstName) (\(count))"
        if fromLetters {
            Button(title) { dismiss() }
                .buttonStyle(OutlineButtonStyle())
        } else {
            NavigationLink(value: penPal) { Text(title) }
                .buttonStyle(OutlineButtonStyle())
        }
    }
}

/// The address, styled like the "Last from" tiles in grey, with Copy. With no
/// address yet it says so, and tapping it opens Edit.
struct PenPalAddressTile: View {
    let penPal: PenPal
    let onEdit: () -> Void
    @State private var copied = false

    var body: some View {
        let label = PenPalAddress.label(name: penPal.name, address: penPal.address, country: penPal.country)
        if label.isEmpty {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("\(penPal.firstName)’s address")
                    Text("None yet")
                        .mailbagFont(.cardTitle)
                        .foregroundStyle(Palette.inkMuted)
                    Text("Add an address")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.airmailBlue)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16).fill(Palette.mistGray))
                .contentShape(RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("No address for \(penPal.firstName) yet")
            .accessibilityHint("Opens Edit")
            .accessibilityAddTraits(.isButton)
        } else {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("\(penPal.firstName)’s address")
                    Text(label)
                        .mailbagFont(.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button {
                    UIPasteboard.general.string = label
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .labelStyle(CopyLabelStyle())
                        .foregroundStyle(copied ? Palette.success : Palette.airmailBlue)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -12)
                .accessibilityLabel(copied ? "Copied" : "Copy address")
                .sensoryFeedback(.success, trigger: copied) { _, isNowCopied in isNowCopied }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Palette.mistGray))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .contextMenu {
                Button("Copy address", systemImage: "doc.on.doc") { UIPasteboard.general.string = label }
                Button("Edit address", systemImage: "pencil", action: onEdit)
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
    }
}

/// A small icon and an uppercase DM Mono word, for the address tile's Copy.
private struct CopyLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 12, weight: .semibold))
            configuration.title
                .textCase(.uppercase)
                .mailbagFont(.mono)
                .tracking(1.6)
        }
    }
}

/// What you've learned about a pen pal from their letters, as lists: likes,
/// life events, dates. Hold a row to remove it.
struct PenPalDetailsList: View {
    let penPal: PenPal
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let details = penPal.sortedDetails
        VStack(alignment: .leading, spacing: 22) {
            if details.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(PenPalDetail.Kind.preference.heading)
                        .accessibilityAddTraits(.isHeader)
                    Text("Nothing here yet. Open one of \(penPal.firstName)’s letters and tap “Find details about \(penPal.firstName)” to pick out what they like, what’s happening in their life, and dates to remember.")
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(PenPalDetail.Kind.allCases, id: \.self) { kind in
                    let group = details.filter { $0.kind == kind }
                    if !group.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .firstTextBaseline) {
                                MonoLabel(kind.heading)
                                    .accessibilityAddTraits(.isHeader)
                                Spacer(minLength: 8)
                                if kind == .preference {
                                    MonoLabel("From their letters")
                                }
                            }
                            .padding(.bottom, 4)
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
        }
    }

    private func row(_ detail: PenPalDetail) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(for: detail))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.airmailBlue)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Palette.card))
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(detail.text)
                    .mailbagFont(.body)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let date = detail.partialDate.formatted {
                    Text(date)
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { remove(detail) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Remove") { remove(detail) }
    }

    private func symbol(for detail: PenPalDetail) -> String {
        switch detail.kind {
        case .preference: InterestIcon.symbol(for: detail.text) ?? "heart"
        case .lifeEvent: "star"
        case .date: "calendar"
        }
    }

    private func remove(_ detail: PenPalDetail) {
        modelContext.delete(detail)
        modelContext.saveReportingFailure()
    }
}

/// A pen pal's portrait for list rows, with their country code on a small
/// crooked stamp tucked on its corner.
struct PenPalRowPortrait: View {
    let penPal: PenPal

    var body: some View {
        PenPalPortrait(penPal: penPal, size: 48)
            .overlay(alignment: .bottomTrailing) {
                if let code = CountryCode.code(for: penPal.country) {
                    Text(code)
                        .mailbagFont(.mono)
                        .tracking(1)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Palette.card)
                        .overlay(Rectangle().strokeBorder(Palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])))
                        .rotationEffect(.degrees(-6))
                        .offset(x: 6, y: 4)
                        .accessibilityHidden(true)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}
