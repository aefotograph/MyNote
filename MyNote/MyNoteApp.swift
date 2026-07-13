//
//  MyNoteApp.swift
//  MyNote
//

import SwiftUI

@main
struct MyNoteApp: App {
    // Make ONE brain for the whole app and share it with every screen.
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
        }
        // Real Mac apps live in the menu bar too
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") {
                    appState.newNote()
                }
                .keyboardShortcut("n", modifiers: .command)

                Menu("New From Template") {
                    ForEach(NoteTemplate.allCases) { template in
                        Button(template.rawValue) {
                            appState.newNote(from: template)
                        }
                    }
                }

                Divider()

                Button("New Task") {
                    appState.addTask(status: .todo)
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("Close Tab") {
                    appState.closeTabRequest += 1
                }
                .keyboardShortcut("w", modifiers: .command)
            }
            CommandGroup(after: .textEditing) {
                Button("Find in Notes") {
                    appState.searchFocusRequest += 1
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .saveItem) {
                Button("Sync Now") {
                    appState.performManualSync()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }

        // A little note icon in the Mac menu bar — catch thoughts from ANY app
        MenuBarExtra("MyNote Quick Capture", systemImage: "note.text") {
            QuickCaptureView()
                .environment(appState)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Quick Capture
// Jot a thought without even opening the app. First line becomes the title.

struct QuickCaptureView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        // The mail slot locks when the front door does
        if appState.appLockEnabled && !appState.appUnlocked {
            VStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                Text("MyNote is locked")
                    .font(.caption.weight(.semibold))
                Text("Open the app and unlock it first.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        } else {
            capturePane
        }
    }

    private var capturePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Quick thought", systemImage: "bolt.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(.body)
                .frame(width: 280, height: 110)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Text("Saved into MyNote")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Save") {
                    appState.addQuickNote(text)
                    text = ""
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
    }
}
