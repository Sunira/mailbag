import Testing
@testable import Mailbag

struct LetterSummaryTests {
    private let letter = "Dear Ana, the first snow came early this year and Kuu refuses to go outside."

    @Test("A letter needs a summary until one is written from its current text")
    func needsSummary() {
        #expect(LetterSummary.needsSummary(transcript: letter, fingerprint: ""))
        let stored = LetterSummary.fingerprint(letter)
        #expect(!LetterSummary.needsSummary(transcript: letter + "\n", fingerprint: stored))
        #expect(LetterSummary.needsSummary(transcript: letter + " Love, Aino", fingerprint: stored))
    }

    @Test("Very short letters aren't summarised")
    func short() {
        #expect(!LetterSummary.needsSummary(transcript: "Hi from Tampere!", fingerprint: ""))
    }

    @Test("The fingerprint is stable")
    func stable() {
        #expect(LetterSummary.fingerprint("abc") == LetterSummary.fingerprint("abc"))
        #expect(LetterSummary.fingerprint("abc") != LetterSummary.fingerprint("abd"))
    }

    @Test("The reply is cut down to the sentence")
    func parse() {
        #expect(LetterSummary.parse("“Aino’s cat Kuu won’t go out in the snow.”") == "Aino’s cat Kuu won’t go out in the snow.")
        #expect(LetterSummary.parse("\nSummary: Aino started a pottery class.\n") == "Aino started a pottery class.")
    }

    @Test("Sent letters are summarised as You")
    func prompt() {
        #expect(LetterSummary.prompt(transcript: letter, direction: .sent, name: "Aino").contains("starting with \"You\""))
        #expect(LetterSummary.prompt(transcript: letter, direction: .received, name: "Aino").contains("my pen pal Aino wrote to me"))
    }
}
