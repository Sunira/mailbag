import Foundation
import UIKit

/// Which service, if any, reads the back of a card instead of (well, on top of) on-device OCR.
enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case off, claude, openAI

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Off"
        case .claude: "Claude"
        case .openAI: "OpenAI"
        }
    }

    var defaultModel: String {
        switch self {
        case .off: ""
        case .claude: "claude-sonnet-5"
        case .openAI: "gpt-6-sol"
        }
    }

    /// Suggestions shown in Settings; any model ID the provider accepts can be typed instead.
    var suggestedModels: [(id: String, label: String)] {
        switch self {
        case .off: []
        case .claude: [
            ("claude-sonnet-5", "Claude Sonnet 5 (recommended)"),
            ("claude-haiku-4-5-20251001", "Claude Haiku 4.5 (cheapest)"),
            ("claude-opus-5-5", "Claude Opus 5.5 (most careful)"),
        ]
        case .openAI: [
            ("gpt-6-sol", "GPT-6 Sol (recommended)"),
            ("gpt-6-luna", "GPT-6 Luna (cheapest)"),
            ("gpt-6-astra", "GPT-6 Astra (most capable)"),
        ]
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .off: ""
        case .claude: "sk-ant-…"
        case .openAI: "sk-…"
        }
    }

    var keysURL: URL? {
        switch self {
        case .off: nil
        case .claude: URL(string: "https://platform.claude.com/settings/keys")
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        }
    }

    var keychainAccount: String { "apikey.\(rawValue)" }
    var modelSettingKey: String { "aiModel.\(rawValue)" }
}

/// How an AI read is going, for the note shown under what it fills in.
enum AIStatus: Equatable {
    case off
    case reading(provider: String)
    case done(provider: String)
    case failed(provider: String, message: String)
}

/// What the model read off the card.
struct AIReading: Equatable, Sendable, Decodable {
    var postcrossingID: String?
    var countryCode: String?
    var message: String?
    /// The country at the end of the recipient's address.
    var recipientCountryCode: String? = nil

    enum CodingKeys: String, CodingKey {
        case postcrossingID = "postcrossing_id"
        case countryCode = "country_code"
        case message
        case recipientCountryCode = "recipient_country_code"
    }

    var countryName: String? {
        countryCode.flatMap(CardID.countryName(for:))
    }

    /// Sender for received cards, recipient for sent ones.
    func countryName(for direction: PostcardDirection) -> String? {
        CardID.countryCode(for: direction, id: postcrossingID, senderCode: countryCode, addressCode: recipientCountryCode)
            .flatMap(CardID.countryName(for:))
    }

    /// Pulls the JSON object out of the model's reply (tolerating code fences or a
    /// stray sentence around it) and tidies the fields.
    static func parse(_ text: String) throws -> AIReading {
        guard
            let start = text.firstIndex(of: "{"),
            let end = text.lastIndex(of: "}"),
            start < end
        else { throw AIReaderError.unreadableResponse }

        var reading = try JSONDecoder().decode(AIReading.self, from: Data(text[start...end].utf8))
        // Run the ID through the same normalizer as on-device OCR (fixes case, dashes, O/0 slips).
        reading.postcrossingID = reading.postcrossingID.flatMap(PostcrossingParser.cardID(in:))
        if reading.countryCode == nil, let id = reading.postcrossingID {
            reading.countryCode = String(id.prefix(2))
        }
        reading.countryCode = reading.countryCode?.uppercased()
        reading.recipientCountryCode = reading.recipientCountryCode
            .map { $0.uppercased() }
            .flatMap { CardID.isCountryCode($0) ? $0 : nil }
        reading.message = reading.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        return reading
    }
}

/// A profile detail the AI found in a letter, before the user chooses to keep it.
struct FoundDetail: Equatable, Sendable, Identifiable {
    let id = UUID()
    var kind: PenPalDetail.Kind
    var text: String
    var date: PartialDate

    static func == (a: Self, b: Self) -> Bool { a.kind == b.kind && a.text == b.text && a.date == b.date }

    static func parse(_ reply: String) throws -> [FoundDetail] {
        struct Reply: Decodable {
            struct Item: Decodable { var kind: String?; var text: String?; var date: String? }
            var details: [Item]?
        }
        guard
            let start = reply.firstIndex(of: "{"),
            let end = reply.lastIndex(of: "}"),
            start < end,
            let decoded = try? JSONDecoder().decode(Reply.self, from: Data(reply[start...end].utf8))
        else { throw AIReaderError.unreadableResponse }

        var seen = Set<String>()
        return (decoded.details ?? []).compactMap { item in
            let text = (item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text.lowercased()).inserted else { return nil }
            let kind: PenPalDetail.Kind = switch item.kind?.lowercased() {
            case "life_event", "lifeevent", "event": .lifeEvent
            case "date": .date
            default: .preference
            }
            let date = kind == .preference ? PartialDate() : (item.date.flatMap(PartialDate.init(iso:)) ?? PartialDate())
            return FoundDetail(kind: kind, text: text, date: date)
        }
    }
}

enum AIReaderError: LocalizedError, Equatable {
    case missingKey
    case imageEncoding
    case http(status: Int, detail: String)
    case unreadableResponse
    /// The reply hit the length limit before it was finished.
    case truncated

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add an API key in Settings first."
        case .imageEncoding: "The scan couldn’t be prepared for sending."
        case .http(401, _), .http(403, _): "The API key was rejected. Check it in Settings."
        case .http(429, _): "The service is busy or your account is out of credit. Try again shortly."
        case .http(let status, let detail): "The service returned an error (\(status)). \(detail)"
        case .unreadableResponse: "The reply couldn’t be understood."
        case .truncated: "There was more writing than one reply can hold, so the reply was cut off."
        }
    }
}

/// Sends a scan of the back to Claude or OpenAI and asks for the ID, country and message.
struct AIReader: Sendable {
    let provider: AIProvider
    let model: String
    let apiKey: String

    /// 1280px on the long edge keeps handwriting legible while costing about
    /// 1,400 image tokens with either provider (~⌈w/28⌉·⌈h/28⌉ for Claude, ~⌈w/32⌉·⌈h/32⌉ for OpenAI).
    static let maxLongEdge: CGFloat = 1280
    static let jpegQuality: CGFloat = 0.75

    static let prompt = """
    This is the back of a postcard, often a Postcrossing card. Reply with only a JSON object, no other text:
    {"postcrossing_id": string or null, "country_code": string or null, "recipient_country_code": string or null, "message": string}

    - postcrossing_id: the card's ID if there is one, exactly as written, in one of two formats: a Postcrossing ID is two letters, a hyphen, then digits (e.g. "DE-1234567"); a Cardzilla ID is two letters, a hyphen, digits, a hyphen, then two more letters (e.g. "DE-12345-US"). Otherwise null.
    - country_code: the sender's country as an ISO 3166-1 alpha-2 code. Use the ID's first two letters if there is an ID; otherwise judge from the stamps, postmark or message. Null if unsure.
    - recipient_country_code: the country the card is addressed to, as an ISO 3166-1 alpha-2 code, from the country written at the end of the recipient's address (in any language). Null if the address names no country.
    - message: only the personal message the sender wrote, transcribed exactly as written, in its original language and spelling, with paragraph breaks as \\n. Leave out the recipient's name and address, the ID, stamps, postmarks, and anything printed on the card (publisher, printer, photographer credits, captions, "Post Card" headings, website addresses). Write [?] for a word you can't read. Use "" if there is no message.
    """

    /// Letter pages are larger and denser than a card's back, so they go at the
    /// largest size Claude reads without downscaling (about 1,600 image tokens a page).
    static let letterMaxLongEdge: CGFloat = 1568

    static let letterPrompt = """
    This is one page of a handwritten or typed letter. Reply with only a JSON object, no other text:
    {"text": string}

    - text: everything written on the page, transcribed exactly as written, in its original language and spelling, top to bottom, with line breaks only between paragraphs (as \\n), not at the end of every handwritten line. Include the greeting, date and sign-off if they are on the page. Leave out anything printed on the stationery (letterheads, page numbers, watermarks). Write [?] for a word you can't read. Use "" if the page has no writing.
    """

    /// The configured reader, or nil when AI reading is off or has no key.
    @MainActor
    static func configured(defaults: UserDefaults = .standard) -> AIReader? {
        let provider = AIProvider(rawValue: defaults.string(forKey: AppSettings.aiProvider) ?? "") ?? .off
        guard provider != .off, let key = KeychainStore.string(for: provider.keychainAccount), !key.isEmpty else { return nil }
        let model = defaults.string(forKey: provider.modelSettingKey).flatMap { $0.isEmpty ? nil : $0 } ?? provider.defaultModel
        return AIReader(provider: provider, model: model, apiKey: key)
    }

    /// Downscaled JPEG to send. Runs off the main actor.
    static func preparedJPEG(_ image: UIImage, maxLongEdge: CGFloat = maxLongEdge) -> Data? {
        ImageProcessing.normalized(image, maxDimension: maxLongEdge).jpegData(compressionQuality: jpegQuality)
    }

    func read(_ image: UIImage) async throws -> AIReading {
        guard let jpeg = await Task.detached(priority: .userInitiated, operation: { Self.preparedJPEG(image) }).value else {
            throw AIReaderError.imageEncoding
        }
        let text = try await send(makeRequest(jpeg: jpeg, prompt: Self.prompt, maxTokens: 1024))
        return try AIReading.parse(text)
    }

    /// Transcribes one page of a letter.
    func readLetterPage(_ image: UIImage) async throws -> String {
        let edge = Self.letterMaxLongEdge
        guard let jpeg = await Task.detached(priority: .userInitiated, operation: { Self.preparedJPEG(image, maxLongEdge: edge) }).value else {
            throw AIReaderError.imageEncoding
        }
        let text = try await send(makeRequest(jpeg: jpeg, prompt: Self.letterPrompt, maxTokens: 4096))
        return try Self.parseLetterPage(text)
    }

    /// The page's text from the model's reply (tolerating code fences or a stray sentence around the JSON).
    static func parseLetterPage(_ text: String) throws -> String {
        struct Reply: Decodable { var text: String? }
        guard
            let start = text.firstIndex(of: "{"),
            let end = text.lastIndex(of: "}"),
            start < end,
            let reply = try? JSONDecoder().decode(Reply.self, from: Data(text[start...end].utf8))
        else { throw AIReaderError.unreadableResponse }
        return (reply.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Asks for what's worth remembering about a pen pal in one of their letters.
    /// Text only (the transcript), so it's cheap.
    func findDetails(in transcript: String, from name: String, letterDate: Date, alreadyKnown: [String]) async throws -> [FoundDetail] {
        let prompt = Self.detailsPrompt(transcript: transcript, name: name, letterDate: letterDate, alreadyKnown: alreadyKnown)
        let text = try await send(makeRequest(jpeg: nil, prompt: prompt, maxTokens: 2048))
        return try FoundDetail.parse(text)
    }

    static func detailsPrompt(transcript: String, name: String, letterDate: Date, alreadyKnown: [String]) -> String {
        let day = letterDate.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let known = alreadyKnown.isEmpty ? "nothing yet" : alreadyKnown.map { "- \($0)" }.joined(separator: "\n")
        return """
        Below is a letter my pen pal \(name) wrote to me, dated \(day). List what's worth remembering about \(name) when I write back. Reply with only a JSON object, no other text:
        {"details": [{"kind": "preference" | "life_event" | "date", "text": string, "date": string or null}]}

        - preference: something \(name) likes, dislikes, collects, or is interested in (e.g. "Collects stamps with birds").
        - life_event: something important happening or that happened in \(name)'s life or family: a new job, a move, a wedding, a new pet, an illness, a big trip.
        - date: a date worth remembering, such as a birthday, anniversary, exam or trip. text names the occasion (e.g. "Birthday", "Sister's wedding").
        - date field: for life events and dates, when the letter says when: "YYYY-MM-DD", "YYYY-MM", "YYYY", or "--MM-DD" when the year isn't known. Work out relative dates ("next Friday", "in two weeks") from the letter's date. Otherwise null.
        - text: short (under 12 words), in English, about \(name) in the third person. Only what the letter actually says; don't guess. Leave out small talk, the weather, and anything about me.
        - Leave out what I already know:
        \(known)
        - Use {"details": []} if there's nothing new.

        The letter:
        \(transcript)
        """
    }

    /// One short sentence about a letter, for the timeline. Text only (the transcript).
    func summarizeLetter(_ transcript: String, direction: PostcardDirection, penPalName: String) async throws -> String {
        let prompt = LetterSummary.prompt(transcript: transcript, direction: direction, name: penPalName)
        return LetterSummary.parse(try await send(makeRequest(jpeg: nil, prompt: prompt, maxTokens: 200)))
    }

    /// A tiny text-only request, used by Settings to check the key and model.
    func verify() async throws {
        _ = try await send(makeRequest(jpeg: nil, prompt: "Reply with the single word OK.", maxTokens: 16))
    }

    // MARK: Requests

    func makeRequest(jpeg: Data?, prompt: String, maxTokens: Int) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw AIReaderError.missingKey }
        var request: URLRequest
        let body: [String: Any]

        switch provider {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var content: [[String: Any]] = []
            if let jpeg {
                content.append(["type": "image", "source": [
                    "type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString(),
                ]])
            }
            content.append(["type": "text", "text": prompt])
            body = ["model": model, "max_tokens": maxTokens, "messages": [["role": "user", "content": content]]]

        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            var content: [[String: Any]] = [["type": "input_text", "text": prompt]]
            if let jpeg {
                content.append([
                    "type": "input_image",
                    "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
                    "detail": "high",
                ])
            }
            body = ["model": model, "max_output_tokens": maxTokens, "input": [["role": "user", "content": content]]]

        case .off:
            throw AIReaderError.missingKey
        }

        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Statuses worth another try after a pause: rate limited, overloaded, or a passing server fault.
    static let retryableStatuses: Set<Int> = [429, 500, 502, 503, 504, 529]
    static let maxRetries = 2

    /// Seconds to wait before retry number `attempt` (from 1): the server's Retry-After
    /// when it gives one (capped), otherwise 2, then 6 seconds.
    static func retryDelay(attempt: Int, retryAfter: String?) -> Double {
        if let retryAfter, let seconds = Double(retryAfter.trimmingCharacters(in: .whitespaces)), seconds >= 0 {
            return min(seconds, 20)
        }
        return attempt == 1 ? 2 : 6
    }

    private func send(_ request: URLRequest) async throws -> String {
        var attempt = 0
        while true {
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if (200..<300).contains(status) {
                return try Self.extractText(from: data, provider: provider)
            }
            attempt += 1
            guard Self.retryableStatuses.contains(status), attempt <= Self.maxRetries else {
                throw AIReaderError.http(status: status, detail: Self.errorMessage(in: data))
            }
            // Throws if the read is cancelled meanwhile, which ends it.
            let delay = Self.retryDelay(attempt: attempt, retryAfter: http?.value(forHTTPHeaderField: "retry-after"))
            try await Task.sleep(for: .seconds(delay))
        }
    }

    /// The model's text from a raw response body.
    static func extractText(from data: Data, provider: AIProvider) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIReaderError.unreadableResponse
        }
        let text: String
        switch provider {
        case .claude:
            // {"content": [{"type": "text", "text": "…"}], "stop_reason": "end_turn"}
            if json["stop_reason"] as? String == "max_tokens" { throw AIReaderError.truncated }
            let blocks = json["content"] as? [[String: Any]] ?? []
            text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        case .openAI:
            // {"status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": "…"}]}]}
            if json["status"] as? String == "incomplete",
               (json["incomplete_details"] as? [String: Any])?["reason"] as? String == "max_output_tokens" {
                throw AIReaderError.truncated
            }
            let items = json["output"] as? [[String: Any]] ?? []
            text = items
                .filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [[String: Any]] ?? [] }
                .filter { $0["type"] as? String == "output_text" }
                .compactMap { $0["text"] as? String }
                .joined()
        case .off:
            text = ""
        }
        guard !text.isEmpty else { throw AIReaderError.unreadableResponse }
        return text
    }

    private static func errorMessage(in data: Data) -> String {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let error = json?["error"] as? [String: Any]
        return (error?["message"] as? String) ?? ""
    }
}
