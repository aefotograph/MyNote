import SwiftUI

// MARK: - Password Gate
// The closed door: type the right password and it swings open.

struct PasswordGateView: View {
    let title: String
    let onTry: (String) -> Bool
    var onForgot: (() -> Void)? = nil   // rescue: prove you own the Mac

    @State private var password = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundColor(Color.notionSecondaryText)

            Text(title)
                .font(.headline)
                .foregroundStyle(Color.notionText)

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 220)
                .onSubmit(attempt)

            Button("Unlock", action: attempt)
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty)

            if wrong {
                Text("Wrong password — try again.")
                    .font(.caption)
                    .foregroundColor(.red)
            }

            // Forgot it? Your Mac's own password is the master key.
            if let onForgot {
                Button("Forgot? Unlock with your Mac password") {
                    Task {
                        if await SystemAuth.authenticate(reason: "unlock this locked item") {
                            onForgot()
                        }
                    }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.notionPaper)
    }

    private func attempt() {
        if onTry(password) {
            wrong = false
        } else {
            wrong = true
            password = ""
        }
    }
}

// MARK: - Note Password Settings
// Set, change, remove, or snap-shut the lock on one note.

struct NotePasswordView: View {
    @Environment(AppState.self) private var appState
    @Binding var note: Note
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var wrongCurrent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(note.passwordHash == nil ? "Lock this note" : "Note lock",
                  systemImage: note.passwordHash == nil ? "lock.open" : "lock.fill")
                .font(.headline)

            if note.passwordHash == nil {
                // No lock yet — choose one
                SecureField("Choose a password", text: $newPassword)
                    .textFieldStyle(.roundedBorder)

                Button("Set Password") {
                    guard !newPassword.isEmpty else { return }
                    note.passwordHash = PasswordVault.hash(newPassword, salt: note.id)
                    appState.unlockedNotes.insert(note.id)  // stays open while you're here
                    appState.updateNote(note)
                    newPassword = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(newPassword.isEmpty)
            } else {
                Text("This note is password-protected.")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)

                Button("Lock Now") {
                    appState.unlockedNotes.remove(note.id)
                }

                Divider()

                // Proof first: type the CURRENT password to change anything
                Text("To change or remove the lock, first type the current password.")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                SecureField("Current password", text: $currentPassword)
                    .textFieldStyle(.roundedBorder)

                if wrongCurrent {
                    Text("That's not the current password.")
                        .font(.caption)
                        .foregroundColor(.red)
                }

                SecureField("New password", text: $newPassword)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("Change") {
                        guard verifyCurrent(), !newPassword.isEmpty else { return }
                        note.passwordHash = PasswordVault.hash(newPassword, salt: note.id)
                        appState.unlockedNotes.insert(note.id)
                        appState.updateNote(note)
                        currentPassword = ""
                        newPassword = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newPassword.isEmpty || currentPassword.isEmpty)

                    Button("Remove Lock", role: .destructive) {
                        guard verifyCurrent() else { return }
                        note.passwordHash = nil
                        appState.updateNote(note)
                        currentPassword = ""
                    }
                    .disabled(currentPassword.isEmpty)
                }
            }

            Text("Forgot it? The lock screen can rescue you with your Mac's password.")
                .font(.caption2)
                .foregroundColor(Color.notionSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 250)
    }

    private func verifyCurrent() -> Bool {
        if note.passwordHash == PasswordVault.hash(currentPassword, salt: note.id) {
            wrongCurrent = false
            return true
        }
        // Old-style lock? Accept and upgrade it.
        if note.passwordHash == PasswordVault.legacyHash(currentPassword) {
            wrongCurrent = false
            note.passwordHash = PasswordVault.hash(currentPassword, salt: note.id)
            appState.updateNote(note)
            return true
        }
        wrongCurrent = true
        return false
    }
}
