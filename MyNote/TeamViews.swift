import SwiftUI

// MARK: - Team page
// Members with roles, invites, and the team's projects.

struct TeamDetailView: View {
    @Environment(AppState.self) private var appState
    let teamID: UUID
    @Binding var selection: SidebarItem?
    @State private var newProjectName = ""
    @State private var newProjectPassword = ""
    @State private var newMemberName = ""
    @State private var newMemberEmail = ""
    @State private var showDeleteTeamConfirm = false

    private var team: Team? {
        appState.teams.first { $0.id == teamID }
    }

    /// Your role in this team (you're the first member — the creator).
    private var myRole: MemberRole {
        team?.members.first?.role ?? .viewer
    }

    private var isAdmin: Bool { myRole == .admin }

    var body: some View {
        if let team {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    HStack(spacing: 10) {
                        Image(systemName: "person.3.fill")
                            .foregroundColor(Color.notionSecondaryText)
                        Text(team.name)
                            .font(.system(size: 26, weight: .bold, design: .serif))
                            .foregroundStyle(Color.notionText)
                        Spacer()
                        if isAdmin {  // only admins can delete the team
                            Button("Delete Team…", role: .destructive) {
                                showDeleteTeamConfirm = true
                            }
                        }
                    }

                    // Chat lives in a drawer on the right side of the window
                    Button {
                        appState.chatPanelTeamID = teamID
                    } label: {
                        Label("Open Team Chat", systemImage: "bubble.left.and.bubble.right")
                    }

                    Group {

                    // iCloud sharing — where the team becomes REAL collaboration
                    GroupBox(label: Text("iCloud Sharing")) {
                        VStack(alignment: .leading, spacing: 8) {
                            if let cloud = team.cloud {
                                Label(cloud.ownerName == nil
                                        ? "Live in iCloud — you own this team"
                                        : "Live in iCloud — joined via invite",
                                      systemImage: "icloud.fill")
                                    .font(.caption)

                                HStack {
                                    if let link = cloud.shareURL {
                                        Button("Copy Invite Link") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(link, forType: .string)
                                        }
                                    }
                                    Button("Sync Now") {
                                        appState.syncTeam(id: teamID)
                                    }
                                }
                            } else {
                                Text("Publish this team to iCloud so real people can join. Notes and chat then sync between everyone's Macs — free, through their own iCloud.")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)
                                    .fixedSize(horizontal: false, vertical: true)

                                Button("Share Team via iCloud…") {
                                    appState.shareTeam(id: teamID)
                                }
                                .buttonStyle(.borderedProminent)
                            }

                            if !appState.teamCloud.statusMessage.isEmpty {
                                Text(appState.teamCloud.statusMessage)
                                    .font(.caption2)
                                    .foregroundColor(Color.notionSecondaryText)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    // Projects
                    GroupBox(label: Text("Projects")) {
                        VStack(alignment: .leading, spacing: 6) {
                            if team.projects.isEmpty {
                                Text("No projects yet — make one below. Each project can hold many notes.")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)
                            }
                            ForEach(team.projects) { project in
                                HStack {
                                    Image(systemName: "folder")
                                        .foregroundColor(Color.notionSecondaryText)
                                    Text(project.name)
                                    Text("\(project.noteIDs.count) notes")
                                        .font(.caption)
                                        .foregroundColor(Color.notionSecondaryText)
                                    Spacer()
                                    Button("Open") {
                                        selection = .project(teamID, project.id)
                                    }
                                    Button(role: .destructive) {
                                        appState.deleteProject(teamID: teamID, projectID: project.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(Color.notionSecondaryText)
                                }
                                .padding(.vertical, 2)
                            }

                            Divider()

                            // Rule: a team with several projects requires passwords on new ones
                            let passwordRequired = team.projects.count >= 2
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    TextField("New project name", text: $newProjectName)
                                        .textFieldStyle(.roundedBorder)
                                    SecureField(passwordRequired ? "Password (required)" : "Password (optional)",
                                                text: $newProjectPassword)
                                        .textFieldStyle(.roundedBorder)
                                    Button("Add Project") {
                                        let name = newProjectName.trimmingCharacters(in: .whitespaces)
                                        guard !name.isEmpty else { return }
                                        appState.addProject(
                                            to: teamID,
                                            named: name,
                                            password: newProjectPassword.isEmpty ? nil : newProjectPassword
                                        )
                                        newProjectName = ""
                                        newProjectPassword = ""
                                    }
                                    .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty
                                              || (passwordRequired && newProjectPassword.isEmpty))
                                }
                                if passwordRequired {
                                    Text("This team has several projects — new projects must have a password.")
                                        .font(.caption2)
                                        .foregroundColor(Color.notionSecondaryText)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    // Members & roles
                    GroupBox(label: Text("Members — you're the admin")) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(team.members) { member in
                                HStack {
                                    Image(systemName: member.role == .admin ? "crown.fill" : "person.fill")
                                        .foregroundColor(member.role == .admin ? .orange : Color.notionSecondaryText)
                                    VStack(alignment: .leading, spacing: 0) {
                                        HStack(spacing: 4) {
                                            Text(member.displayName)
                                            if !member.nickname.isEmpty {
                                                Text("(\(member.name))")
                                                    .font(.caption)
                                                    .foregroundColor(Color.notionSecondaryText)
                                            }
                                        }
                                        if !member.email.isEmpty {
                                            Text(member.email)
                                                .font(.caption)
                                                .foregroundColor(Color.notionSecondaryText)
                                        }
                                    }
                                    Spacer()
                                    Picker("", selection: Binding(
                                        get: { member.role },
                                        set: { appState.setTeamRole(teamID: teamID, memberID: member.id, role: $0) }
                                    )) {
                                        ForEach(MemberRole.allCases) { role in
                                            Text(role.label).tag(role)
                                        }
                                    }
                                    .frame(width: 100)
                                    .disabled(!isAdmin)  // only admins change roles

                                    if isAdmin && member.role != .admin {
                                        Button(role: .destructive) {
                                            appState.removeMember(teamID: teamID, memberID: member.id)
                                        } label: {
                                            Image(systemName: "person.badge.minus")
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(Color.notionSecondaryText)
                                    }
                                }
                                .padding(.vertical, 2)
                            }

                            Divider()

                            HStack {
                                TextField("Name", text: $newMemberName)
                                    .textFieldStyle(.roundedBorder)
                                TextField("Email", text: $newMemberEmail)
                                    .textFieldStyle(.roundedBorder)
                                Button("Add") {
                                    let name = newMemberName.trimmingCharacters(in: .whitespaces)
                                    guard !name.isEmpty else { return }
                                    appState.addMember(to: teamID, name: name, email: newMemberEmail)
                                    newMemberName = ""
                                    newMemberEmail = ""
                                }
                                .disabled(newMemberName.trimmingCharacters(in: .whitespaces).isEmpty)
                            }

                            // Send an invitation via Mail/Messages/etc.
                            ShareLink(
                                item: "Hi! I'd like you to join my team \"\(team.name)\" in MyNote so we can work on notes together."
                            ) {
                                Label("Send Invite…", systemImage: "paperplane")
                            }

                            Text("Live cross-Mac collaboration arrives with iCloud sharing — the team structure you build here is ready for it.")
                                .font(.caption2)
                                .foregroundColor(Color.notionSecondaryText)
                        }
                        .padding(.vertical, 4)
                    }
                    }
                }
                .padding(24)
                .frame(maxWidth: 680, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.notionPaper)
            .alert("Delete \"\(team.name)\"?", isPresented: $showDeleteTeamConfirm) {
                Button("Delete Team Forever", role: .destructive) {
                    appState.deleteTeam(id: teamID)
                    selection = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This erases the whole team: all its projects, the member list, roles, and the entire chat history. Your notes stay safe in your library, but everything team-related is gone for good. This cannot be undone.")
            }
        } else {
            Text("This team no longer exists.")
                .foregroundColor(Color.notionSecondaryText)
        }
    }
}

// MARK: - Project page
// The project's notes, plus per-project member rights.

struct ProjectDetailView: View {
    @Environment(AppState.self) private var appState
    let teamID: UUID
    let projectID: UUID
    @Binding var selection: SidebarItem?
    @State private var newProjectPassword = ""
    @State private var currentProjectPassword = ""
    @State private var wrongProjectPassword = false
    @State private var newAccessCode = ""

    private var team: Team? {
        appState.teams.first { $0.id == teamID }
    }
    private var project: Project? {
        team?.projects.first { $0.id == projectID }
    }

    private func verifyCurrentProjectPassword(_ project: Project) -> Bool {
        if project.passwordHash == PasswordVault.hash(currentProjectPassword, salt: project.id) {
            wrongProjectPassword = false
            return true
        }
        // Old-style lock? Accept and upgrade it.
        if project.passwordHash == PasswordVault.legacyHash(currentProjectPassword) {
            wrongProjectPassword = false
            appState.setProjectPassword(teamID: teamID, projectID: project.id,
                                        password: currentProjectPassword)
            return true
        }
        wrongProjectPassword = true
        return false
    }

    var body: some View {
        if let team, let project {
            if appState.isProjectLocked(project) {
                // Door 1: the project password
                PasswordGateView(
                    title: "\"\(project.name)\" is locked",
                    onTry: { password in
                        appState.unlockProject(id: project.id, password: password)
                    },
                    onForgot: {
                        appState.unlockedProjects.insert(project.id)
                    }
                )
            } else if appState.isProjectCodeLocked(project) {
                // Door 2: the admin's secret code
                PasswordGateView(
                    title: "Enter the secret code for \"\(project.name)\"",
                    onTry: { code in
                        appState.unlockProjectCode(id: project.id, code: code)
                    },
                    onForgot: {
                        appState.unlockedProjectCodes.insert(project.id)
                    }
                )
            } else {
            let projectNotes = appState.notes.filter { project.noteIDs.contains($0.id) && !$0.isTrashed }
            let otherNotes = appState.notes.filter { !project.noteIDs.contains($0.id) && !$0.isTrashed }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill")
                            .foregroundColor(Color.notionSecondaryText)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(project.name)
                                .font(.system(size: 26, weight: .bold, design: .serif))
                                .foregroundStyle(Color.notionText)
                            Text("in \(team.name)")
                                .font(.caption)
                                .foregroundColor(Color.notionSecondaryText)
                        }
                        Spacer()
                    }

                    // Notes inside this project
                    GroupBox(label: Text("Notes in this project")) {
                        VStack(alignment: .leading, spacing: 6) {
                            if projectNotes.isEmpty {
                                Text("No notes yet — add some below!")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)
                            }
                            ForEach(projectNotes) { note in
                                HStack {
                                    Image(systemName: "note.text")
                                        .foregroundColor(Color.notionSecondaryText)
                                    Button(note.title.isEmpty ? "Untitled" : note.title) {
                                        selection = .note(note.id)
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Button {
                                        appState.toggleNote(note.id, inProject: projectID, teamID: teamID)
                                    } label: {
                                        Image(systemName: "minus.circle")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(Color.notionSecondaryText)
                                    .help("Remove from project")
                                }
                                .padding(.vertical, 2)
                            }

                            if !otherNotes.isEmpty {
                                Divider()
                                Menu("Add a note to this project…") {
                                    ForEach(otherNotes) { note in
                                        Button(note.title.isEmpty ? "Untitled" : note.title) {
                                            appState.toggleNote(note.id, inProject: projectID, teamID: teamID)
                                        }
                                    }
                                }
                                .frame(maxWidth: 260)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    // Project password
                    GroupBox(label: Text("Project password")) {
                        VStack(alignment: .leading, spacing: 8) {
                            if project.passwordHash == nil {
                                // No lock yet — choose one
                                HStack {
                                    SecureField("Choose a password", text: $newProjectPassword)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(maxWidth: 200)
                                    Button("Set Password") {
                                        guard !newProjectPassword.isEmpty else { return }
                                        appState.setProjectPassword(teamID: teamID, projectID: projectID,
                                                                    password: newProjectPassword)
                                        newProjectPassword = ""
                                    }
                                    .disabled(newProjectPassword.isEmpty)
                                }
                            } else {
                                Text("This project is password-protected.")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)

                                Button("Lock Now") {
                                    appState.unlockedProjects.remove(project.id)
                                }

                                Divider()

                                // Proof first: current password unlocks the controls
                                Text("To change or remove the lock, first type the current password.")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)

                                HStack {
                                    SecureField("Current password", text: $currentProjectPassword)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(maxWidth: 160)
                                    SecureField("New password", text: $newProjectPassword)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(maxWidth: 160)
                                }

                                if wrongProjectPassword {
                                    Text("That's not the current password.")
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }

                                HStack {
                                    Button("Change") {
                                        guard verifyCurrentProjectPassword(project), !newProjectPassword.isEmpty else { return }
                                        appState.setProjectPassword(teamID: teamID, projectID: projectID,
                                                                    password: newProjectPassword)
                                        currentProjectPassword = ""
                                        newProjectPassword = ""
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(newProjectPassword.isEmpty || currentProjectPassword.isEmpty)

                                    Button("Remove Lock", role: .destructive) {
                                        guard verifyCurrentProjectPassword(project) else { return }
                                        appState.setProjectPassword(teamID: teamID, projectID: projectID, password: nil)
                                        currentProjectPassword = ""
                                    }
                                    .disabled(currentProjectPassword.isEmpty || team.projects.count > 2)
                                }

                                if team.projects.count > 2 {
                                    Text("Teams with many projects require passwords — you can change it, but not remove it.")
                                        .font(.caption2)
                                        .foregroundColor(Color.notionSecondaryText)
                                }
                            }

                            Text("Forgot it? The lock screen can rescue you with your Mac's password.")
                                .font(.caption2)
                                .foregroundColor(Color.notionSecondaryText)
                        }
                        .padding(.vertical, 4)
                    }

                    // Secret code — the admin's private handshake for this project
                    if team.members.first?.role == .admin {
                        GroupBox(label: Text("Secret project code (admin only)")) {
                            VStack(alignment: .leading, spacing: 8) {
                                if project.accessCodeHash == nil {
                                    Text("Set a secret code and share it privately — every member must type it to open this project.")
                                        .font(.caption)
                                        .foregroundColor(Color.notionSecondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text("A secret code guards this project. Members must know it to enter.")
                                        .font(.caption)
                                        .foregroundColor(Color.notionSecondaryText)

                                    HStack {
                                        Button("Lock With Code Now") {
                                            appState.unlockedProjectCodes.remove(project.id)
                                        }
                                        Button("Remove Code", role: .destructive) {
                                            appState.setProjectAccessCode(teamID: teamID, projectID: projectID, code: nil)
                                        }
                                    }
                                }

                                HStack {
                                    SecureField(project.accessCodeHash == nil ? "Choose a code" : "New code",
                                                text: $newAccessCode)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(maxWidth: 200)
                                    Button(project.accessCodeHash == nil ? "Set Code" : "Change Code") {
                                        guard !newAccessCode.isEmpty else { return }
                                        appState.setProjectAccessCode(teamID: teamID, projectID: projectID,
                                                                      code: newAccessCode)
                                        newAccessCode = ""
                                    }
                                    .disabled(newAccessCode.isEmpty)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    // Per-project rights
                    GroupBox(label: Text("Rights in this project")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Members start with their team role. Change it here for this project only.")
                                .font(.caption)
                                .foregroundColor(Color.notionSecondaryText)

                            ForEach(team.members) { member in
                                let effectiveRole = project.memberRoles[member.id] ?? member.role
                                HStack {
                                    Image(systemName: member.role == .admin ? "crown.fill" : "person.fill")
                                        .foregroundColor(member.role == .admin ? .orange : Color.notionSecondaryText)
                                    Text(member.name)
                                    Spacer()
                                    Picker("", selection: Binding(
                                        get: { effectiveRole },
                                        set: { appState.setProjectRole(teamID: teamID, projectID: projectID, memberID: member.id, role: $0) }
                                    )) {
                                        ForEach(MemberRole.allCases) { role in
                                            Text(role.label).tag(role)
                                        }
                                    }
                                    .frame(width: 100)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(24)
                .frame(maxWidth: 620, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.notionPaper)
            } // end of unlocked content
        } else {
            Text("This project no longer exists.")
                .foregroundColor(Color.notionSecondaryText)
        }
    }
}

// MARK: - Chat Side Panel
// A drawer attached to the right side of the window.
// Click a different team in the sidebar and the chat follows you.

struct ChatSidePanel: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            // Panel header: switch team, or close the drawer
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .foregroundColor(Color.notionSecondaryText)

                Picker("", selection: Binding(
                    get: { appState.chatPanelTeamID ?? UUID() },
                    set: { appState.chatPanelTeamID = $0 }
                )) {
                    ForEach(appState.teams) { team in
                        Text(team.name).tag(team.id)
                    }
                }
                .labelsHidden()

                Spacer()

                Button {
                    appState.chatPanelTeamID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundColor(Color.notionSecondaryText)
                .help("Close chat")
            }
            .padding(10)
            .background(Color.notionSidebar)
            .borderBottom()

            if let teamID = appState.chatPanelTeamID,
               appState.teams.contains(where: { $0.id == teamID }) {
                TeamChatView(teamID: teamID)
                    .id(teamID)  // fresh chat state per team
                    .padding(10)
            } else {
                Spacer()
                Text("Pick a team to chat with.")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)
                Spacer()
            }
        }
        .frame(width: 300)
        .background(Color.notionPaper)
        // Heartbeat: while the chat drawer is open, shared teams refresh every 10s
        .task(id: appState.chatPanelTeamID) {
            while !Task.isCancelled {
                if let id = appState.chatPanelTeamID,
                   appState.teams.first(where: { $0.id == id })?.cloud != nil {
                    appState.syncTeam(id: id)
                }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }
}

// MARK: - Team Chat
// A WhatsApp-style room for the team, with admin-controlled send rights.

struct TeamChatView: View {
    @Environment(AppState.self) private var appState
    let teamID: UUID
    @State private var draft = ""
    @State private var speakingAsID: UUID?

    private var team: Team? {
        appState.teams.first { $0.id == teamID }
    }

    /// Who you're chatting as.
    /// In SHARED teams you are always YOU — matched by your real iCloud identity,
    /// so nobody can send messages wearing someone else's name.
    private var speaker: TeamMember? {
        guard let team else { return nil }
        if team.cloud != nil {
            if let me = team.members.first(where: {
                $0.cloudUserID != nil && $0.cloudUserID == appState.myCloudUserID
            }) {
                return me
            }
        }
        if let id = speakingAsID,
           let member = team.members.first(where: { $0.id == id }) {
            return member
        }
        return team.members.first
    }

    private var iAmAdmin: Bool {
        team?.members.first?.role == .admin
    }

    var body: some View {
        if let team {
            VStack(alignment: .leading, spacing: 10) {
                // Group rules — like WhatsApp's "who can send messages"
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundColor(Color.notionSecondaryText)
                    Picker("Who can send:", selection: Binding(
                        get: { team.chatPolicy },
                        set: { appState.setChatPolicy(teamID: teamID, policy: $0) }
                    )) {
                        ForEach(ChatPolicy.allCases) { policy in
                            Text(policy.label).tag(policy)
                        }
                    }
                    .frame(maxWidth: 240)
                    .disabled(!iAmAdmin)  // only admins may change group rules
                    Spacer()
                }

                // Who am I here? Plus my in-team nickname.
                HStack(spacing: 8) {
                    Text("Chatting as")
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                    if team.cloud != nil {
                        // Shared team: your identity is your iCloud identity. No costumes.
                        Text(speaker?.displayName ?? "You")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(Color.notionText)
                    } else {
                        Picker("", selection: Binding(
                            get: { speaker?.id ?? UUID() },
                            set: { speakingAsID = $0 }
                        )) {
                            ForEach(team.members) { member in
                                Text(member.displayName).tag(member.id)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 120)
                    }

                    TextField("Nickname (optional)", text: Binding(
                        get: { speaker?.nickname ?? "" },
                        set: { newValue in
                            if let id = speaker?.id {
                                appState.setNickname(teamID: teamID, memberID: id, nickname: newValue)
                            }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 130)
                }

                // The messages
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if team.chat.isEmpty {
                                Text("No messages yet — say hi!")
                                    .font(.caption)
                                    .foregroundColor(Color.notionSecondaryText)
                                    .padding(.top, 12)
                            }
                            ForEach(team.chat) { message in
                                chatBubble(message, in: team, myID: speaker?.id)
                                    .id(message.id)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 200, maxHeight: .infinity)
                    .background(Color.notionSidebar, in: RoundedRectangle(cornerRadius: 10))
                    .onChange(of: team.chat.count) {
                        if let last = team.chat.last {
                            withAnimation {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }

                // Input bar — locked when your role isn't allowed to send
                if let speaker, team.chatPolicy.allows(speaker.role) {
                    HStack(spacing: 8) {
                        TextField("Message \(team.name)…", text: $draft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(send)
                        Button(action: send) {
                            Image(systemName: "paperplane.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    Label("\(speaker?.displayName ?? "This member") can't send messages — the group is set to \"\(team.chatPolicy.label)\".",
                          systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                }
            }
        }
    }

    private func send() {
        guard let speaker else { return }
        appState.sendChat(teamID: teamID, from: speaker.id, text: draft)
        draft = ""
    }

    private func chatBubble(_ message: ChatMessage, in team: Team, myID: UUID?) -> some View {
        let member = team.members.first { $0.id == message.memberID }
        let isMe = message.memberID == myID
        return HStack {
            if isMe { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 2) {
                Text(member?.displayName ?? "Former member")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Color.notionSecondaryText)
                Text(message.text)
                    .foregroundColor(Color.notionText)
                Text(message.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 9))
                    .foregroundColor(Color.notionSecondaryText)
            }
            .padding(10)
            .background(
                isMe ? Color.accentColor.opacity(0.15) : Color.notionHover,
                in: RoundedRectangle(cornerRadius: 10)
            )
            if !isMe { Spacer(minLength: 60) }
        }
    }
}

// MARK: - "Collaborate" popover for a single note
// Put THIS note into any team project with one click.

struct NoteCollabView: View {
    @Environment(AppState.self) private var appState
    let noteID: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Collaborate", systemImage: "person.badge.plus")
                .font(.headline)

            if appState.teams.isEmpty {
                Text("No teams yet. Make one in the sidebar under TEAMS, then share this note into a project.")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(appState.teams) { team in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(team.name.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color.notionSecondaryText)

                        if team.projects.isEmpty {
                            Text("No projects in this team yet.")
                                .font(.caption)
                                .foregroundColor(Color.notionSecondaryText)
                        }

                        ForEach(team.projects) { project in
                            let isIn = project.noteIDs.contains(noteID)
                            Button {
                                appState.toggleNote(noteID, inProject: project.id, teamID: team.id)
                            } label: {
                                HStack {
                                    Image(systemName: "folder")
                                        .foregroundColor(Color.notionSecondaryText)
                                    Text(project.name)
                                    Spacer()
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                        .foregroundColor(.secondary)
                                        .opacity(isIn ? 1 : 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    isIn ? Color.primary.opacity(0.06) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 260)
    }
}
