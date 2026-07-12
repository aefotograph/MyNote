import SwiftUI
import LocalAuthentication

// MARK: - System Authentication
// Asks macOS itself: "is this really the Mac's owner?"
// Uses Touch ID if available, otherwise the Mac login password.

nonisolated enum SystemAuth {
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return false
        }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: reason
        )) ?? false
    }
}

// MARK: - App Lock Gate
// The front door of the whole app when App Lock is turned on.

struct AppLockGateView: View {
    @Environment(AppState.self) private var appState
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.laptopcomputer")
                .font(.system(size: 44))
                .foregroundColor(Color.notionSecondaryText)

            Text("MyNote is locked")
                .font(.title2.bold())
                .foregroundStyle(Color.notionText)

            Text("Unlock with Touch ID or your Mac's password.")
                .font(.caption)
                .foregroundColor(Color.notionSecondaryText)

            Button("Unlock", action: attempt)
                .buttonStyle(.borderedProminent)

            if failed {
                Text("Couldn't verify — try again.")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.notionPaper)
        .task { attempt() }  // ask right away when the app opens
    }

    private func attempt() {
        Task {
            let ok = await SystemAuth.authenticate(reason: "unlock MyNote")
            appState.appUnlocked = ok
            failed = !ok
        }
    }
}
