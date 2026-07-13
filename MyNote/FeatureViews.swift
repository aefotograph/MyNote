import SwiftUI

// MARK: - Note Editor View

struct NoteEditorView: View {
    @Environment(AppState.self) private var appState
    @State private var editingNote: Note
    @State private var selection = AttributedTextSelection()
    @State private var isDictating = false
    @State private var dictationBase: AttributedString?  // the note text before you started talking
    @State private var autosaveTask: Task<Void, Never>?
    @State private var showLabelPicker = false
    @State private var showCollab = false
    @State private var showLockSettings = false
    @State private var showAIResult = false
    @State private var aiOutput: String?
    @State private var aiWasSummary = false

    // Our 12 easy-pick colors (names help VoiceOver users pick too)
    private static let palette: [(name: String, color: Color)] = [
        ("Red", .red), ("Orange", .orange), ("Yellow", .yellow),
        ("Green", .green), ("Mint", .mint), ("Teal", .teal),
        ("Cyan", .cyan), ("Blue", .blue), ("Indigo", .indigo),
        ("Purple", .purple), ("Pink", .pink), ("Brown", .brown)
    ]

    // All font families installed on your Mac (from Font Book)
    private var fontFamilies: [String] {
        NSFontManager.shared.availableFontFamilies.sorted()
    }

    init(note: Note) {
        _editingNote = State(initialValue: note)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar — Notion style: big bold borderless title
            HStack {
                TextField("Untitled", text: $editingNote.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(Color.notionText)

                Spacer()

                HStack(spacing: 12) {
                    Button(action: {
                        if editingNote.sheet == nil {
                            editingNote.sheet = CalcSheet()
                        } else {
                            editingNote.sheet = nil
                        }
                    }) {
                        Image(systemName: "tablecells")
                    }
                    .help("Add or remove a calc table")
                    .accessibilityLabel("Calc table")

                    Button(action: { showLabelPicker = true }) {
                        Image(systemName: "tag")
                    }
                    .help("Put labels on this note")
                    .accessibilityLabel("Labels")
                    .popover(isPresented: $showLabelPicker) {
                        LabelPickerView(note: $editingNote)
                    }

                    // Lock: protect this note with a password
                    Button(action: { showLockSettings = true }) {
                        Image(systemName: editingNote.passwordHash == nil ? "lock.open" : "lock.fill")
                    }
                    .help("Protect this note with a password")
                    .accessibilityLabel("Note lock")
                    .popover(isPresented: $showLockSettings) {
                        NotePasswordView(note: $editingNote)
                    }

                    // Collaborate: put this note into a team project
                    Button(action: { showCollab = true }) {
                        Image(systemName: "person.badge.plus")
                    }
                    .help("Share this note with a team project")
                    .accessibilityLabel("Add to team project")
                    .popover(isPresented: $showCollab) {
                        NoteCollabView(noteID: editingNote.id)
                    }

                    // On-device AI: summarize or find action items — private, on YOUR Mac
                    Menu {
                        Button {
                            runAI(summary: true)
                        } label: {
                            Label("Summarize Note", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button {
                            runAI(summary: false)
                        } label: {
                            Label("Action Items → Task Board", systemImage: "checklist")
                        }
                    } label: {
                        Image(systemName: "sparkles")
                    }
                    .frame(maxWidth: 60)
                    .help("On-device AI (nothing leaves your Mac)")
                    .accessibilityLabel("AI assistant")
                    .popover(isPresented: $showAIResult) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("On-device AI", systemImage: "sparkles")
                                .font(.headline)

                            if let output = aiOutput {
                                ScrollView {
                                    Text(output)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 220)

                                if aiWasSummary {
                                    Button("Insert at top of note") {
                                        var updated = AttributedString("Summary:\n\(output)\n\n")
                                        updated += editingNote.content
                                        editingNote.content = updated
                                        showAIResult = false
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            } else {
                                ProgressView("Thinking… right here on your Mac")
                                    .padding(.vertical, 8)
                            }
                        }
                        .padding(16)
                        .frame(width: 340)
                    }

                    // Share: AirDrop, Messages, WhatsApp — whatever your Mac has
                    ShareLink(item: String(editingNote.content.characters),
                              subject: Text(editingNote.title)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .help("Share this note")

                    // Export: save the note as a file
                    Menu {
                        ForEach(ExportFormat.allCases) { format in
                            Button("Save as \(format.rawValue)…") {
                                exportNote(as: format)
                            }
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .frame(maxWidth: 60)
                    .help("Save as PDF, PNG, JPEG or Illustrator")
                    .accessibilityLabel("Export note")

                    Button(action: { appState.deleteNote(editingNote) }) {
                        Image(systemName: "trash")
                    }
                    .help("Delete this note")
                    .accessibilityLabel("Move note to trash")
                }
                .foregroundStyle(Color.notionSecondaryText)
            }
            .padding()
            .background(Color.notionPaper)
            .borderBottom()

            // Text editing area (rich text! select words, then use the toolbar below)
            TextEditor(text: $editingNote.content, selection: $selection)
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollContentBackground(.hidden)
                .background {
                    ZStack {
                        appState.theme.paperColor
                        if appState.showWritingRules {
                            RuledLines()
                                .padding(.horizontal, 24)
                                .padding(.vertical, 10)
                        }
                    }
                }
                // Minimal floating mic — click, talk, words appear. Click again to stop.
                .overlay(alignment: .bottomTrailing) {
                    Button(action: toggleDictation) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(isDictating ? .white : .secondary)
                            .frame(width: 34, height: 34)
                            .background {
                                if isDictating {
                                    Circle().fill(Color.red)
                                } else {
                                    Circle().fill(.ultraThinMaterial)
                                }
                            }
                            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                    .help(isDictating ? "Stop dictating" : "Dictate — speak and words appear")
                    .accessibilityLabel(isDictating ? "Stop dictation" : "Start dictation")
                }
                // Tiny red note if a permission is missing
                .overlay(alignment: .bottom) {
                    if !appState.voiceService.statusMessage.isEmpty {
                        Text(appState.voiceService.statusMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(8)
                    }
                }
                // Every time the Mac understands more words, put them in the note
                .onChange(of: appState.voiceService.liveTranscript) { _, newWords in
                    applyTranscript(newWords)
                }
                // If dictation stopped by itself (you said "stop recording"), turn the mic off
                .onChange(of: appState.voiceService.isRecording) { _, stillRecording in
                    guard isDictating, !stillRecording else { return }
                    applyTranscript(appState.voiceService.liveTranscript)
                    isDictating = false
                    dictationBase = nil
                    appState.updateNote(editingNote)
                }

            // The mini spreadsheet (only if this note has one)
            if editingNote.sheet != nil {
                Divider()
                ScrollView([.horizontal, .vertical]) {
                    CalcTableView(sheet: Binding(
                        get: { editingNote.sheet ?? CalcSheet() },
                        set: { editingNote.sheet = $0 }
                    ))
                }
                .frame(maxHeight: 360)
            }

            // Formatting toolbar
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    // One-click text styles
                    Button("Title") { applyStyle(size: 28, weight: .bold) }
                    Button("Heading") { applyStyle(size: 20, weight: .semibold) }
                    Button("Body") { applyStyle(size: 13, weight: .regular) }

                    Divider().frame(height: 16)

                    Button(action: applyBold) {
                        Image(systemName: "bold")
                    }
                    .help("Make selected text bold")

                    Button(action: applyItalic) {
                        Image(systemName: "italic")
                    }
                    .help("Make selected text italic")

                    Divider().frame(height: 16)

                    // Every font installed on your Mac
                    Menu {
                        ForEach(fontFamilies, id: \.self) { family in
                            Button(family) { applyFontFamily(family) }
                        }
                    } label: {
                        Label("Fonts", systemImage: "textformat")
                    }
                    .frame(maxWidth: 130)

                    Spacer()

                    Text(editingNote.dateModified.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                }

                // 12-color palette: select text, click a dot
                HStack(spacing: 8) {
                    ForEach(Self.palette, id: \.name) { entry in
                        Button {
                            applyColor(entry.color)
                        } label: {
                            Circle()
                                .fill(entry.color)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Color selected text \(entry.name.lowercased())")
                        .accessibilityLabel("\(entry.name) text color")
                    }

                    Button {
                        applyColor(.primary)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                    }
                    .buttonStyle(.plain)
                    .help("Back to normal color")
                    .accessibilityLabel("Normal text color")

                    Spacer()
                }
            }
            .padding()
            .background(Color.notionPaper)
            .borderTop()
        }
        .background(Color.notionPaper)
        // Continuous autosave: a second after you stop typing, it's saved.
        // Quit whenever you like — nothing is ever lost.
        .onChange(of: editingNote) { _, changed in
            autosaveTask?.cancel()
            autosaveTask = Task {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled {
                    appState.updateNote(changed)
                }
            }
        }
        .onDisappear {
            if isDictating {
                _ = appState.voiceService.stopRecording()
            }
            autosaveTask?.cancel()
            appState.updateNote(editingNote)
        }
    }

    // Put the spoken words into the note (after the text that was already there).
    private func applyTranscript(_ words: String) {
        guard isDictating, let base = dictationBase else { return }
        var updated = base
        if !words.isEmpty {
            if !updated.characters.isEmpty {
                updated += AttributedString(" ")
            }
            updated += AttributedString(words)
        }
        editingNote.content = updated
    }

    // Ask the Mac's built-in AI for help with this note.
    private func runAI(summary: Bool) {
        aiWasSummary = summary
        aiOutput = nil
        showAIResult = true

        guard appState.ai.isAvailable else {
            aiOutput = appState.ai.availabilityMessage
            aiWasSummary = false
            return
        }

        let text = String(editingNote.content.characters)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            aiOutput = "This note is empty — write or dictate something first!"
            aiWasSummary = false
            return
        }

        Task {
            if summary {
                aiOutput = await appState.ai.summarize(text)
                    ?? "Hmm, that didn't work: \(appState.ai.lastError)"
            } else {
                if let items = await appState.ai.extractTasks(text) {
                    if items.isEmpty {
                        aiOutput = "No action items found in this note."
                    } else {
                        for item in items {
                            appState.addTask(title: item)
                        }
                        aiOutput = "Added \(items.count) task\(items.count == 1 ? "" : "s") to your board:\n\n• "
                            + items.joined(separator: "\n• ")
                    }
                } else {
                    aiOutput = "Hmm, that didn't work: \(appState.ai.lastError)"
                }
            }
        }
    }

    // Save the note as a file (PDF, PNG, JPEG or Illustrator).
    private func exportNote(as format: ExportFormat) {
        guard let data = NoteExporter.data(for: editingNote, format: format) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.utType]
        panel.nameFieldStringValue = editingNote.title.isEmpty ? "My Note" : editingNote.title
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
        }
    }

    // Start or stop turning voice into text.
    private func toggleDictation() {
        if isDictating {
            _ = appState.voiceService.stopRecording()
            isDictating = false
            dictationBase = nil
            appState.updateNote(editingNote)
        } else {
            dictationBase = editingNote.content
            appState.voiceService.startRecording()
            isDictating = true
        }
    }

    // MARK: - Formatting helpers
    // Each one changes ONLY the text you selected.

    private func applyStyle(size: CGFloat, weight: Font.Weight) {
        editingNote.content.transformAttributes(in: &selection) { container in
            container.font = .system(size: size, weight: weight)
        }
    }

    private func applyBold() {
        editingNote.content.transformAttributes(in: &selection) { container in
            container.font = (container.font ?? .body).bold()
        }
    }

    private func applyItalic() {
        editingNote.content.transformAttributes(in: &selection) { container in
            container.font = (container.font ?? .body).italic()
        }
    }

    private func applyFontFamily(_ family: String) {
        editingNote.content.transformAttributes(in: &selection) { container in
            container.font = .custom(family, size: 14)
        }
    }

    private func applyColor(_ color: Color) {
        editingNote.content.transformAttributes(in: &selection) { container in
            container.foregroundColor = color
        }
    }
}

// MARK: - Voice Recorder View

struct VoiceRecorderView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) var dismiss
    @State private var isRecording = false
    @State private var recordingTime = "00:00"
    @State private var transcript = ""
    @State private var showNoteTitle = false
    @State private var noteTitle = ""
    @State private var pendingRecording: VoiceRecording?

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Text("Voice Recorder")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding()

            Spacer()

            // Waveform placeholder
            VStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.gray.opacity(0.2))
                    .frame(height: 100)
                    .overlay {
                        HStack {
                            ForEach(0..<20, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.blue.opacity(0.6))
                                    .frame(height: CGFloat.random(in: 20...80))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
            }
            .padding()

            // Recording time
            Text(recordingTime)
                .font(.system(size: 48, weight: .light, design: .monospaced))
                // A little clock: while recording, update the text twice a second
                .task(id: isRecording) {
                    while isRecording {
                        let seconds = Int(appState.voiceService.elapsedTime)
                        recordingTime = String(format: "%02d:%02d", seconds / 60, seconds % 60)
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }

            // Recording controls
            HStack(spacing: 24) {
                Button(action: {
                    if isRecording {
                        // Stop recording and keep it, so Save can use it
                        if let recording = appState.voiceService.stopRecording() {
                            pendingRecording = recording
                            transcript = recording.transcript
                            showNoteTitle = true
                        }
                        isRecording = false
                    } else {
                        // Start recording
                        appState.voiceService.startRecording()
                        recordingTime = "00:00"
                        isRecording = true
                    }
                }) {
                    Image(systemName: isRecording ? "stop.circle.fill" : "record.circle.fill")
                        .font(.system(size: 64))
                        .foregroundColor(isRecording ? .red : .blue)
                }

                Button(action: {
                    if isRecording {
                        appState.voiceService.cancelRecording()
                        isRecording = false
                        transcript = ""
                        recordingTime = "00:00"
                    }
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundColor(.gray)
                }
            }

            // If a permission is missing, this explains how to fix it
            if !appState.voiceService.statusMessage.isEmpty {
                Text(appState.voiceService.statusMessage)
                    .font(.caption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            // Transcript preview — LIVE while you're talking!
            let shownTranscript = isRecording
                ? appState.voiceService.liveTranscript
                : transcript
            if !shownTranscript.isEmpty {
                VStack(alignment: .leading) {
                    Text("Transcript")
                        .font(.caption)
                        .foregroundColor(.gray)
                    Text(shownTranscript)
                        .font(.body)
                        .lineLimit(3)
                        .padding()
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(8)
                }
                .padding()
            }

            Spacer()
        }
        .frame(minWidth: 400, minHeight: 500)
        .sheet(isPresented: $showNoteTitle) {
            VStack(spacing: 16) {
                Text("Save Voice Note")
                    .font(.headline)

                TextField("Note title", text: $noteTitle)
                    .textFieldStyle(.roundedBorder)

                Text("Transcript:")
                    .font(.caption)
                    .foregroundColor(.gray)

                TextEditor(text: .constant(transcript))
                    .border(Color.gray.opacity(0.3))

                HStack {
                    Button("Cancel") {
                        showNoteTitle = false
                    }
                    Spacer()
                    Button("Save") {
                        // Use the recording we kept when we pressed Stop
                        if let recording = pendingRecording {
                            appState.saveVoiceRecordingAsNote(recording, title: noteTitle)
                        }
                        showNoteTitle = false
                        dismiss()
                    }
                }
                .padding()
            }
            .padding()
            .frame(minWidth: 400, minHeight: 350)
        }
    }
}

// MARK: - Calendar Sync View

struct CalendarSyncView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            if appState.calendarSyncService.isAuthenticated {
                HStack {
                    Label("Google Calendar", systemImage: "calendar")
                        .font(.headline)
                    if appState.calendarSyncService.isBusy {
                        ProgressView().scaleEffect(0.6)
                    }
                    Spacer()
                    Button("Refresh") {
                        Task { await appState.calendarSyncService.refreshEvents() }
                    }
                    Button("Sign Out") {
                        appState.calendarSyncService.signOut()
                    }
                }
                .padding()

                if !appState.calendarSyncService.statusMessage.isEmpty {
                    Text(appState.calendarSyncService.statusMessage)
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                }

                List(appState.calendarSyncService.syncedEvents, id: \.id) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.title)
                            .font(.headline)
                        HStack {
                            Text(event.startDate.formatted(date: .abbreviated, time: .shortened))
                            if event.startDate != event.endDate {
                                Text("→")
                                Text(event.endDate.formatted(date: .abbreviated, time: .shortened))
                            }
                        }
                        .font(.caption)
                        .foregroundColor(.gray)
                    }
                    .contentShape(Rectangle())
                }
            } else {
                VStack(spacing: 24) {
                    Image(systemName: "calendar")
                        .font(.system(size: 60))
                        .foregroundColor(.gray)

                    Text("Connect Google Calendar")
                        .font(.headline)

                    Text("Sync your calendar events with your notes")
                        .font(.body)
                        .foregroundColor(.gray)

                    Button(action: { signInWithGoogle() }) {
                        Label("Sign in with Google", systemImage: "globe")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)

                    // Shown ONLY while the app has no client ID — users never see this.
                    if !appState.calendarSyncService.isConfigured {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("One-time developer setup", systemImage: "wrench.and.screwdriver")
                                    .font(.caption.weight(.semibold))

                                Text("""
                                1. Go to console.cloud.google.com and create a project (any name).
                                2. APIs & Services → Library → search "Google Calendar API" → Enable.
                                3. OAuth consent screen → External → fill the basics, then add your own Gmail under Test users.
                                4. Credentials → Create Credentials → OAuth client ID → type: iOS → bundle ID: com.anush.MyNote → Create.
                                5. Copy the client ID and paste it at the top of GoogleCalendar.swift, then rebuild.

                                After that, this card disappears and everyone simply signs in with Google.
                                """)
                                .font(.caption)
                                .foregroundColor(Color.notionSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)

                                Button("Open Google Cloud Console") {
                                    NSWorkspace.shared.open(URL(string: "https://console.cloud.google.com")!)
                                }
                            }
                            .padding(6)
                        }
                    }

                    if !appState.calendarSyncService.statusMessage.isEmpty {
                        Text(appState.calendarSyncService.statusMessage)
                            .font(.caption)
                            .foregroundColor(Color.notionSecondaryText)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding()
                .frame(maxWidth: 340)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.notionPaper)
        .task {
            if appState.calendarSyncService.isAuthenticated {
                await appState.calendarSyncService.refreshEvents()
            }
        }
    }

    private func signInWithGoogle() {
        guard let window = NSApplication.shared.windows.first else { return }
        appState.calendarSyncService.startOAuthFlow(presentationAnchor: window)
    }
}

// MARK: - Settings Detail View

struct SettingsDetailView: View {
    @Environment(AppState.self) private var appState
    @State private var showEraseConfirm = false

    // Immediately → 5s → 10s → 20s → 30s → 1m → 5m → 10m → 20m → 30m
    static let relockSteps: [TimeInterval] = [0, 5, 10, 20, 30, 60, 300, 600, 1200, 1800]

    static func relockLabel(_ t: TimeInterval) -> String {
        if t <= 0 { return "immediately" }
        if t < 60 { return "\(Int(t)) seconds" }
        let minutes = Int(t / 60)
        return "\(minutes) minute\(minutes == 1 ? "" : "s")"
    }

    var body: some View {
        @Bindable var appState = appState

        ScrollView {
        VStack(alignment: .leading, spacing: 20) {
            Text("Settings")
                .font(.system(size: 26, weight: .bold, design: .serif))
                .foregroundStyle(Color.notionText)

            GroupBox(label: Text("Appearance")) {
                Picker("Theme", selection: $appState.theme) {
                    ForEach(Theme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.vertical, 4)

                Toggle("Writing rules (lined paper)", isOn: $appState.showWritingRules)
                    .padding(.top, 4)
                Text("Gentle notebook lines behind your text — like writing on real paper.")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)
            }

            GroupBox(label: Text("Privacy & Security")) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Lock the whole app (Touch ID / Mac password)", isOn: $appState.appLockEnabled)
                    Text("When on, MyNote asks for your Mac's own password or Touch ID every time it opens. No new password to remember!")
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Your notes are also encrypted on disk with a secret key kept safely in your Mac's Keychain.")
                        .font(.caption2)
                        .foregroundColor(Color.notionSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    // How long an unlocked note stays open after you leave it
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Re-lock notes after leaving: \(Self.relockLabel(appState.relockDelay))")
                            .font(.caption)

                        Slider(
                            value: Binding(
                                get: {
                                    Double(Self.relockSteps.firstIndex(where: { $0 >= appState.relockDelay })
                                           ?? Self.relockSteps.count - 1)
                                },
                                set: { appState.relockDelay = Self.relockSteps[Int($0.rounded())] }
                            ),
                            in: 0...Double(Self.relockSteps.count - 1),
                            step: 1
                        )

                        HStack {
                            Text("Immediately")
                                .font(.caption2)
                                .foregroundColor(Color.notionSecondaryText)
                            Spacer()
                            Text("30 min")
                                .font(.caption2)
                                .foregroundColor(Color.notionSecondaryText)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox(label: Text("Sync — you decide where your notes live")) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Provider", selection: $appState.syncProvider) {
                        ForEach(SyncProvider.allCases) { provider in
                            Text(provider.label).tag(provider)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()

                    Text(appState.syncProvider.explanation)
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }

            GroupBox(label: Text("Sync Status")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("iCloud Sync:")
                        Spacer()
                        if appState.isLoading {
                            ProgressView()
                                .scaleEffect(0.8)
                        } else {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("Synced")
                        }
                    }

                    if let lastSync = appState.cloudKitSyncManager.lastSyncDate {
                        Text("Last sync: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }

                    if !appState.cloudKitSyncManager.statusMessage.isEmpty {
                        Text(appState.cloudKitSyncManager.statusMessage)
                            .font(.caption)
                            .foregroundColor(Color.notionSecondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            GroupBox(label: Text("Statistics")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Total Notes:")
                        Spacer()
                        Text("\(appState.notes.count)")
                            .foregroundColor(.gray)
                    }
                    HStack {
                        Text("Total Labels:")
                        Spacer()
                        Text("\(appState.labels.count)")
                            .foregroundColor(.gray)
                    }
                }
            }

            GroupBox(label: Text("Actions")) {
                VStack(alignment: .leading, spacing: 8) {
                    Button("Sync Now") {
                        appState.performManualSync()
                    }

                    Button("Erase Everything…", role: .destructive) {
                        showEraseConfirm = true
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .alert("Erase everything?", isPresented: $showEraseConfirm) {
                Button("Erase Everything Forever", role: .destructive) {
                    appState.clearAllData()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every note (including the trash), every task, label, and team on this Mac will be deleted — and if iCloud sync is on, erased from your other devices too. There is no undo.")
            }
        }
        .padding(24)
        .frame(maxWidth: 560, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.notionPaper)
    }
}

// MARK: - Trash (recycle bin)
// Deleted notes rest here. Restore them, or let them go forever.

struct TrashView: View {
    @Environment(AppState.self) private var appState
    @State private var showEmptyConfirm = false

    var body: some View {
        let trashed = appState.notes
            .filter(\.isTrashed)
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "trash")
                        .foregroundColor(Color.notionSecondaryText)
                    Text("Trash")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(Color.notionText)
                    Spacer()
                    if !trashed.isEmpty {
                        Button("Empty Trash…", role: .destructive) {
                            showEmptyConfirm = true
                        }
                    }
                }

                if trashed.isEmpty {
                    Text("The trash is empty. Deleted notes rest here, so you can bring them back if you change your mind.")
                        .foregroundColor(Color.notionSecondaryText)
                }

                ForEach(trashed) { note in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title.isEmpty ? "Untitled" : note.title)
                                .foregroundColor(Color.notionText)
                            if let when = note.trashedAt {
                                Text("Deleted \(when.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)
                            }
                        }
                        Spacer()
                        Button("Restore") {
                            appState.restoreNote(id: note.id)
                        }
                        Button("Delete Forever", role: .destructive) {
                            appState.permanentlyDeleteNote(id: note.id)
                        }
                    }
                    .padding(10)
                    .background(Color.notionSidebar, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(24)
            .frame(maxWidth: 620, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.notionPaper)
        .alert("Empty the trash?", isPresented: $showEmptyConfirm) {
            Button("Delete All Forever", role: .destructive) {
                appState.emptyTrash()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every note in the trash will be gone for good, everywhere. This cannot be undone.")
        }
    }
}

// MARK: - Helper Extensions

extension View {
    // Notion-style hairlines: a single 1-pixel whisper of a line.
    func borderTop() -> some View {
        overlay(alignment: .top) {
            Color.notionBorder.frame(height: 1)
        }
    }

    func borderBottom() -> some View {
        overlay(alignment: .bottom) {
            Color.notionBorder.frame(height: 1)
        }
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let scanner = Scanner(string: hex)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)

        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double((rgb) & 0xFF) / 255.0

        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Preview

#Preview {
    NoteEditorView(note: Note(title: "Sample", content: "This is a test note"))
        .environment(AppState())
}
