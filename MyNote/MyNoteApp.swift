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
