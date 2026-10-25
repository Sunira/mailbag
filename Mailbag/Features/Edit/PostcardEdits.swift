import Foundation

/// A working copy of a postcard's editable details. Edits stay here until the
/// user taps Save, so Cancel leaves the stored card untouched.
struct PostcardEdits: Equatable {
    var postcrossingID: String
    var country: String
    var date: Date
    var message: String
    var direction: PostcardDirection

    init(postcrossingID: String, country: String, date: Date, message: String, direction: PostcardDirection) {
        self.postcrossingID = postcrossingID
        self.country = country
        self.date = date
        self.message = message
        self.direction = direction
    }

    @MainActor
    init(_ postcard: Postcard) {
        self.init(
            postcrossingID: postcard.postcrossingID,
            country: postcard.country,
            date: postcard.date,
            message: postcard.message,
            direction: postcard.direction
        )
    }

    /// Writes the edits back, tidied the same way a new scan is.
    /// Changing direction clears the registered/arrived flag, which means
    /// something different for received and sent cards.
    @MainActor
    func apply(to postcard: Postcard) {
        if direction != postcard.direction { postcard.isRegistered = false }
        postcard.postcrossingID = postcrossingID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        postcard.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        postcard.date = date
        postcard.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        postcard.direction = direction
    }
}
