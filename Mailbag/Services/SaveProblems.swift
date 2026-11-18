import SwiftUI
import SwiftData

/// Saves that failed where nothing on screen is waiting for the result (a delete,
/// a stamp, a mark as registered). They're shown once at the top of the app rather
/// than dropped. Screens that save something new (Review, Edit) handle their own
/// failure instead, and stay open so nothing is lost.
@MainActor
@Observable
final class SaveProblems {
    static let shared = SaveProblems()

    private(set) var message: String?

    func report(_ error: any Error) {
        message = SaveFailure.message(for: error)
    }

    func clear() { message = nil }
}

enum SaveFailure {
    /// What to tell the user when a save fails. Pure, so it's tested.
    static func message(for error: any Error) -> String {
        let detail = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = "Mailbag couldn’t save your latest change."
        let tail = "If this keeps happening, check that your iPhone has free space, then restart Mailbag."
        return detail.isEmpty ? "\(lead) \(tail)" : "\(lead) \(detail) \(tail)"
    }
}

extension ModelContext {
    /// Saves, and reports a failure to `SaveProblems` instead of dropping it.
    /// Unsaved changes stay in the context, so the next save tries them again.
    @MainActor
    @discardableResult
    func saveReportingFailure() -> Bool {
        do {
            try save()
            return true
        } catch {
            SaveProblems.shared.report(error)
            return false
        }
    }
}

extension View {
    /// An alert for a save that failed, shown while `message` is set.
    func saveFailureAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Couldn’t save",
            isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
