import SwiftUI
import SwiftData

/// How the Stamps page lays out its stamps.
enum StampOrder: String, CaseIterable, Hashable {
    case date, country

    var title: String {
        switch self {
        case .date: "By date"
        case .country: "By country"
        }
    }
}

/// One country's stamps, for the By country layout.
struct StampGroup: Equatable {
    let country: String
    let items: [Int]  // indices into the list that was grouped
}

enum StampShelf {
    /// Groups stamps by country name (case-insensitive), countries A to Z with
    /// unnamed ones last; each country's stamps keep their incoming order.
    static func byCountry(_ countries: [String]) -> [StampGroup] {
        var order: [String] = []
        var members: [String: (name: String, items: [Int])] = [:]
        for (index, raw) in countries.enumerated() {
            let name = raw.trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            if members[key] == nil {
                members[key] = (name, [])
                order.append(key)
            }
            members[key]!.items.append(index)
        }
        return order
            .sorted { a, b in
                if a.isEmpty != b.isEmpty { return b.isEmpty }
                return a.localizedStandardCompare(b) == .orderedAscending
            }
            .map { StampGroup(country: members[$0]!.name, items: members[$0]!.items) }
    }
}

/// The Mailbag's fourth page: stamps cut from the backs of every card, loose on the
/// paper like the postcards, by date or by country.
struct StampsPage: View {
    /// Every stamp, newest card first, already matched against search.
    let stamps: [Stamp]
    let isSearching: Bool
    /// True while saved cards are still being searched for stamps.
    let isLooking: Bool

    @AppStorage("stampOrder") private var order: StampOrder = .date
    @State private var cutout: StampCutout?

    private static let tilts: [Double] = [-2.5, 1.5, -1, 2, -1.5, 2.5, 1, -2]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                MonoLabel(countLabel)
                Spacer(minLength: 8)
                OrderToggle(selection: $order)
            }
            .padding(.horizontal, 24)

            if stamps.isEmpty {
                empty
            } else if order == .date {
                grid(Array(stamps.indices))
            } else {
                ForEach(StampShelf.byCountry(stamps.map { $0.postcard?.country ?? "" }), id: \.country) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(group.country.isEmpty ? "Somewhere" : group.country)
                                .mailbagFont(.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            MonoLabel(group.items.count == 1 ? "1 stamp" : "\(group.items.count) stamps")
                        }
                        .padding(.horizontal, 24)
                        grid(group.items)
                    }
                }
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 24)
        .animation(.snappy, value: order)
        .stampCutout($cutout)
    }

    private var countLabel: String {
        switch stamps.count {
        case 0: isLooking ? "Looking for stamps…" : "No stamps yet"
        case 1: "1 stamp"
        default: "\(stamps.count) stamps"
        }
    }

    private func grid(_ indices: [Int]) -> some View {
        LazyVGrid(columns: columns, spacing: 22) {
            ForEach(indices, id: \.self) { index in
                let stamp = stamps[index]
                if let postcard = stamp.postcard {
                    NavigationLink(value: postcard) {
                        StampTile(stamp: stamp, postcard: postcard, tilt: Self.tilts[index % Self.tilts.count], showsCountry: order == .date)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Adjust the stamp", systemImage: "crop") {
                            Task { cutout = await StampCutout.make(for: postcard, stamp: stamp) }
                        }
                        Button("Remove stamp", systemImage: "trash", role: .destructive) {
                            withAnimation(.snappy) { postcard.removeStamp(stamp) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text(isSearching ? "Nothing matches that" : (isLooking ? "Looking for stamps…" : "No stamps yet"))
                .mailbagFont(.hint)
                .foregroundStyle(Palette.ink)
            Text(isSearching
                 ? "Try another country or ID, or swipe to another page."
                 : "Stamps on the cards you receive are cut from the back and kept here. You can cut one out yourself on the card’s page.")
                .mailbagFont(.body)
                .foregroundStyle(Palette.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 44)
    }
}

private struct StampTile: View {
    let stamp: Stamp
    let postcard: Postcard
    let tilt: Double
    let showsCountry: Bool

    var body: some View {
        VStack(spacing: 8) {
            StampImage(stamp: stamp, width: 92)
                .rotationEffect(.degrees(tilt))
                .frame(maxWidth: .infinity)
            VStack(spacing: 1) {
                if showsCountry {
                    Text(postcard.country.isEmpty ? "Somewhere" : postcard.country)
                        .mailbagFont(.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text(postcard.date.formatted(.dateTime.day().month(.abbreviated)))
                    .mailbagFont(.mono)
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Stamp from \(postcard.country.isEmpty ? "somewhere" : postcard.country), \(postcard.date.formatted(date: .abbreviated, time: .omitted))")
        .accessibilityHint("Opens its postcard")
    }
}

/// A small two-way switch ("By date · By country"), lighter than the page pills above it.
private struct OrderToggle: View {
    @Binding var selection: StampOrder

    var body: some View {
        HStack(spacing: 2) {
            ForEach(StampOrder.allCases, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(option.title)
                        .mailbagFont(.caption)
                        .foregroundStyle(isSelected ? Palette.paper : Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 30)
                        .background(Capsule().fill(isSelected ? Palette.ink : .clear))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background(Capsule().strokeBorder(Palette.rule, lineWidth: 1.5).frame(height: 36))
        .animation(.snappy(duration: 0.2), value: selection)
    }
}
