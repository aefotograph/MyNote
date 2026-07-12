import Foundation
import AppKit
import Observation
import AVFoundation
import Speech
import CloudKit

// MARK: - Voice Service
// REAL voice-to-text using the Mac's built-in Speech engine
// (the same dictation brain Siri uses). Words appear live as you talk!

@Observable
@MainActor
final class VoiceService {
    private(set) var isRecording = false
    private(set) var liveTranscript = ""
    private(set) var statusMessage = ""
    private var startTime: Date?
    private let pipeline = SpeechPipeline()

    var elapsedTime: TimeInterval {
        guard let startTime else { return 0 }
        return Date().timeIntervalSince(startTime)
    }

    func startRecording() {
        liveTranscript = ""
        statusMessage = ""

        // Step 1: may we understand speech?
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.statusMessage = "Speech permission was not given. Fix it in System Settings → Privacy & Security → Speech Recognition."
                    return
                }
                // Step 2: may we use the microphone?
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    Task { @MainActor in
                        guard granted else {
                            self.statusMessage = "Microphone permission was not given. Fix it in System Settings → Privacy & Security → Microphone."
                            return
                        }
                        self.reallyStart()
                    }
                }
            }
        }
    }

    private func reallyStart() {
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            statusMessage = "Speech recognition isn't available on this Mac right now."
            return
        }
        do {
            try pipeline.start(recognizer: recognizer) { text in
                Task { @MainActor in
                    self.handleNewText(text)
                }
            }
        } catch {
            statusMessage = "Could not start the microphone: \(error.localizedDescription)"
            return
        }
        startTime = Date()
        isRecording = true
    }

    /// Called each time the Mac understands more words.
    /// Magic phrase: saying "stop recording" ends dictation by itself.
    private func handleNewText(_ text: String) {
        if let range = text.range(of: "stop recording", options: [.caseInsensitive, .backwards]),
           // only obey if it's at the END of what you said
           text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty {
            // Keep everything BEFORE the magic words
            var kept = String(text[..<range.lowerBound])
            kept = kept.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = kept.last, ",.".contains(last) {
                kept.removeLast()
            }
            liveTranscript = kept
            pipeline.stop()
            startTime = nil
            isRecording = false
        } else {
            liveTranscript = text
        }
    }

    func stopRecording() -> VoiceRecording? {
        guard isRecording else { return nil }
        let duration = elapsedTime
        pipeline.stop()
        startTime = nil
        isRecording = false
        let words = liveTranscript.isEmpty
            ? "(No words heard — try speaking a little louder!)"
            : liveTranscript
        return VoiceRecording(duration: duration, transcript: words)
    }

    func cancelRecording() {
        pipeline.stop()
        startTime = nil
        isRecording = false
        liveTranscript = ""
    }
}

// MARK: - Speech Pipeline
// The raw audio plumbing: microphone → speech engine → words.
// It works off the main room, so it's marked safe to share.

nonisolated final class SpeechPipeline: @unchecked Sendable {
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start(recognizer: SFSpeechRecognizer,
               onText: @escaping @Sendable (String) -> Void) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true // words appear WHILE you talk
        self.request = request

        // Pipe microphone sound into the request
        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
        }
        audioEngine.prepare()
        try audioEngine.start()

        // The speech engine calls us back every time it understands more words
        task = recognizer.recognitionTask(with: request) { result, _ in
            if let result {
                onText(result.bestTranscription.formattedString)
            }
        }
    }

    func stop() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }
}

// MARK: - Calendar Sync Service
// PRETEND version: "signing in" shows sample events.
// Later we will connect real Google Calendar sign-in.

@Observable
final class CalendarSyncService {
    private(set) var isAuthenticated = false
    private(set) var syncedEvents: [CalendarEvent] = []

    func startOAuthFlow(presentationAnchor: NSWindow) {
        let now = Date()
        isAuthenticated = true
        syncedEvents = [
            CalendarEvent(title: "Team stand-up",
                          startDate: now.addingTimeInterval(3_600),
                          endDate: now.addingTimeInterval(5_400)),
            CalendarEvent(title: "Lunch with a friend",
                          startDate: now.addingTimeInterval(86_400),
                          endDate: now.addingTimeInterval(90_000)),
            CalendarEvent(title: "Project review",
                          startDate: now.addingTimeInterval(172_800),
                          endDate: now.addingTimeInterval(176_400)),
        ]
    }
}

// MARK: - CloudKit Sync Manager
// REAL iCloud sync. Notes live in the user's own private iCloud —
// free for them, invisible to everyone else (even to us).

/// The package we keep in iCloud: all notes + a memory of deletions
/// (so a note you deleted here doesn't zombie back from another Mac).
nonisolated struct SyncEnvelope: Codable {
    var notes: [Note] = []
    var tombstones: [UUID: Date] = [:]
}

@Observable
@MainActor
final class CloudKitSyncManager {
    private(set) var lastSyncDate: Date?
    private(set) var isSyncing = false
    var statusMessage = ""

    private let recordID = CKRecord.ID(recordName: "AllNotesEnvelope")
    private let recordType = "NotesEnvelope"

    private var database: CKDatabase {
        CKContainer.default().privateCloudDatabase
    }

    /// Merge this Mac's notes with iCloud, push the result, return the merged set.
    func sync(localNotes: [Note], tombstones: [UUID: Date]) async -> SyncEnvelope? {
        isSyncing = true
        defer { isSyncing = false }
        statusMessage = "Syncing…"

        do {
            // Is the user signed into iCloud on this Mac?
            let status = try await CKContainer.default().accountStatus()
            guard status == .available else {
                statusMessage = "Sign into iCloud on this Mac first (System Settings → Apple Account)."
                return nil
            }

            // 1. Fetch what's already in the cloud (if anything)
            var cloudEnvelope = SyncEnvelope()
            var serverRecord: CKRecord?
            do {
                let record = try await database.record(for: recordID)
                serverRecord = record
                if let data = record["payload"] as? Data,
                   let decoded = try? JSONDecoder().decode(SyncEnvelope.self, from: data) {
                    cloudEnvelope = decoded
                }
            } catch let error as CKError where error.code == .unknownItem {
                // Cloud is empty — this is the very first sync. That's fine!
            }

            // 2. Merge deletions (a deletion anywhere counts everywhere)
            var allTombstones = cloudEnvelope.tombstones
            for (id, date) in tombstones {
                if let existing = allTombstones[id] {
                    allTombstones[id] = max(existing, date)
                } else {
                    allTombstones[id] = date
                }
            }

            // 3. Merge notes: the newest version of each note wins
            var merged: [UUID: Note] = [:]
            for note in cloudEnvelope.notes { merged[note.id] = note }
            for note in localNotes {
                if let cloudNote = merged[note.id] {
                    if note.dateModified >= cloudNote.dateModified {
                        merged[note.id] = note
                    }
                } else {
                    merged[note.id] = note
                }
            }

            // 4. Apply deletions (unless the note was edited AFTER being deleted elsewhere)
            for (id, deletedAt) in allTombstones {
                if let note = merged[id], note.dateModified <= deletedAt {
                    merged.removeValue(forKey: id)
                }
            }

            let result = SyncEnvelope(
                notes: merged.values.sorted { $0.dateModified > $1.dateModified },
                tombstones: allTombstones
            )

            // 5. Push the merged package back up to iCloud
            let record = serverRecord ?? CKRecord(recordType: recordType, recordID: recordID)
            record["payload"] = try JSONEncoder().encode(result)
            try await database.save(record)

            lastSyncDate = Date()
            statusMessage = "Synced \(result.notes.count) note\(result.notes.count == 1 ? "" : "s") with iCloud."
            return result
        } catch {
            statusMessage = "Sync hiccup: \(error.localizedDescription)"
            return nil
        }
    }
}
