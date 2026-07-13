import Foundation
import CryptoKit
import Security

// Passwords are never stored as words — only as scrambled fingerprints (hashes).
// Each item's own id is mixed in as "salt", so two identical passwords
// still produce completely different fingerprints.
nonisolated enum PasswordVault {
    static func hash(_ password: String, salt: UUID) -> String {
        SHA256.hash(data: Data((salt.uuidString + password).utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// The fingerprint recipe from earlier versions (no salt).
    /// Kept so locks made back then still open — they upgrade on first use.
    static func legacyHash(_ password: String) -> String {
        SHA256.hash(data: Data(password.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

// MARK: - Local encryption
// Your files on disk are scrambled with a secret key that lives in the
// Mac's Keychain — the same vault that guards your passwords.

nonisolated enum LocalCrypto {
    private static let keyQueryBase: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.anush.MyNote",
        kSecAttrAccount as String: "MyNoteLocalKey"
    ]

    private static let key: SymmetricKey = loadOrCreateKey()

    private static func loadOrCreateKey() -> SymmetricKey {
        // Already have a key in the Keychain? Use it.
        var query = keyQueryBase
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data {
            return SymmetricKey(data: data)
        }
        // First time: invent a key and tuck it into the Keychain.
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        var add = keyQueryBase
        add[kSecValueData as String] = keyData
        SecItemAdd(add as CFDictionary, nil)
        return newKey
    }

    static func encrypt(_ data: Data) -> Data? {
        try? AES.GCM.seal(data, using: key).combined
    }

    static func decrypt(_ data: Data) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}

// MARK: - Teams & Projects (collaboration)

// What a person is allowed to do.
nonisolated enum MemberRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case admin   // can do everything
    case editor  // can edit notes
    case viewer  // can only read

    var id: String { rawValue }

    var label: String {
        switch self {
        case .admin: "Admin"
        case .editor: "Editor"
        case .viewer: "Viewer"
        }
    }
}

nonisolated struct TeamMember: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var email: String = ""
    var role: MemberRole = .editor   // their role for the whole team
    var nickname: String = ""        // fun name shown inside the team
    var cloudUserID: String?         // ties this member to a REAL iCloud user

    /// What everyone sees in chat: nickname if set, real name otherwise.
    var displayName: String {
        nickname.isEmpty ? name : nickname
    }

    init(id: UUID = UUID(), name: String, email: String = "",
         role: MemberRole = .editor, nickname: String = "",
         cloudUserID: String? = nil) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.nickname = nickname
        self.cloudUserID = cloudUserID
    }

    enum CodingKeys: String, CodingKey { case id, name, email, role, nickname, cloudUserID }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        email = (try? c.decode(String.self, forKey: .email)) ?? ""
        role = (try? c.decode(MemberRole.self, forKey: .role)) ?? .editor
        nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        cloudUserID = try? c.decode(String.self, forKey: .cloudUserID)
    }
}

// One message in the team chat.
nonisolated struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var memberID: UUID
    var text: String
    var date = Date()
}

// Who's allowed to send messages — like WhatsApp group settings.
nonisolated enum ChatPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case everyone
    case editorsAndAdmins
    case adminsOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .everyone: "Everyone can chat"
        case .editorsAndAdmins: "Editors & admins"
        case .adminsOnly: "Admins only"
        }
    }

    func allows(_ role: MemberRole) -> Bool {
        switch self {
        case .everyone: true
        case .editorsAndAdmins: role != .viewer
        case .adminsOnly: role == .admin
        }
    }
}

// A project holds many notes, and can give members different rights.
nonisolated struct Project: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var noteIDs: [UUID] = []
    var memberRoles: [UUID: MemberRole] = [:]  // overrides per project
    var passwordHash: String?                  // scrambled password (nil = unlocked project)
    var accessCodeHash: String?                // admin's secret code — members must know it
}

// Where a shared team lives in iCloud.
nonisolated struct TeamCloudInfo: Codable, Equatable, Sendable {
    var zoneName: String
    var ownerName: String?         // nil = I own this team's iCloud zone
    var shareURL: String?          // the invite link
    var pendingFirstSync: Bool = false
}

nonisolated struct Team: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var members: [TeamMember] = []
    var projects: [Project] = []
    var chat: [ChatMessage] = []
    var chatPolicy: ChatPolicy = .everyone
    var cloud: TeamCloudInfo?      // set when the team is shared via iCloud

    init(id: UUID = UUID(), name: String,
         members: [TeamMember] = [], projects: [Project] = [],
         chat: [ChatMessage] = [], chatPolicy: ChatPolicy = .everyone,
         cloud: TeamCloudInfo? = nil) {
        self.id = id
        self.name = name
        self.members = members
        self.projects = projects
        self.chat = chat
        self.chatPolicy = chatPolicy
        self.cloud = cloud
    }

    enum CodingKeys: String, CodingKey { case id, name, members, projects, chat, chatPolicy, cloud }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        members = (try? c.decode([TeamMember].self, forKey: .members)) ?? []
        projects = (try? c.decode([Project].self, forKey: .projects)) ?? []
        chat = (try? c.decode([ChatMessage].self, forKey: .chat)) ?? []
        chatPolicy = (try? c.decode(ChatPolicy.self, forKey: .chatPolicy)) ?? .everyone
        cloud = try? c.decode(TeamCloudInfo.self, forKey: .cloud)
    }
}

// MARK: - Note Templates (one-click starting points)

enum NoteTemplate: String, CaseIterable, Identifiable {
    case meeting = "Meeting Notes"
    case journal = "Daily Journal"
    case todo = "To-Do List"
    case brainstorm = "Brainstorm"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .meeting: "person.2"
        case .journal: "book"
        case .todo: "checklist"
        case .brainstorm: "lightbulb"
        }
    }

    var body: String {
        switch self {
        case .meeting: """
            Attendees:
            •

            Agenda:
            1.

            Notes:


            Action items:
            ☐
            """
        case .journal: """
            How I'm feeling today:


            Three good things:
            1.
            2.
            3.

            Tomorrow I want to:

            """
        case .todo: """
            Today:
            ☐
            ☐
            ☐

            Later:
            ☐

            Done:
            ☑
            """
        case .brainstorm: """
            The big question:


            Wild ideas (no wrong answers!):
            •
            •
            •

            Favorite so far:

            """
        }
    }
}

// MARK: - Calc Sheet (a mini spreadsheet inside a note)
// Cells live in a dictionary: "A1" -> "5", "B2" -> "=A1*2"

nonisolated struct CalcSheet: Codable, Equatable {
    var rows: Int = 8
    var cells: [String: String] = [:]
}

// MARK: - Note
// A note is: a title, RICH text (colors, fonts, sizes!), and two dates.

struct Note: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var content: AttributedString   // rich text — remembers colors and fonts
    var dateCreated: Date
    var dateModified: Date
    var sheet: CalcSheet?           // optional mini spreadsheet
    var labelIDs: [UUID] = []       // which colored labels this note wears
    var isPinned: Bool = false      // pinned notes stick to the top
    var trashedAt: Date?            // in the recycle bin since… (nil = not in trash)
    var passwordHash: String?       // scrambled password (nil = no lock)

    var isTrashed: Bool { trashedAt != nil }

    init(id: UUID = UUID(),
         title: String,
         content: AttributedString,
         dateCreated: Date = Date(),
         dateModified: Date = Date(),
         sheet: CalcSheet? = nil,
         labelIDs: [UUID] = [],
         isPinned: Bool = false,
         trashedAt: Date? = nil,
         passwordHash: String? = nil) {
        self.id = id
        self.title = title
        self.content = content
        self.dateCreated = dateCreated
        self.dateModified = dateModified
        self.sheet = sheet
        self.labelIDs = labelIDs
        self.isPinned = isPinned
        self.trashedAt = trashedAt
        self.passwordHash = passwordHash
    }

    /// Easy way to make a note from plain text.
    init(title: String, content: String = "") {
        self.init(title: title, content: AttributedString(content))
    }

    // MARK: Loading old notes
    // Notes saved before this upgrade stored plain text.
    // When loading, we try rich text first, then fall back to plain.

    enum CodingKeys: String, CodingKey {
        case id, title, content, dateCreated, dateModified, sheet, labelIDs, isPinned, trashedAt, passwordHash
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        if let rich = try? c.decode(AttributedString.self, forKey: .content) {
            content = rich
        } else {
            let plain = (try? c.decode(String.self, forKey: .content)) ?? ""
            content = AttributedString(plain)
        }
        dateCreated = try c.decode(Date.self, forKey: .dateCreated)
        dateModified = try c.decode(Date.self, forKey: .dateModified)
        sheet = try? c.decode(CalcSheet.self, forKey: .sheet)
        labelIDs = (try? c.decode([UUID].self, forKey: .labelIDs)) ?? []
        isPinned = (try? c.decode(Bool.self, forKey: .isPinned)) ?? false
        trashedAt = try? c.decode(Date.self, forKey: .trashedAt)
        passwordHash = try? c.decode(String.self, forKey: .passwordHash)
    }
}

// MARK: - Task (a card on the kanban board)

// "nonisolated" = this plain data is allowed to travel anywhere (needed for drag & drop)
nonisolated enum TaskStatus: String, Codable, CaseIterable, Identifiable {
    case todo = "To-do"
    case inProgress = "In progress"
    case inReview = "In review"
    case complete = "Complete"

    var id: String { rawValue }
}

// How urgent is it? (like Todoist's P1–P4, but friendlier)
nonisolated enum TaskPriority: Int, Codable, CaseIterable, Identifiable, Sendable, Comparable {
    case none = 0, low, medium, high

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: "No priority"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

nonisolated struct TaskItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var status: TaskStatus = .todo
    var dateCreated = Date()
    var priority: TaskPriority = .none
    var dueDate: Date?
    var details: String = ""        // longer notes on the task
    var linkedNoteID: UUID?         // a task can point at one of your notes

    init(id: UUID = UUID(), title: String, status: TaskStatus = .todo,
         dateCreated: Date = Date(), priority: TaskPriority = .none,
         dueDate: Date? = nil, details: String = "", linkedNoteID: UUID? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.dateCreated = dateCreated
        self.priority = priority
        self.dueDate = dueDate
        self.details = details
        self.linkedNoteID = linkedNoteID
    }

    enum CodingKeys: String, CodingKey {
        case id, title, status, dateCreated, priority, dueDate, details, linkedNoteID
    }

    // Tasks saved by earlier versions load fine (new fields get defaults)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        status = (try? c.decode(TaskStatus.self, forKey: .status)) ?? .todo
        dateCreated = (try? c.decode(Date.self, forKey: .dateCreated)) ?? Date()
        priority = (try? c.decode(TaskPriority.self, forKey: .priority)) ?? .none
        dueDate = try? c.decode(Date.self, forKey: .dueDate)
        details = (try? c.decode(String.self, forKey: .details)) ?? ""
        linkedNoteID = try? c.decode(UUID.self, forKey: .linkedNoteID)
    }
}

// MARK: - Label (a colored tag you can put on notes later)

struct NoteLabel: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var colorHex: String
}

// MARK: - Voice Recording

struct VoiceRecording: Identifiable {
    var id = UUID()
    var date = Date()
    var duration: TimeInterval
    var transcript: String
}

// MARK: - Calendar Event

struct CalendarEvent: Identifiable {
    var id = UUID()
    var title: String
    var startDate: Date
    var endDate: Date
}
