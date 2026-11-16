import Testing
import CoreGraphics
import UIKit
@testable import Mailbag

struct PostcrossingParserTests {
    @Test("Finds a clean ID", arguments: [
        ("FI-1234567", "FI-1234567"),
        ("ID: US-9876543", "US-9876543"),
        ("de-4567890", "DE-4567890"),
    ])
    func findsCleanIDs(input: String, expected: String) {
        #expect(PostcrossingParser.cardID(in: input) == expected)
    }

    @Test("Tolerates common OCR slips")
    func toleratesOCRSlips() {
        #expect(PostcrossingParser.cardID(in: "JP - 2345678") == "JP-2345678")
        #expect(PostcrossingParser.cardID(in: "BR–3456789") == "BR-3456789")
        #expect(PostcrossingParser.cardID(in: "NL-67O9Ol2") == "NL-6709012")
    }

    @Test("Ignores text that only looks like an ID")
    func ignoresNonIDs() {
        #expect(PostcrossingParser.cardID(in: "Greetings from the lake!") == nil)
        #expect(PostcrossingParser.cardID(in: "HELLO-2024") == nil)
        #expect(PostcrossingParser.cardID(in: "AB-OOOO") == nil)
    }

    @Test("Keeps the left-hand message and drops the ID and address")
    func parsesBackOfCard() {
        let lines = [
            RecognizedLine(text: "FI-1234567", box: CGRect(x: 0.05, y: 0.9, width: 0.3, height: 0.05)),
            RecognizedLine(text: "Hello from the lake!", box: CGRect(x: 0.05, y: 0.7, width: 0.35, height: 0.05)),
            RecognizedLine(text: "It snowed today.", box: CGRect(x: 0.05, y: 0.6, width: 0.3, height: 0.05)),
            RecognizedLine(text: "123 Any Street", box: CGRect(x: 0.6, y: 0.4, width: 0.3, height: 0.05)),
        ]
        let result = PostcrossingParser.parse(lines)
        #expect(result.postcrossingID == "FI-1234567")
        #expect(result.countryCode == "FI")
        #expect(result.message == "Hello from the lake! It snowed today.")
    }
}

struct PortraitParsingTests {
    @Test("Portrait backs read the top half as the message")
    func portraitUsesTopHalf() {
        let lines = [
            RecognizedLine(text: "Hello from Kyoto!", box: CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.05)),
            RecognizedLine(text: "JP-1234567", box: CGRect(x: 0.1, y: 0.6, width: 0.4, height: 0.05)),
            RecognizedLine(text: "123 Peachtree St", box: CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.05)),
        ]
        let result = PostcrossingParser.parse(lines, isPortrait: true)
        #expect(result.postcrossingID == "JP-1234567")
        #expect(result.message == "Hello from Kyoto!")
    }
}

struct MessageAreaParsingTests {
    private let lines = [
        RecognizedLine(text: "POST CARD", box: CGRect(x: 0.4, y: 0.94, width: 0.2, height: 0.03)),
        RecognizedLine(text: "Dear Sunira,", box: CGRect(x: 0.08, y: 0.75, width: 0.3, height: 0.06)),
        RecognizedLine(text: "Greetings from Helsinki!", box: CGRect(x: 0.08, y: 0.62, width: 0.35, height: 0.06)),
        RecognizedLine(text: "Printed in Finland · www.cardco.fi", box: CGRect(x: 0.08, y: 0.05, width: 0.3, height: 0.02)),
        RecognizedLine(text: "FI-7654321", box: CGRect(x: 0.6, y: 0.8, width: 0.25, height: 0.06)),
        RecognizedLine(text: "Atlanta, GA", box: CGRect(x: 0.6, y: 0.4, width: 0.3, height: 0.06)),
    ]

    @Test("The automatic guess skips printed headings and credits")
    func skipsPrintedNoise() {
        let result = PostcrossingParser.parse(lines)
        #expect(result.postcrossingID == "FI-7654321")
        #expect(result.message == "Dear Sunira, Greetings from Helsinki!")
    }

    @Test("A chosen area reads exactly the lines inside it")
    func chosenArea() {
        let region = CGRect(x: 0.05, y: 0.6, width: 0.4, height: 0.1)  // just the second line
        let result = PostcrossingParser.parse(lines, messageRegion: region)
        #expect(result.message == "Greetings from Helsinki!")
        #expect(result.postcrossingID == "FI-7654321")  // the ID is still found anywhere on the card
    }

    @Test("Handwriting that mentions postcards is kept")
    func keepsHandwrittenMention() {
        let line = RecognizedLine(text: "Thanks for the lovely postcard", box: CGRect(x: 0.08, y: 0.5, width: 0.35, height: 0.06))
        #expect(!PostcrossingParser.isPrintedNoise(line, medianHeight: 0.06, lineCount: 5))
    }

    @Test("Resizing keeps the opposite corner and a minimum size")
    @MainActor
    func resizing() {
        let start = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let grown = MessageAreaView.resized(start, corner: 2, by: CGSize(width: 0.1, height: 0.1))
        #expect(grown.origin == start.origin)
        #expect(abs(grown.width - 0.5) < 1e-9)
        let squashed = MessageAreaView.resized(start, corner: 0, by: CGSize(width: 0.9, height: 0.9))
        #expect(squashed.width >= 0.08 - 1e-9 && squashed.maxX == start.maxX)
    }
}

struct CardzillaIDTests {
    @Test("Reads Cardzilla IDs", arguments: [
        ("DE-12345-US", "DE-12345-US"),
        ("ID: nl-987-fr", "NL-987-FR"),
        ("ID-1-ID", "ID-1-ID"),
        ("JP – 4O21 – GB", "JP-4021-GB"),   // spaced dashes, O for 0, suffix in capitals
    ])
    func reads(input: String, expected: String) {
        #expect(PostcrossingParser.cardID(in: input) == expected)
    }

    @Test("A Postcrossing ID followed by words isn't mistaken for Cardzilla")
    func notFooledByFollowingWords() {
        #expect(PostcrossingParser.cardID(in: "FI-1234567 - My friend") == "FI-1234567")
        #expect(PostcrossingParser.cardID(in: "FI-1234567-hello") == "FI-1234567")
        #expect(PostcrossingParser.cardID(in: "US-1234567-ZZ") == "US-1234567")  // ZZ isn't a country
    }

    @Test("Tells the services apart")
    func kinds() {
        #expect(CardID.kind(of: "DE-12345-US") == .cardzilla)
        #expect(CardID.kind(of: "DE-1234567") == .postcrossing)
        #expect(CardID.kind(of: "hello") == nil)
        #expect(CardID.fieldLabel(for: "DE-12345-US") == "Cardzilla ID")
        #expect(CardID.fieldLabel(for: "") == "Postcard ID")
    }

    @Test("Each service registers cards on its own page")
    func registerURLs() {
        #expect(CardID.Kind.postcrossing.registerURL.absoluteString == "https://www.postcrossing.com/receive")
        #expect(CardID.Kind.cardzilla.registerURL.absoluteString == "https://cardzilla.eu/postcards/register/")
    }

    @Test("The register page script carries the ID as a safely escaped string")
    func registerScript() {
        #expect(RegisterForm.fillScript(for: "DE-12345-US").hasSuffix("})(\"DE-12345-US\", \"\", \"\");"))
        #expect(RegisterForm.fillScript(for: "DE-1234567").hasSuffix("})(\"DE-1234567\", \"DE\", \"1234567\");"))
        #expect(RegisterForm.jsonString(#"a"b\c"#) == #""a\"b\\c""#)
    }

    @Test("The photo script carries the scan and file name as escaped strings")
    func attachScript() {
        let script = RegisterForm.attachScript(base64JPEG: "/9j/AA==", filename: "DE-12-US.jpg")
        #expect(script.contains("getElementById('id_image')"))
        #expect(script.hasSuffix("})(\"\\/9j\\/AA==\", \"DE-12-US.jpg\");"))
    }

    @Test("The photo script falls back to the page's one image file field")
    func attachScriptFallback() {
        let script = RegisterForm.attachScript(base64JPEG: "/9j/AA==", filename: "US-12999640.jpg")
        #expect(script.contains("getElementById('upload_traveling_postcard_file')"))
        #expect(script.contains("querySelectorAll('input[type=file]')"))
        #expect(script.contains("input[type=password]"))
    }

    @Test("Only Postcrossing IDs get a travelling-card upload page")
    func uploadURLs() {
        #expect(CardID.uploadURL(for: " us-12999640 ")?.absoluteString == "https://www.postcrossing.com/travelingpostcard/US-12999640/upload")
        #expect(CardID.uploadURL(for: "DE-12345-US") == nil)
        #expect(CardID.uploadURL(for: "") == nil)
    }

    @Test("Postcrossing IDs split into country and number for its two-field form")
    func splitsPostcrossingIDs() {
        #expect(RegisterForm.split("de-1234567") == ("DE", "1234567"))
        #expect(RegisterForm.split("DE-12345-US") == ("", ""))
        #expect(RegisterForm.split("") == ("", ""))
    }

    @Test("Sender and recipient countries come from the ID")
    func countries() {
        #expect(CardID.senderCountryCode(in: "DE-12345-US") == "DE")
        #expect(CardID.recipientCountryCode(in: "DE-12345-US") == "US")
        #expect(CardID.recipientCountryCode(in: "DE-1234567") == nil)
        let reading = PostcrossingParser.parse([
            RecognizedLine(text: "DE-12345-US", box: CGRect(x: 0.6, y: 0.8, width: 0.3, height: 0.05)),
        ])
        #expect(reading.countryCode == "DE")
        #expect(reading.countryName(for: .received) == CardID.countryName(for: "DE"))
        #expect(reading.countryName(for: .sent) == CardID.countryName(for: "US"))
    }

    @Test("A sent card's country is read from the end of the address")
    func addressCountry() {
        let line = { (text: String, x: CGFloat, y: CGFloat) in RecognizedLine(text: text, box: CGRect(x: x, y: y, width: 0.35, height: 0.05)) }
        let reading = PostcrossingParser.parse([
            line("US-12999640", 0.05, 0.9),
            line("Hello from Seattle!", 0.05, 0.6),
            line("Anna Schmidt", 0.55, 0.5),
            line("Hauptstr. 12", 0.55, 0.42),
            line("10115 Berlin", 0.55, 0.34),
            line("GERMANY", 0.55, 0.26),
        ])
        #expect(reading.recipientCountryCode == "DE")
        #expect(reading.countryName(for: .sent) == CardID.countryName(for: "DE"))
        #expect(reading.countryName(for: .received) == CardID.countryName(for: "US"))
    }

    @Test("Address country lines in other languages, and states that look like codes")
    func addressCountryLines() {
        #expect(PostcrossingParser.countryCode(inAddressLine: "Deutschland") == "DE")
        #expect(PostcrossingParser.countryCode(inAddressLine: "RUSSIA / РОССИЯ") == "RU")
        #expect(PostcrossingParser.countryCode(inAddressLine: "U.S.A.") == "US")
        #expect(PostcrossingParser.countryCode(inAddressLine: "The Netherlands") == "NL")
        #expect(PostcrossingParser.countryCode(inAddressLine: "CA") == nil)
        #expect(PostcrossingParser.countryCode(inAddressLine: "Springfield, IL 62704") == nil)
    }

    @Test("A sent card with no country in the address stays in the sender's country")
    func sentFallsBackHome() {
        #expect(CardID.countryCode(for: .sent, id: "US-12999640", senderCode: "US", addressCode: nil) == "US")
        #expect(CardID.countryCode(for: .sent, id: "US-12999640", senderCode: "US", addressCode: "JP") == "JP")
        #expect(CardID.countryCode(for: .sent, id: "DE-12345-FR", senderCode: "DE", addressCode: "JP") == "FR")
        #expect(CardID.countryCode(for: .sent, id: nil, senderCode: nil, addressCode: nil, homeRegion: "us") == "US")
        #expect(CardID.countryCode(for: .sent, id: nil, senderCode: nil, addressCode: nil, homeRegion: nil) == nil)
    }

    @Test("The AI's recipient country is tidied")
    func aiRecipient() throws {
        let reading = try AIReading.parse(#"{"postcrossing_id": "US-12999640", "country_code": "US", "recipient_country_code": "jp", "message": ""}"#)
        #expect(reading.recipientCountryCode == "JP")
        #expect(reading.countryName(for: .sent) == CardID.countryName(for: "JP"))
        let unknown = try AIReading.parse(#"{"postcrossing_id": null, "country_code": null, "recipient_country_code": "XX1", "message": ""}"#)
        #expect(unknown.recipientCountryCode == nil)
    }

    @Test("The AI's Cardzilla IDs are tidied the same way")
    func aiCardzilla() throws {
        let reading = try AIReading.parse(#"{"postcrossing_id": "de – 12345 – US", "country_code": null, "message": ""}"#)
        #expect(reading.postcrossingID == "DE-12345-US")
        #expect(reading.countryCode == "DE")
    }
}

@MainActor
struct ReviewDraftCountryTests {
    @Test("Switching to Sent shows the Cardzilla recipient; a typed country is kept")
    func directionSwapsAutoCountry() {
        let draft = ReviewDraft(front: UIImage(), back: nil)
        draft.apply(AIReading(postcrossingID: "DE-12345-US", countryCode: "DE", message: nil))
        #expect(draft.country == CardID.countryName(for: "DE"))
        draft.direction = .sent
        #expect(draft.country == CardID.countryName(for: "US"))
        draft.country = "Canada"
        draft.direction = .received
        #expect(draft.country == "Canada")
    }
}
