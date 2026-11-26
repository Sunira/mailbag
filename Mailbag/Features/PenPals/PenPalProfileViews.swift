import SwiftUI
import SwiftData

extension PenPal {
    var gender: PenPalGender {
        get { PenPalGender(rawValue: genderRaw) ?? .notSet }
        set { genderRaw = newValue.rawValue }
    }

    var avatarAssetName: String {
        Avatar.assetName(gender: gender, choice: avatarChoice, seed: createdAt)
    }

    /// The latest letter each way (by the date it's filed under).
    func lastLetter(_ direction: PostcardDirection) -> Letter? {
        (letters ?? []).filter { $0.direction == direction }.max { $0.date < $1.date }
    }

    var interests: [String] {
        sortedDetails.filter { $0.kind == .preference }.map(\.text)
    }
}

/// A pen pal's face: their photo if you've added one, otherwise a drawn portrait.
struct PenPalPortrait: View {
    let penPal: PenPal
    var size: CGFloat = 120
    @State private var photo: UIImage?

    var body: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Image(penPal.avatarAssetName).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .padding(size * 0.04)
        .background(Circle().fill(Palette.card))
        .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: Palette.ink.opacity(0.14), radius: 10, y: 6)
        .accessibilityHidden(true)
        .task(id: penPal.photoData) {
            let data = penPal.photoData
            photo = await Task.detached(priority: .userInitiated) { data.flatMap(UIImage.init(data:)) }.value
        }
    }
}

/// Portrait, then the name with the location to its right.
struct PenPalProfileHeader: View {
    let penPal: PenPal

    var body: some View {
        VStack(spacing: 16) {
            PenPalPortrait(penPal: penPal, size: 128)
                .frame(maxWidth: .infinity)

            HStack(alignment: .center, spacing: 12) {
                Text(penPal.name)
                    .mailbagFont(.title)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !location.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "mappin")
                            .font(.system(size: 12, weight: .semibold))
                            .accessibilityHidden(true)
                        MonoLabel(location.replacingOccurrences(of: ", ", with: ",\n"), color: Palette.ink)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Palette.airmailRed)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Lives in \(location)")
                }
            }
        }
    }

    /// The city from the last line of the address that isn't the country, then the country.
    private var location: String {
        PenPalLocation.text(address: penPal.address, country: penPal.country)
    }
}

enum PenPalLocation {
    /// "Tampere, Finland" when the address has a recognisable city line, else just the country.
    static func text(address: String, country: String) -> String {
        let country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = address
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.caseInsensitiveCompare(country) != .orderedSame }
        guard lines.count >= 2, let last = lines.last else { return country }
        // "33100 Tampere" or "Tampere 33100": drop the postcode, keep the words.
        let city = last
            .split(separator: " ")
            .filter { !$0.contains(where: \.isNumber) }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        guard !city.isEmpty, city.count <= 28 else { return country }
        return country.isEmpty ? city : "\(city), \(country)"
    }
}

/// Two soft tiles: when their last letter came, and when you last sent one.
struct LastLettersRow: View {
    let penPal: PenPal

    var body: some View {
        HStack(spacing: 12) {
            tile(title: "Last from \(penPal.firstName)", letter: penPal.lastLetter(.received), fill: Palette.mistBlue)
            tile(title: "Last from you", letter: penPal.lastLetter(.sent), fill: Palette.mistRose)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(title: String, letter: Letter?, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let letter {
                Text(letter.date.formatted(.dateTime.day().month(.abbreviated).year()))
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(Self.ago(from: letter.date))
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            } else {
                Text("None yet")
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.inkMuted)
                Text(" ").mailbagFont(.caption).accessibilityHidden(true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).fill(fill))
        .accessibilityElement(children: .combine)
    }

    nonisolated static func ago(from date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<0: return "Not yet"
        case 0: return "Today"
        case 1: return "Yesterday"
        default: return "\(days) days ago"
        }
    }
}

enum PenPalAddress {
    /// The address as you'd write it on an envelope: their name first unless the address
    /// already starts with it, then the address, then the country unless it already ends with it.
    /// Empty when there's no address.
    static func label(name: String, address: String, country: String) -> String {
        var lines = address
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstName = name.split(separator: " ").first.map(String.init) ?? name
        if !firstName.isEmpty, lines[0].range(of: firstName, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
            lines.insert(name, at: 0)
        }
        let country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        if !country.isEmpty, lines.last?.caseInsensitiveCompare(country) != .orderedSame {
            lines.append(country)
        }
        return lines.joined(separator: "\n")
    }
}

