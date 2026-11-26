import Foundation

/// The one-sentence summaries shown for letters on a pen pal's timeline. Pure, so it's tested.
enum LetterSummary {
    /// Letters shorter than this aren't worth summarising; their first line says enough.
    static let minimumLength = 40

    /// A short, stable fingerprint of a transcript (FNV-1a), to notice when it's been edited.
    static func fingerprint(_ transcript: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in transcript.trimmingCharacters(in: .whitespacesAndNewlines).utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    /// Whether a letter needs a (new) summary: it has enough text and the summary,
    /// if any, was written from a different transcript.
    static func needsSummary(transcript: String, fingerprint stored: String) -> Bool {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count >= minimumLength && stored != fingerprint(text)
    }

    static func prompt(transcript: String, direction: PostcardDirection, name: String) -> String {
        let who = direction == .received
            ? "my pen pal \(name) wrote to me. Write about \(name) in the third person (e.g. \"\(name) started a new job and asks about my trip.\")."
            : "I wrote to my pen pal \(name). Write it starting with \"You\" (e.g. \"You told \(name) about the lake and asked about their cat.\")."
        return """
        Below is a letter \(who)
        Summarise it in one short sentence, under 20 words, in English, covering the main things it says. Reply with only the sentence, no quotes or other text.

        The letter:
        \(transcript)
        """
    }

    /// The sentence from the model's reply: first non-empty line, without quotes or a label.
    static func parse(_ reply: String) -> String {
        var line = reply
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        for label in ["Summary:", "summary:"] where line.hasPrefix(label) {
            line = String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
        }
        let quotes = CharacterSet(charactersIn: "\"“”'‘’")
        return line.trimmingCharacters(in: quotes).trimmingCharacters(in: .whitespaces)
    }
}
