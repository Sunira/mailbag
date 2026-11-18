import Foundation
import Testing
import UIKit
@testable import Mailbag

struct AIReadingParseTests {
    @Test("Parses a clean JSON reply")
    func clean() throws {
        let reading = try AIReading.parse(#"{"postcrossing_id": "DE-1234567", "country_code": "de", "message": "Hallo aus Berlin!"}"#)
        #expect(reading.postcrossingID == "DE-1234567")
        #expect(reading.countryCode == "DE")
        #expect(reading.message == "Hallo aus Berlin!")
    }

    @Test("Tolerates code fences and chatter around the JSON")
    func fenced() throws {
        let reply = """
        Here you go:
        ```json
        {"postcrossing_id": "fi – 7654321", "country_code": null, "message": "  Moi!\\nSee you  "}
        ```
        """
        let reading = try AIReading.parse(reply)
        #expect(reading.postcrossingID == "FI-7654321")  // normalized like on-device OCR
        #expect(reading.countryCode == "FI")             // filled from the ID's prefix
        #expect(reading.message == "Moi!\nSee you")
    }

    @Test("Handles a card with no ID")
    func noID() throws {
        let reading = try AIReading.parse(#"{"postcrossing_id": null, "country_code": "JP", "message": ""}"#)
        #expect(reading.postcrossingID == nil)
        #expect(reading.countryCode == "JP")
    }

    @Test("Rejects a reply without JSON")
    func noJSON() {
        #expect(throws: AIReaderError.unreadableResponse) { try AIReading.parse("Sorry, I can't read that.") }
    }
}

struct LetterPageParseTests {
    @Test("Reads the page text, trimmed, from a fenced reply")
    func fenced() throws {
        let reply = "Here you go:\n```json\n{\"text\": \"  Dear Ana,\\n\\nThank you for your letter!\\nLove, Mia \"}\n```"
        #expect(try AIReader.parseLetterPage(reply) == "Dear Ana,\n\nThank you for your letter!\nLove, Mia")
    }

    @Test("A blank page or a null text is an empty string")
    func blank() throws {
        #expect(try AIReader.parseLetterPage(#"{"text": ""}"#) == "")
        #expect(try AIReader.parseLetterPage(#"{"text": null}"#) == "")
    }

    @Test("Rejects a reply without JSON")
    func noJSON() {
        #expect(throws: AIReaderError.unreadableResponse) { try AIReader.parseLetterPage("I can't read this page.") }
    }
}

struct AIReaderRequestTests {
    private let jpeg = Data([0xFF, 0xD8, 0xFF])

    @Test("Claude request shape")
    func claude() throws {
        let request = try AIReader(provider: .claude, model: "claude-sonnet-5", apiKey: "k").makeRequest(jpeg: jpeg, prompt: "p", maxTokens: 10)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let httpBody = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: httpBody) as? [String: Any])
        #expect(body["model"] as? String == "claude-sonnet-5")
        let content = try #require(((body["messages"] as? [[String: Any]])?.first?["content"]) as? [[String: Any]])
        #expect(content.first?["type"] as? String == "image")
        #expect(content.last?["type"] as? String == "text")
    }

    @Test("OpenAI request shape")
    func openAI() throws {
        let request = try AIReader(provider: .openAI, model: "gpt-6-sol", apiKey: "k").makeRequest(jpeg: jpeg, prompt: "p", maxTokens: 10)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let httpBody = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: httpBody) as? [String: Any])
        let content = try #require(((body["input"] as? [[String: Any]])?.first?["content"]) as? [[String: Any]])
        let image = try #require(content.first { $0["type"] as? String == "input_image" })
        #expect((image["image_url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
    }

    @Test("A missing key is caught before sending")
    func missingKey() {
        #expect(throws: AIReaderError.missingKey) {
            try AIReader(provider: .claude, model: "m", apiKey: "").makeRequest(jpeg: nil, prompt: "p", maxTokens: 1)
        }
    }

    @Test("Reads the text out of each provider's reply")
    func extractText() throws {
        let claude = Data(#"{"content":[{"type":"text","text":"{\"message\":\"hi\"}"}]}"#.utf8)
        #expect(try AIReader.extractText(from: claude, provider: .claude) == #"{"message":"hi"}"#)
        let openAI = Data(#"{"output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"OK"}]}]}"#.utf8)
        #expect(try AIReader.extractText(from: openAI, provider: .openAI) == "OK")
    }

    @Test("Images are shrunk to 1280px before sending")
    func shrinks() throws {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 2600), format: format).image { _ in }
        let data = try #require(AIReader.preparedJPEG(big))
        let sent = try #require(UIImage(data: data))
        #expect(max(sent.size.width, sent.size.height) * sent.scale <= 1280)
    }
}
