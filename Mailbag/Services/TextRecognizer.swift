import Foundation
import UIKit
import Vision

/// A line of text Vision found, with its normalized bounding box
/// (0–1 coordinates, origin at the bottom-left, as Vision reports it).
struct RecognizedLine: Sendable, Equatable {
    var text: String
    var box: CGRect
}

struct RecognizedPostcard: Sendable, Equatable {
    /// A Postcrossing or Cardzilla ID (see `CardID`).
    var postcrossingID: String?
    /// The sender's country: the ID's first two letters.
    var countryCode: String?
    var message: String
    /// The country written at the end of the address, if one was read.
    var recipientCountryCode: String? = nil

    static let empty = RecognizedPostcard(postcrossingID: nil, countryCode: nil, message: "")

    /// Localized country name for the sender, e.g. "FI" → "Finland".
    var countryName: String? {
        countryCode.flatMap(CardID.countryName(for:))
    }

    /// The country to show for a card going this way: the sender for received cards,
    /// the recipient for sent ones (see `CardID.countryCode(for:id:senderCode:addressCode:)`).
    func countryName(for direction: PostcardDirection) -> String? {
        CardID.countryCode(for: direction, id: postcrossingID, senderCode: countryCode, addressCode: recipientCountryCode)
            .flatMap(CardID.countryName(for:))
    }
}

/// The two ID formats Mailbag understands.
enum CardID {
    enum Kind: String, CaseIterable, Sendable {
        /// "DE-1234567": sender's country, then a number.
        case postcrossing
        /// "DE-12345-US": sender's country, a number, then the recipient's country.
        case cardzilla

        var title: String {
            switch self {
            case .postcrossing: "Postcrossing"
            case .cardzilla: "Cardzilla"
            }
        }

        /// Where a received card gets registered. Both pages ask for the ID, so we copy it first.
        var registerURL: URL {
            switch self {
            case .postcrossing: URL(string: "https://www.postcrossing.com/receive")!
            case .cardzilla: URL(string: "https://cardzilla.eu/postcards/register/")!
            }
        }
    }

    /// Postcrossing's page for adding a picture to a card you sent. It only takes one
    /// while the card is still travelling, and only Postcrossing IDs have one.
    static func uploadURL(for id: String) -> URL? {
        let id = id.trimmingCharacters(in: .whitespaces).uppercased()
        guard kind(of: id) == .postcrossing else { return nil }
        return URL(string: "https://www.postcrossing.com/travelingpostcard/\(id)/upload")
    }

    /// Which service an already-tidied ID belongs to.
    static func kind(of id: String) -> Kind? {
        let id = id.uppercased()
        if id.wholeMatch(of: /[A-Z]{2}-[0-9]{1,9}-[A-Z]{2}/) != nil { return .cardzilla }
        if id.wholeMatch(of: /[A-Z]{2}-[0-9]{4,9}/) != nil { return .postcrossing }
        return nil
    }

    static func senderCountryCode(in id: String) -> String? {
        kind(of: id) == nil ? nil : String(id.uppercased().prefix(2))
    }

    /// Only Cardzilla IDs carry the recipient's country (the last two letters).
    static func recipientCountryCode(in id: String) -> String? {
        kind(of: id) == .cardzilla ? String(id.uppercased().suffix(2)) : nil
    }

    /// The country a card's Country field means: who sent it (received cards) or where it
    /// went (sent cards). A sent card goes to the Cardzilla ID's recipient, else the country
    /// at the end of the address; with neither it stays home, so it's the sender's own
    /// country (the ID's prefix, which is yours on a card you sent, or the phone's region).
    static func countryCode(for direction: PostcardDirection, id: String?, senderCode: String?, addressCode: String?, homeRegion: String? = Locale.current.region?.identifier) -> String? {
        let id = id?.trimmingCharacters(in: .whitespaces) ?? ""
        switch direction {
        case .received:
            return senderCode ?? senderCountryCode(in: id)
        case .sent:
            if let code = recipientCountryCode(in: id) { return code }
            if let addressCode { return addressCode }
            if let code = senderCode ?? senderCountryCode(in: id) { return code }
            return homeRegion.flatMap { isCountryCode($0) ? $0.uppercased() : nil }
        }
    }

    /// "Postcrossing ID", "Cardzilla ID", or "Postcard ID" while it's still unrecognizable.
    static func fieldLabel(for id: String) -> String {
        "\(kind(of: id.trimmingCharacters(in: .whitespaces))?.title ?? "Postcard") ID"
    }

    static let placeholder = "DE-1234567 or DE-123-US"

    static func countryName(for code: String) -> String? {
        Locale.current.localizedString(forRegionCode: code.uppercased())
    }

    static func isCountryCode(_ code: String) -> Bool {
        Locale.Region.isoRegions.contains(Locale.Region(code.uppercased()))
    }
}

enum TextRecognizer {
    /// Reads a scan of the back of a postcard. Runs off the main actor.
    static func read(_ image: UIImage) async -> RecognizedPostcard {
        PostcrossingParser.parse(await lines(in: image), isPortrait: ImageProcessing.isPortrait(image))
    }

    /// Every line of text Vision finds, so callers can re-parse with a different
    /// message area without running OCR again. Runs off the main actor.
    static func lines(in image: UIImage) async -> [RecognizedLine] {
        guard let cgImage = image.cgImage else { return [] }
        return (try? recognizeLines(in: cgImage)) ?? []
    }

    private static func recognizeLines(in cgImage: CGImage) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        // Images are normalized to `.up` before they get here.
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        try handler.perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return RecognizedLine(text: candidate.string, box: observation.boundingBox)
        }
    }
}

/// Pure parsing, kept separate from Vision so it can be unit-tested.
enum PostcrossingParser {
    /// Finds a card ID in a line of text: Cardzilla ("DE-12345-US") or Postcrossing
    /// ("FI-1234567"), tolerating the usual OCR slips: spaces around the hyphens,
    /// en/em dashes, lowercase, and O/I/L read in place of 0/1.
    static func cardID(in text: String) -> String? {
        cardzillaID(in: text) ?? postcrossingID(in: text)
    }

    /// Checked first, since a Cardzilla ID starts with something Postcrossing-shaped.
    static func cardzillaID(in text: String) -> String? {
        for match in text.matches(of: /\b([A-Za-z]{2})\s*[-–—]\s*([0-9OoIiLl]{1,9})(\s?)[-–—](\s?)([A-Za-z]{2})\b/) {
            // At least one genuine digit, so words like "AB-OLIO-CD" don't qualify.
            guard match.2.contains(where: \.isNumber) else { continue }
            let suffix = String(match.5)
            // "FI-1234567 - My friend…" isn't Cardzilla: when the second hyphen has spaces
            // around it, only accept a suffix written in capitals, like the rest of an ID.
            let spaced = !match.3.isEmpty || !match.4.isEmpty
            guard !spaced || suffix == suffix.uppercased() else { continue }
            guard CardID.isCountryCode(String(match.1)), CardID.isCountryCode(suffix) else { continue }
            return "\(match.1.uppercased())-\(digits(match.2))-\(suffix.uppercased())"
        }
        return nil
    }

    static func postcrossingID(in text: String) -> String? {
        let upper = text.uppercased()
        guard let match = upper.firstMatch(of: /\b([A-Z]{2})\s*[-–—]\s*([0-9OIL]{4,9})\b/) else {
            return nil
        }
        // Require at least one genuine digit so words like "AB-OLIO" don't qualify.
        guard match.2.contains(where: \.isNumber) else { return nil }
        return "\(match.1)-\(digits(match.2))"
    }

    /// Fixes letters OCR reads in place of digits.
    private static func digits(_ raw: Substring) -> String {
        String(raw.uppercased().map { character -> Character in
            switch character {
            case "O": "0"
            case "I", "L": "1"
            default: character
            }
        })
    }

    /// - Parameter isPortrait: portrait backs usually put the message above the address
    ///   rather than beside it, so the top half is treated as the message.
    ///   - messageRegion: an area the user chose (Vision's normalized coordinates).
    ///     When set, the message is exactly the lines inside it; otherwise it's guessed.
    static func parse(_ lines: [RecognizedLine], isPortrait: Bool = false, messageRegion: CGRect? = nil) -> RecognizedPostcard {
        var id: String?
        var messageLines: [RecognizedLine] = []

        for line in lines {
            if id == nil, let found = cardID(in: line.text) {
                id = found
                continue
            }
            messageLines.append(line)
        }

        let chosen: [RecognizedLine]
        if let messageRegion {
            chosen = messageLines.filter { isInside($0, messageRegion) }
        } else {
            // Landscape backs: message on the left half, address on the right.
            // Portrait backs: message on the top half (Vision's y axis points up).
            let cleaned = removingPrintedNoise(messageLines)
            let messageSide = cleaned.filter { isPortrait ? $0.box.midY > 0.5 : $0.box.midX < 0.5 }
            chosen = messageSide.isEmpty ? cleaned : messageSide
        }
        let bodyLines = chosen
            .sorted { $0.box.maxY > $1.box.maxY }  // top to bottom
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return RecognizedPostcard(
            postcrossingID: id,
            countryCode: id.map { String($0.prefix(2)) },
            message: bodyLines.joined(separator: " "),
            recipientCountryCode: addressCountryCode(in: messageLines, isPortrait: isPortrait)
        )
    }

    /// The country an address ends with: the lowest line on the address side (right half,
    /// or bottom half of a portrait back) that is a country's name, in English, the phone's
    /// language or a few common postal languages ("GERMANY", "Deutschland", "USA",
    /// "Japan / 日本"). Bare two-letter codes don't count, since "CA" or "IN" in an
    /// address is usually a state.
    static func addressCountryCode(in lines: [RecognizedLine], isPortrait: Bool) -> String? {
        let addressSide = lines
            .filter { isPortrait ? $0.box.midY < 0.55 : $0.box.midX > 0.45 }
            .sorted { $0.box.minY < $1.box.minY }  // bottom to top
        for line in addressSide {
            if let code = countryCode(inAddressLine: line.text) { return code }
        }
        return nil
    }

    static func countryCode(inAddressLine text: String) -> String? {
        let parts = [text] + text.split(whereSeparator: { "/|,–—".contains($0) }).map(String.init)
        for part in parts {
            let name = part.trimmingCharacters(in: CharacterSet.letters.inverted)
            guard name.count > 2 || name.uppercased() == "UK" else { continue }
            if let code = CountryCode.code(for: name, includingPostalLanguages: true) { return code }
        }
        return nil
    }

    /// A line counts as inside a chosen area when at least half of it is.
    static func isInside(_ line: RecognizedLine, _ region: CGRect) -> Bool {
        let box = line.box
        let overlap = box.intersection(region)
        guard !overlap.isNull, box.width > 0, box.height > 0 else { return false }
        return (overlap.width * overlap.height) / (box.width * box.height) >= 0.5
    }

    /// Drops the card's own printing: publisher and printer credits, web addresses,
    /// and small "POSTCARD"-style headings, which are usually fine print or hug an edge.
    static func removingPrintedNoise(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        let heights = lines.map(\.box.height).sorted()
        let medianHeight = heights.isEmpty ? 0 : heights[heights.count / 2]
        return lines.filter { !isPrintedNoise($0, medianHeight: medianHeight, lineCount: lines.count) }
    }

    static func isPrintedNoise(_ line: RecognizedLine, medianHeight: CGFloat, lineCount: Int) -> Bool {
        let lower = line.text.lowercased()

        // Credits and addresses nobody writes by hand.
        if lower.firstMatch(of: /www\.|https?:|\.(com|org|net|de|fr|co)\b|©|\(c\)|printed in|imprimé|gedruckt|stampato|isbn|all rights reserved|made in\s/) != nil {
            return true
        }

        let isFinePrint = lineCount >= 3 && medianHeight > 0 && line.box.height < medianHeight * 0.6
        let box = line.box
        let hugsEdge = box.maxY < 0.07 || box.minY > 0.93 || box.maxX < 0.07 || box.minX > 0.93
        let letters = line.text.filter(\.isLetter)
        let isAllCaps = letters.count >= 4 && String(letters) == String(letters).uppercased()
        let soundsPrinted = lower.firstMatch(of: /post ?card|carte postale|postkarte|cartolina|tarjeta postal|открытка|photo|foto|design|publisher|verlag|édition/) != nil

        if soundsPrinted && (isFinePrint || isAllCaps || hugsEdge) { return true }
        if isFinePrint && hugsEdge { return true }
        return false
    }
}
