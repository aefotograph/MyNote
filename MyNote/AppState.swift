import SwiftUI
import CloudKit
import os

private let appLog = Logger(subsystem: "com.anush.MyNote", category: "storage")

// The "brain" of the app. Every screen can look here for notes and helpers.

// The three looks the app can wear.
enum Theme: String, CaseIterable, Identifiable {
    case system    // copy whatever the Mac is doing
    case offWhite  // cozy cream paper look
    case dark      // night mode

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Match my Mac"
        case .offWhite: "Off-white"
        case .dark: "Dark"
        }
    }

    /// The window appearance. (Off-white is light mode + cream paper.)
    var appearance: NSAppearance? {
        switch self {
        case .system: nil  // nil = copy the Mac
        case .offWhite: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// The color behind your note text.
    var paperColor: Color {
        switch self {
        // Parchment: warm ivory, like real writing paper
        case .offWhite: Color(red: 0.966, green: 0.938, blue: 0.822)
        default: .notionPaper
        }
    }
}

// Where should notes live? The user decides in Settings.
enum SyncProvider: String, CaseIterable, Identifiable {
    case none, icloud, google

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "Off — this Mac only"
        case .icloud: "iCloud"
        case .google: "Google"
        }
    }

    var explanation: String {
        switch self {
        case .none:
            "Your notes live only on this Mac. Private and simple."
        case .icloud:
            "Syncs notes across your Macs. Needs an Apple Developer account and a one-time iCloud setup — ask me in chat and I'll guide you through it."
        case .google:
            "Backs up notes to your Google account. Needs a free one-time Google Cloud setup — ask me in chat and I'll walk you through it."
        }
    }
}

@Observable
@MainActor
final class AppState {
    var notes: [Note] = []
    var tasks: [TaskItem] = []
    var labels: [NoteLabel] = []
    var deletedTombstones: [UUID: Date] = [:]  // deletions to tell iCloud about
    var teams: [Team] = []

    // What's been unlocked in THIS session (locks snap shut when the app quits)
    var unlockedNotes: Set<UUID> = []
    var unlockedProjects: Set<UUID> = []

    // How long an unlocked note stays open after you walk away (seconds)
    var relockDelay: TimeInterval = 10 {
        didSet { UserDefaults.standard.set(relockDelay, forKey: "relockDelay") }
    }
    private var relockTasks: [UUID: Task<Void, Never>] = [:]

    /// Called when you leave a note — starts the countdown to re-lock it.
    func noteLeft(id: UUID) {
        guard let note = notes.first(where: { $0.id == id }),
              note.passwordHash != nil,
              unlockedNotes.contains(id) else { return }
        relockTasks[id]?.cancel()
        if relockDelay <= 0 {
            unlockedNotes.remove(id)   // "Immediately"
            return
        }
        let delay = relockDelay
        relockTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.unlockedNotes.remove(id)
            self?.relockTasks[id] = nil
        }
    }

    /// Called when you come back — cancels the countdown.
    func noteOpened(id: UUID) {
        relockTasks[id]?.cancel()
        relockTasks[id] = nil
    }

    // Which team's chat is open in the side panel (nil = panel closed)
    var chatPanelTeamID: UUID?

    // My real iCloud identity — used in shared teams so nobody can impersonate
    var myCloudUserID: String?

    // Little bells rung by menu shortcuts (⌘F, ⌘W) — views listen and react
    var searchFocusRequest = 0
    var closeTabRequest = 0

    /// Every note that lives inside some project (they hide from the main list).
    var projectNoteIDs: Set<UUID> {
        var ids = Set<UUID>()
        for team in teams {
            for project in team.projects {
                ids.formUnion(project.noteIDs)
            }
        }
        return ids
    }
    var isLoading = false
    var selectedNoteID: UUID?

    // The chosen theme — remembered between launches.
    var theme: Theme = .system {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "theme")
            applyTheme()
        }
    }

    // 👑 GOD MODE — completely hidden. Ctrl+Opt+P+K summons the Royal Purple.
    var godMode = false
    private var secretKeyTimes: [String: Date] = [:]

    private func toggleGodMode() {
        godMode.toggle()
        RoyalTheme.isOn = godMode
        if godMode {
            // Royalty arrives at night
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        } else {
            applyTheme()  // back to the commoner's chosen theme
        }
    }

    private func installGodModeListener() {
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags
            guard flags.contains(.control), flags.contains(.option) else { return event }

            // keyCode 35 = P, keyCode 40 = K
            let key: String?
            switch event.keyCode {
            case 35: key = "p"
            case 40: key = "k"
            default: key = nil
            }
            guard let key else { return event }

            secretKeyTimes[key] = Date()
            let other = (key == "p") ? "k" : "p"
            if let otherTime = secretKeyTimes[other],
               Date().timeIntervalSince(otherTime) < 1.0 {
                secretKeyTimes = [:]
                toggleGodMode()
            }
            return nil  // the secret keys leave no trace
        }
    }

    // Whole-app lock: guarded by the Mac's own password / Touch ID.
    var appLockEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(appLockEnabled, forKey: "appLockEnabled")
            if !appLockEnabled { appUnlocked = true }
        }
    }
    var appUnlocked = true  // resets every launch — the door re-locks on quit

    // Notebook-style ruled lines on the writing paper — remembered between launches.
    var showWritingRules: Bool = false {
        didSet { UserDefaults.standard.set(showWritingRules, forKey: "showWritingRules") }
    }

    // The user's sync choice — remembered between launches.
    var syncProvider: SyncProvider = .none {
        didSet { UserDefaults.standard.set(syncProvider.rawValue, forKey: "syncProvider") }
    }

    /// Dress the whole app window in the chosen theme.
    func applyTheme() {
        // NSApplication.shared is always safe, even very early at launch.
        NSApplication.shared.appearance = theme.appearance
    }

    let voiceService = VoiceService()
    let calendarSyncService = CalendarSyncService()
    let cloudKitSyncManager = CloudKitSyncManager()
    let teamCloud = TeamCloudService()
    let ai = AIService()

    init() {
        loadNotes()
        loadTasks()
        loadLabels()
        loadTombstones()
        loadTeams()
        if let saved = UserDefaults.standard.string(forKey: "theme"),
           let savedTheme = Theme(rawValue: saved) {
            theme = savedTheme
        }
        if let saved = UserDefaults.standard.string(forKey: "syncProvider"),
           let savedProvider = SyncProvider(rawValue: saved) {
            syncProvider = savedProvider
        }
        showWritingRules = UserDefaults.standard.bool(forKey: "showWritingRules")
        if UserDefaults.standard.object(forKey: "relockDelay") != nil {
            relockDelay = UserDefaults.standard.double(forKey: "relockDelay")
        }
        appLockEnabled = UserDefaults.standard.bool(forKey: "appLockEnabled")
        appUnlocked = !appLockEnabled  // locked apps start behind the door
        // Forget deletion-memories older than 90 days (they've done their job)
        let cutoff = Date().addingTimeInterval(-90 * 24 * 3600)
        deletedTombstones = deletedTombstones.filter { $0.value > cutoff }

        applyTheme()
        installGodModeListener()

        // Learn who I am in iCloud (for shared-team chat identity)
        Task {
            myCloudUserID = try? await CKContainer.default().userRecordID().recordName
        }
    }

    // MARK: - Notes

    func newNote() {
        let note = Note(title: "New Note", content: "")
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        saveNotes()
    }

    /// Make a note from a one-click template.
    func newNote(from template: NoteTemplate) {
        var title = template.rawValue
        if template == .journal {
            title = Date().formatted(date: .abbreviated, time: .omitted)
        }
        let note = Note(title: title, content: template.body)
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        saveNotes()
    }

    /// A tiny thought caught from the menu bar — first line becomes the title.
    func addQuickNote(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let title = trimmed.split(separator: "\n").first.map(String.init) ?? "Quick Note"
        let note = Note(title: String(title.prefix(60)), content: trimmed)
        notes.insert(note, at: 0)
        saveNotes()
    }

    /// Pin or unpin a note (pinned notes stick to the top of the sidebar).
    func togglePin(id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].isPinned.toggle()
        saveNotes()
    }

    func updateNote(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        // Only a REAL change earns a new "modified" date —
        // merely opening a note must never reshuffle sync or sort order.
        var old = notes[index]
        var new = note
        old.dateModified = .distantPast
        new.dateModified = .distantPast
        guard old != new else { return }

        var updated = note
        updated.dateModified = Date()
        notes[index] = updated
        saveNotes()
    }

    /// "Delete" is gentle now: the note goes to the Trash, where it can be rescued.
    func deleteNote(_ note: Note) {
        guard let i = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[i].trashedAt = Date()
        if selectedNoteID == note.id { selectedNoteID = nil }
        saveNotes()
    }

    func restoreNote(id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].trashedAt = nil
        saveNotes()
    }

    /// Gone for good (and iCloud is told, so it stays gone everywhere).
    func permanentlyDeleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
        deletedTombstones[id] = Date()
        saveNotes()
        saveTombstones()
    }

    func emptyTrash() {
        for note in notes where note.isTrashed {
            deletedTombstones[note.id] = Date()
        }
        notes.removeAll(where: \.isTrashed)
        saveNotes()
        saveTombstones()
    }

    /// Make a twin of a note, right below the original.
    func duplicateNote(id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        // Locked notes keep their secrets — unlock first, then duplicate.
        guard !isNoteLocked(notes[i]) else { return }
        var copy = notes[i]
        copy.id = UUID()
        copy.passwordHash = nil   // the copy starts unlocked (locks belong to one note)
        copy.title += " copy"
        copy.dateCreated = Date()
        copy.dateModified = Date()
        copy.isPinned = false
        notes.insert(copy, at: i + 1)
        saveNotes()
    }

    func saveVoiceRecordingAsNote(_ recording: VoiceRecording, title: String) {
        let note = Note(
            title: title.isEmpty ? "Voice Note" : title,
            content: recording.transcript
        )
        notes.insert(note, at: 0)
        saveNotes()
    }

    // MARK: - Teams & Projects (collaboration)

    func createTeam(named name: String) {
        var team = Team(name: name)
        // The creator is always the admin.
        team.members = [TeamMember(name: "You (owner)", role: .admin)]
        teams.append(team)
        saveTeams()
    }

    func deleteTeam(id: UUID) {
        teams.removeAll { $0.id == id }
        deletedTombstones[id] = Date()
        saveTeams()
        saveTombstones()
    }

    func renameTeam(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let t = teamIndex(id) else { return }
        teams[t].name = trimmed
        saveTeams()
    }

    func renameProject(teamID: UUID, projectID: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        teams[t].projects[p].name = trimmed
        saveTeams()
    }

    /// Make a new note that starts life inside a project.
    func newNote(inProject projectID: UUID, teamID: UUID) {
        let note = Note(title: "New Note", content: "")
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        saveNotes()
        guard let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        teams[t].projects[p].noteIDs.append(note.id)
        saveTeams()
    }

    private func teamIndex(_ id: UUID) -> Int? {
        teams.firstIndex { $0.id == id }
    }

    func addProject(to teamID: UUID, named name: String, password: String? = nil) {
        guard let t = teamIndex(teamID) else { return }
        var project = Project(name: name)
        project.passwordHash = password.map { PasswordVault.hash($0, salt: project.id) }
        if password != nil {
            unlockedProjects.insert(project.id)
        }
        teams[t].projects.append(project)
        saveTeams()
    }

    func deleteProject(teamID: UUID, projectID: UUID) {
        guard let t = teamIndex(teamID) else { return }
        teams[t].projects.removeAll { $0.id == projectID }
        deletedTombstones[projectID] = Date()
        saveTeams()
        saveTombstones()
    }

    func addMember(to teamID: UUID, name: String, email: String) {
        guard let t = teamIndex(teamID) else { return }
        teams[t].members.append(TeamMember(name: name, email: email))
        saveTeams()
    }

    func removeMember(teamID: UUID, memberID: UUID) {
        guard let t = teamIndex(teamID) else { return }
        teams[t].members.removeAll { $0.id == memberID }
        for p in teams[t].projects.indices {
            teams[t].projects[p].memberRoles.removeValue(forKey: memberID)
        }
        saveTeams()
    }

    func setTeamRole(teamID: UUID, memberID: UUID, role: MemberRole) {
        guard let t = teamIndex(teamID),
              let m = teams[t].members.firstIndex(where: { $0.id == memberID }) else { return }
        teams[t].members[m].role = role
        saveTeams()
    }

    func setProjectRole(teamID: UUID, projectID: UUID, memberID: UUID, role: MemberRole) {
        guard let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        teams[t].projects[p].memberRoles[memberID] = role
        saveTeams()
    }

    /// Put a note into a project, or take it out.
    func toggleNote(_ noteID: UUID, inProject projectID: UUID, teamID: UUID) {
        guard let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        if let i = teams[t].projects[p].noteIDs.firstIndex(of: noteID) {
            teams[t].projects[p].noteIDs.remove(at: i)
        } else {
            teams[t].projects[p].noteIDs.append(noteID)
        }
        saveTeams()
    }

    // MARK: Passwords & locks

    func isNoteLocked(_ note: Note) -> Bool {
        note.passwordHash != nil && !unlockedNotes.contains(note.id)
    }

    func unlockNote(id: UUID, password: String) -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return false }
        let stored = notes[i].passwordHash
        if stored == PasswordVault.hash(password, salt: id) {
            unlockedNotes.insert(id)
            return true
        }
        // An older lock? Accept it — then quietly upgrade it to the stronger kind.
        if stored == PasswordVault.legacyHash(password) {
            notes[i].passwordHash = PasswordVault.hash(password, salt: id)
            saveNotes()
            unlockedNotes.insert(id)
            return true
        }
        return false
    }

    func isProjectLocked(_ project: Project) -> Bool {
        project.passwordHash != nil && !unlockedProjects.contains(project.id)
    }

    func unlockProject(id: UUID, password: String) -> Bool {
        for (t, team) in teams.enumerated() {
            if let p = team.projects.firstIndex(where: { $0.id == id }) {
                let stored = team.projects[p].passwordHash
                if stored == PasswordVault.hash(password, salt: id) {
                    unlockedProjects.insert(id)
                    return true
                }
                if stored == PasswordVault.legacyHash(password) {
                    teams[t].projects[p].passwordHash = PasswordVault.hash(password, salt: id)
                    saveTeams()
                    unlockedProjects.insert(id)
                    return true
                }
                return false
            }
        }
        return false
    }

    // Secret project codes (set by the admin, remembered by members)
    var unlockedProjectCodes: Set<UUID> = []

    func isProjectCodeLocked(_ project: Project) -> Bool {
        project.accessCodeHash != nil && !unlockedProjectCodes.contains(project.id)
    }

    func unlockProjectCode(id: UUID, code: String) -> Bool {
        for (t, team) in teams.enumerated() {
            if let p = team.projects.firstIndex(where: { $0.id == id }) {
                let stored = team.projects[p].accessCodeHash
                if stored == PasswordVault.hash(code, salt: id) {
                    unlockedProjectCodes.insert(id)
                    return true
                }
                if stored == PasswordVault.legacyHash(code) {
                    teams[t].projects[p].accessCodeHash = PasswordVault.hash(code, salt: id)
                    saveTeams()
                    unlockedProjectCodes.insert(id)
                    return true
                }
                return false
            }
        }
        return false
    }

    /// Admin sets (or removes, with nil) the project's secret code.
    func setProjectAccessCode(teamID: UUID, projectID: UUID, code: String?) {
        guard let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        teams[t].projects[p].accessCodeHash = code.map { PasswordVault.hash($0, salt: projectID) }
        if code != nil {
            unlockedProjectCodes.insert(projectID)  // the admin who set it stays in
        }
        saveTeams()
    }

    /// Set (or remove, with nil) a project's password.
    func setProjectPassword(teamID: UUID, projectID: UUID, password: String?) {
        guard let t = teamIndex(teamID),
              let p = teams[t].projects.firstIndex(where: { $0.id == projectID }) else { return }
        teams[t].projects[p].passwordHash = password.map { PasswordVault.hash($0, salt: projectID) }
        if password != nil {
            unlockedProjects.insert(projectID)  // you just set it, so it stays open for you
        }
        saveTeams()
    }

    // MARK: Team iCloud sharing

    /// The full notes that live in this team's projects.
    private func notesBelongingTo(_ team: Team) -> [Note] {
        notes.filter { note in
            team.projects.contains { $0.noteIDs.contains(note.id) }
        }
    }

    /// Owner: publish the team to iCloud and copy the invite link.
    func shareTeam(id: UUID) {
        guard let t = teamIndex(id), teams[t].cloud == nil else { return }
        let team = teams[t]
        let teamNotes = notesBelongingTo(team)
        Task {
            if let (info, url) = await teamCloud.share(team: team, teamNotes: teamNotes) {
                if let t2 = teamIndex(id) {
                    teams[t2].cloud = info
                    saveTeams()
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        }
    }

    /// Member: join a shared team with a pasted invite link.
    func joinTeam(inviteLink: String) {
        Task {
            if let info = await teamCloud.acceptShare(urlString: inviteLink) {
                var placeholder = Team(name: "Joining…")
                placeholder.cloud = info
                teams.append(placeholder)
                saveTeams()
                syncTeam(id: placeholder.id)
            }
        }
    }

    /// Pull + merge + push one shared team (and its notes).
    func syncTeam(id: UUID) {
        guard let team = teams.first(where: { $0.id == id }), team.cloud != nil else { return }
        let teamNotes = notesBelongingTo(team)
        Task {
            if let result = await teamCloud.sync(team: team, teamNotes: teamNotes) {
                // The synced team may carry the owner's true team id (after first join)
                if let t = teamIndex(id) {
                    teams[t] = result.team
                }
                for note in result.notes {
                    upsertNote(note)
                }
                ensureSelfMember(teamID: result.team.id)
                saveTeams()
                saveNotes()
            }
        }
    }

    /// In shared teams, make sure *I* exist as a member tied to my iCloud identity —
    /// so chat messages are always signed by the real sender.
    private func ensureSelfMember(teamID: UUID) {
        guard let myID = myCloudUserID,
              let t = teamIndex(teamID),
              teams[t].cloud != nil else { return }
        if teams[t].members.contains(where: { $0.cloudUserID == myID }) { return }
        if teams[t].cloud?.ownerName == nil,
           let m = teams[t].members.firstIndex(where: { $0.role == .admin && $0.cloudUserID == nil }) {
            // I own this team — claim the admin seat
            teams[t].members[m].cloudUserID = myID
            return
        }
        teams[t].members.append(
            TeamMember(name: NSFullUserName(), role: .editor, cloudUserID: myID))
    }

    /// Adopt a note from a teammate: newer version wins, unknown notes are added.
    private func upsertNote(_ note: Note) {
        if let i = notes.firstIndex(where: { $0.id == note.id }) {
            if note.dateModified > notes[i].dateModified {
                notes[i] = note
            }
        } else {
            notes.insert(note, at: 0)
        }
    }

    // MARK: Team chat

    func sendChat(teamID: UUID, from memberID: UUID, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let t = teamIndex(teamID),
              let member = teams[t].members.first(where: { $0.id == memberID }),
              teams[t].chatPolicy.allows(member.role)   // the group rules decide!
        else { return }
        teams[t].chat.append(ChatMessage(memberID: memberID, text: trimmed))
        saveTeams()
        // Shared team? Send the message on its way immediately.
        if teams[t].cloud != nil {
            syncTeam(id: teamID)
        }
    }

    func setChatPolicy(teamID: UUID, policy: ChatPolicy) {
        guard let t = teamIndex(teamID) else { return }
        teams[t].chatPolicy = policy
        saveTeams()
    }

    func setNickname(teamID: UUID, memberID: UUID, nickname: String) {
        guard let t = teamIndex(teamID),
              let m = teams[t].members.firstIndex(where: { $0.id == memberID }) else { return }
        teams[t].members[m].nickname = nickname
        saveTeams()
    }

    private var teamsURL: URL {
        saveURL.deletingLastPathComponent().appendingPathComponent("teams.json")
    }

    private func saveTeams() {
        if let data = try? JSONEncoder().encode(teams) {
            writeEncrypted(data, to: teamsURL)
        }
    }

    private func loadTeams() {
        if let data = readMaybeEncrypted(from: teamsURL),
           let saved = try? JSONDecoder().decode([Team].self, from: data) {
            teams = saved
        }
    }

    // MARK: - Labels (colored tags for notes)

    @discardableResult
    func addLabel(name: String, colorHex: String) -> NoteLabel {
        let label = NoteLabel(name: name, colorHex: colorHex)
        labels.append(label)
        saveLabels()
        return label
    }

    func deleteLabel(id: UUID) {
        labels.removeAll { $0.id == id }
        for i in notes.indices {
            notes[i].labelIDs.removeAll { $0 == id }
        }
        deletedTombstones[id] = Date()
        saveLabels()
        saveNotes()
        saveTombstones()
    }

    // MARK: - Tasks (kanban board cards)

    func addTask(status: TaskStatus) {
        tasks.insert(TaskItem(title: "New Task", status: status), at: 0)
        saveTasks()
    }

    /// Add a task with a ready-made title (used by the AI action-item finder).
    func addTask(title: String, status: TaskStatus = .todo) {
        tasks.insert(TaskItem(title: title, status: status), at: 0)
        saveTasks()
    }

    func renameTask(id: UUID, to title: String) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].title = title
        saveTasks()
    }

    func moveTask(id: UUID, to status: TaskStatus) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].status = status
        saveTasks()
    }

    /// Move a card one column left (forward = false) or right (forward = true).
    func nudgeTask(id: UUID, forward: Bool) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        let all = TaskStatus.allCases
        guard let pos = all.firstIndex(of: tasks[i].status) else { return }
        let newPos = forward ? min(pos + 1, all.count - 1) : max(pos - 1, 0)
        tasks[i].status = all[newPos]
        saveTasks()
    }

    func deleteTask(id: UUID) {
        tasks.removeAll { $0.id == id }
        deletedTombstones[id] = Date()
        saveTasks()
        saveTombstones()
    }

    /// Save any change to a task (title, priority, due date, notes…).
    func updateTask(_ task: TaskItem) {
        guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[i] = task
        saveTasks()
    }

    /// Sweep every card out of the Complete column.
    func clearDoneTasks() {
        for task in tasks where task.status == .complete {
            deletedTombstones[task.id] = Date()
        }
        tasks.removeAll { $0.status == .complete }
        saveTasks()
        saveTombstones()
    }

    /// Bring a deleted task back (⌘Z).
    func restoreTask(_ task: TaskItem) {
        deletedTombstones.removeValue(forKey: task.id)
        tasks.insert(task, at: 0)
        saveTasks()
        saveTombstones()
    }

    // MARK: - Sync & data

    func performManualSync() {
        switch syncProvider {
        case .none:
            cloudKitSyncManager.statusMessage = "Sync is off — pick iCloud or Google in the Sync section first."
        case .google:
            cloudKitSyncManager.statusMessage = "Google sync isn't connected yet — ask me in chat and we'll set it up."
        case .icloud:
            guard !cloudKitSyncManager.isSyncing else { return }  // one sync at a time
            isLoading = true
            let localEnvelope = SyncEnvelope(
                notes: notes,
                tombstones: deletedTombstones,
                tasks: tasks,
                labels: labels,
                teams: teams
            )
            Task {
                if let merged = await cloudKitSyncManager.sync(local: localEnvelope) {
                    // Gentle apply: never clobber anything typed WHILE syncing
                    for note in merged.notes {
                        upsertNote(note)
                    }
                    notes.removeAll { note in
                        if let deletedAt = merged.tombstones[note.id] {
                            return note.dateModified <= deletedAt
                        }
                        return false
                    }
                    tasks = merged.tasks
                    labels = merged.labels
                    teams = merged.teams
                    deletedTombstones = merged.tombstones
                    saveNotes()
                    saveTasks()
                    saveLabels()
                    saveTeams()
                    saveTombstones()
                }
                isLoading = false
            }
        }
    }

    /// The factory reset: erases notes, tasks, labels AND teams —
    /// here, and (via tombstones) on every synced device.
    func clearAllData() {
        for note in notes { deletedTombstones[note.id] = Date() }
        for task in tasks { deletedTombstones[task.id] = Date() }
        for label in labels { deletedTombstones[label.id] = Date() }
        for team in teams { deletedTombstones[team.id] = Date() }
        notes = []
        tasks = []
        labels = []
        teams = []
        selectedNoteID = nil
        saveNotes()
        saveTasks()
        saveLabels()
        saveTeams()
        saveTombstones()
    }

    // MARK: - Saving files (everything is encrypted on disk)

    private func writeEncrypted(_ data: Data, to url: URL) {
        if let sealed = LocalCrypto.encrypt(data) {
            try? sealed.write(to: url)
        } else {
            try? data.write(to: url)  // never lose data, even if sealing fails
        }
    }

    private func readMaybeEncrypted(from url: URL) -> Data? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        // New files are encrypted; files from before this upgrade are plain.
        return LocalCrypto.decrypt(raw) ?? raw
    }

    private var saveURL: URL {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("notes.json")
    }

    private func saveNotes() {
        do {
            let data = try JSONEncoder().encode(notes)
            writeEncrypted(data, to: saveURL)
        } catch {
            appLog.error("Rich-text save failed, falling back to plain: \(error.localizedDescription)")
            // Safety net: if rich text can't be saved for some reason,
            // save a plain-text copy so no words are ever lost.
            var plainNotes = notes
            for i in plainNotes.indices {
                plainNotes[i].content = AttributedString(String(plainNotes[i].content.characters))
            }
            if let data = try? JSONEncoder().encode(plainNotes) {
                writeEncrypted(data, to: saveURL)
            }
        }
    }

    private func loadNotes() {
        if let data = readMaybeEncrypted(from: saveURL),
           let saved = try? JSONDecoder().decode([Note].self, from: data) {
            notes = saved
        }
    }

    private var tasksURL: URL {
        saveURL.deletingLastPathComponent().appendingPathComponent("tasks.json")
    }

    private func saveTasks() {
        if let data = try? JSONEncoder().encode(tasks) {
            writeEncrypted(data, to: tasksURL)
        }
    }

    private func loadTasks() {
        if let data = readMaybeEncrypted(from: tasksURL),
           let saved = try? JSONDecoder().decode([TaskItem].self, from: data) {
            tasks = saved
        }
    }

    private var tombstonesURL: URL {
        saveURL.deletingLastPathComponent().appendingPathComponent("tombstones.json")
    }

    private func saveTombstones() {
        if let data = try? JSONEncoder().encode(deletedTombstones) {
            writeEncrypted(data, to: tombstonesURL)
        }
    }

    private func loadTombstones() {
        if let data = readMaybeEncrypted(from: tombstonesURL),
           let saved = try? JSONDecoder().decode([UUID: Date].self, from: data) {
            deletedTombstones = saved
        }
    }

    private var labelsURL: URL {
        saveURL.deletingLastPathComponent().appendingPathComponent("labels.json")
    }

    private func saveLabels() {
        if let data = try? JSONEncoder().encode(labels) {
            writeEncrypted(data, to: labelsURL)
        }
    }

    private func loadLabels() {
        if let data = readMaybeEncrypted(from: labelsURL),
           let saved = try? JSONDecoder().decode([NoteLabel].self, from: data) {
            labels = saved
        }
    }
}
