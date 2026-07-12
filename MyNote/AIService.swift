import Foundation
import FoundationModels
import Observation

// MARK: - AI Service
// Uses Apple Intelligence — the small AI brain built INTO your Mac.
// Everything happens on your computer. Nothing is sent anywhere. Ever.

@Observable
@MainActor
final class AIService {
    private(set) var isThinking = false
    private(set) var lastError = ""

    /// Is the Mac's built-in AI ready to help?
    var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability {
            return true
        }
        return false
    }

    /// A friendly explanation when it isn't.
    var availabilityMessage: String {
        switch SystemLanguageModel.default.availability {
        case .available:
            return ""
        case .unavailable(.deviceNotEligible):
            return "This Mac doesn't support Apple Intelligence, so AI features are unavailable."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings → Apple Intelligence & Siri, then try again."
        case .unavailable(.modelNotReady):
            return "Your Mac is still downloading its AI brain — try again in a few minutes."
        case .unavailable:
            return "Apple Intelligence isn't available right now."
        }
    }

    /// Boil a note down to its key points.
    func summarize(_ text: String) async -> String? {
        isThinking = true
        defer { isThinking = false }
        do {
            let session = LanguageModelSession(
                instructions: "You summarize notes clearly and briefly. Reply with only the summary."
            )
            let response = try await session.respond(
                to: "Summarize this note in at most 3 short bullet points:\n\n\(text)"
            )
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Find the to-dos hiding in a note.
    func extractTasks(_ text: String) async -> [String]? {
        isThinking = true
        defer { isThinking = false }
        do {
            let session = LanguageModelSession(
                instructions: "You find action items in notes. Reply with one action item per line, no bullets or numbering. Each item is a short phrase. If there are none, reply with exactly: NONE"
            )
            let response = try await session.respond(
                to: "Find the action items in this note:\n\n\(text)"
            )
            let lines = response.content
                .split(separator: "\n")
                .map { line -> String in
                    var s = line.trimmingCharacters(in: .whitespaces)
                    // strip any stray bullets the model added anyway
                    while let first = s.first, "-•*0123456789. ".contains(first) {
                        s.removeFirst()
                    }
                    return s.trimmingCharacters(in: .whitespaces)
                }
                .filter { !$0.isEmpty && $0.uppercased() != "NONE" }
            return lines
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }
}
