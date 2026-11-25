import Foundation
import Testing
import UIKit
@testable import Mailbag

struct InterestIconTests {
    @Test("Common interests get a fitting symbol")
    func matches() {
        #expect(InterestIcon.symbol(for: "Collects stamps with birds") == "envelope.badge")
        #expect(InterestIcon.symbol(for: "Has two cats") == "cat")
        #expect(InterestIcon.symbol(for: "Loves hiking in Lapland") == "mountain.2")
        #expect(InterestIcon.symbol(for: "Reading Murakami novels") == "book")
        #expect(InterestIcon.symbol(for: "Drinks a lot of tea") == "cup.and.saucer")
        #expect(InterestIcon.symbol(for: "Plays the piano") == "pianokeys")
    }

    @Test("Short keywords don't match inside other words")
    func noFalseMatches() {
        #expect(InterestIcon.symbol(for: "Works in education") == nil)
        #expect(InterestIcon.symbol(for: "Is a teacher") == nil)
        #expect(InterestIcon.symbol(for: "Several brothers") == nil)
        #expect(InterestIcon.symbol(for: "Likes the autumn season") == nil)
    }

    @Test("Symbols are distinct, in order, and capped")
    func distinct() {
        let icons = InterestIcon.symbols(for: ["Cats", "Kittens", "Hiking", "Unknown thing", "Tea"], limit: 2)
        #expect(icons.map(\.symbol) == ["cat", "mountain.2"])
        #expect(icons.first?.interest == "Cats")
    }

    @Test("Every symbol in the table exists")
    func symbolsExist() {
        for row in InterestIcon.table {
            #expect(UIImage(systemName: row.symbol) != nil, "\(row.symbol)")
        }
    }
}

struct AvatarTests {
    @Test("A chosen portrait wins; otherwise the pick is steady per pen pal")
    func choice() {
        let seed = Date(timeIntervalSinceReferenceDate: 812_345_678)
        #expect(Avatar.assetName(gender: .woman, choice: 2, seed: seed) == "Avatars/woman-3")
        let automatic = Avatar.assetName(gender: .man, choice: -1, seed: seed)
        #expect(automatic == Avatar.assetName(gender: .man, choice: -1, seed: seed))
        #expect(automatic == "Avatars/man-4")
        #expect(Avatar.assetName(gender: .notSet, choice: 0, seed: seed) == "Avatars/neutral-1")
        #expect(Avatar.assetName(gender: .nonBinary, choice: 9, seed: seed).hasPrefix("Avatars/neutral-"))
    }

    @Test("Every portrait is in the asset catalog")
    func assetsExist() {
        for gender in PenPalGender.allCases {
            for index in 0..<Avatar.count {
                let name = "Avatars/\(Avatar.group(for: gender))-\(index + 1)"
                #expect(UIImage(named: name, in: Bundle(for: PenPal.self), with: nil) != nil, "\(name)")
            }
        }
    }
}

struct PenPalLocationTests {
    @Test("City from the address's last line, without the postcode")
    func city() {
        #expect(PenPalLocation.text(address: "Aino Virtanen\nHämeenkatu 5\n33100 Tampere", country: "Finland") == "Tampere, Finland")
        #expect(PenPalLocation.text(address: "Rua Augusta 10\n1100-053 Lisboa\nPortugal", country: "Portugal") == "Lisboa, Portugal")
    }

    @Test("Just the country when the address is short or missing")
    func countryOnly() {
        #expect(PenPalLocation.text(address: "", country: "Japan") == "Japan")
        #expect(PenPalLocation.text(address: "PO Box 12", country: "Japan") == "Japan")
    }

    @Test("Days since a letter")
    func ago() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 9))!
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 22))!
        #expect(LastLettersRow.ago(from: date, now: now, calendar: calendar) == "12 days ago")
        #expect(LastLettersRow.ago(from: now, now: now, calendar: calendar) == "Today")
    }
}

struct PenPalAddressTests {
    @Test("Name and country are added around the address when it doesn't have them")
    func addsNameAndCountry() {
        #expect(PenPalAddress.label(name: "Aino Virtanen", address: "Hämeenkatu 5\n33100 Tampere", country: "Finland")
                == "Aino Virtanen\nHämeenkatu 5\n33100 Tampere\nFinland")
    }

    @Test("Nothing is repeated when the address already has the name and country")
    func noRepeats() {
        #expect(PenPalAddress.label(name: "Aino Virtanen", address: "AINO VIRTANEN\nHämeenkatu 5\n33100 Tampere\nfinland ", country: "Finland")
                == "AINO VIRTANEN\nHämeenkatu 5\n33100 Tampere\nfinland")
    }

    @Test("No address gives no label, even with a country")
    func empty() {
        #expect(PenPalAddress.label(name: "Aino", address: " \n ", country: "Finland") == "")
    }
}
