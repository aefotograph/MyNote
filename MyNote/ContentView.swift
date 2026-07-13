//
//  ContentView.swift
//  MyNote
//

import SwiftUI

// What can be picked in the sidebar: a note, the calendar, or settings.
enum SidebarItem: Hashable {
    case note(UUID)
    case label(UUID)
    case team(UUID)
    case project(UUID, UUID)  // team id, project id
    case board
    case calendar
    case trash
    case settings
}

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var selection: SidebarItem?
    @State private var searchText = ""
    @State private var openTabs: [UUID] = []   // notes currently open as tabs
    @State private var showNewTeam = false
    @State private var newTeamName = ""
    @State private var teamPendingDelete: Team?
    @State private var renameTeamTarget: Team?
    @State private var renameText = ""
    @State private var newProjectTeam: Team?
    @State private var newProjectName = ""
    @State private var newProjectPassword = ""
    @State private var addMemberTeam: Team?
    @State private var newMemberName = ""
    @State private var newMemberEmail = ""
    @State private var renameProjectInfo: (teamID: UUID, projectID: UUID)?
    @State private var deleteProjectInfo: (teamID: UUID, projectID: UUID, name: String)?
    @State private var showJoinTeam = false
    @State private var joinLink = ""
    @FocusState private var searchFocused: Bool
    @State private var selectionHistory: [SidebarItem] = []   // breadcrumbs for Back
    @State private var navigatingBack = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    // Which notes to show in the main list:
    // - notes inside projects hide (they live on their project page)
    // - unless you're SEARCHING — search finds everything
    private var filteredNotes: [Note] {
        let living = appState.notes.filter { !$0.isTrashed }
        if searchText.isEmpty {
            let hidden = appState.projectNoteIDs
            return living.filter { !hidden.contains($0.id) }
        }
        let q = searchText.lowercased()
        return living.filter { note in
            let inTitle = note.title.lowercased().contains(q)
            // Locked notes keep their contents secret — search titles only
            if note.passwordHash != nil {
                return inTitle
            }
            return inTitle || String(note.content.characters).lowercased().contains(q)
        }
    }

    var body: some View {
        if appState.appLockEnabled && !appState.appUnlocked {
            AppLockGateView()
                .frame(minWidth: 700, minHeight: 450)
        } else {
            mainBody
        }
    }

    private var mainBody: some View {
        HStack(spacing: 0) {
            navigationBody
            // The chat drawer, attached to the window's right side
            if appState.chatPanelTeamID != nil {
                Divider()
                ChatSidePanel()
            }
        }
        // 👑 When royalty arrives, the whole kingdom repaints
        .id(appState.godMode)
        // Signature burnt-orange accent (royal purple in god mode)
        .tint(appState.godMode ? Color.royalPurple : Color.retroAccent)
        .overlay(alignment: .top) {
            if appState.godMode {
                Label("ROYAL MODE", systemImage: "crown.fill")
                    .font(.caption2.weight(.bold))
                    .kerning(1.5)
                    .foregroundColor(Color.royalGold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.royalPurple.opacity(0.25), in: Capsule())
                    .overlay(Capsule().stroke(Color.royalPurple.opacity(0.5), lineWidth: 1))
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var navigationBody: some View {
        // The sidebar always springs back open if anything hides it
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // LEFT SIDE: the sidebar
            VStack(spacing: 0) {
            // Search lives ABOVE the list (a text field inside a List
            // confuses macOS and can blank the whole sidebar)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundColor(Color.notionSecondaryText)
                TextField("Search", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($searchFocused)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(Color.notionSecondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.notionHover, in: RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            List(selection: $selection) {
                if filteredNotes.contains(where: \.isPinned) {
                    Section {
                        ForEach(filteredNotes.filter(\.isPinned)) { note in
                            noteRow(note, icon: "pin.fill")
                        }
                    } header: {
                        sidebarHeader("Pinned")
                    }
                }

                Section {
                    ForEach(filteredNotes.filter { !$0.isPinned }) { note in
                        noteRow(note, icon: "note.text")
                    }
                } header: {
                    sidebarHeader("Notes")
                }

                if !appState.labels.isEmpty {
                    Section {
                        ForEach(appState.labels) { label in
                            Label {
                                Text(label.name)
                                    .foregroundColor(Color.notionText)
                            } icon: {
                                Circle()
                                    .fill(Color(hex: label.colorHex))
                                    .frame(width: 9, height: 9)
                            }
                            .tag(SidebarItem.label(label.id))
                            .accessibilityLabel("Label: \(label.name)")
                            .contextMenu {
                                Button("Delete Label", role: .destructive) {
                                    appState.deleteLabel(id: label.id)
                                }
                            }
                        }
                    } header: {
                        sidebarHeader("Labels")
                    }
                }

                Section {
                    ForEach(appState.teams) { team in
                        sidebarLink(team.name, icon: "person.3", tag: .team(team.id))
                            .contextMenu {
                                Button("Open Team") {
                                    selection = .team(team.id)
                                }
                                Button("Open Team Chat") {
                                    appState.chatPanelTeamID = team.id
                                }
                                Divider()
                                Button("New Project…") {
                                    newProjectName = ""
                                    newProjectPassword = ""
                                    newProjectTeam = team
                                }
                                Button("Add Member…") {
                                    newMemberName = ""
                                    newMemberEmail = ""
                                    addMemberTeam = team
                                }
                                Divider()
                                Button("Rename Team…") {
                                    renameText = team.name
                                    renameTeamTarget = team
                                }
                                Button("Delete Team…", role: .destructive) {
                                    teamPendingDelete = team
                                }
                            }
                        ForEach(team.projects) { project in
                            sidebarLink(project.name,
                                        icon: (project.passwordHash != nil || project.accessCodeHash != nil)
                                              ? "lock.fill" : "folder",
                                        tag: .project(team.id, project.id))
                                .padding(.leading, 14)
                                .contextMenu {
                                    Button("Open Project") {
                                        selection = .project(team.id, project.id)
                                    }
                                    Button("New Note Here") {
                                        appState.newNote(inProject: project.id, teamID: team.id)
                                        if let id = appState.selectedNoteID {
                                            selection = .note(id)
                                        }
                                    }
                                    Divider()
                                    Button("Rename Project…") {
                                        renameText = project.name
                                        renameProjectInfo = (team.id, project.id)
                                    }
                                    if project.passwordHash != nil || project.accessCodeHash != nil {
                                        Button("Lock Now") {
                                            appState.unlockedProjects.remove(project.id)
                                            appState.unlockedProjectCodes.remove(project.id)
                                        }
                                    }
                                    Divider()
                                    Button("Delete Project…", role: .destructive) {
                                        deleteProjectInfo = (team.id, project.id, project.name)
                                    }
                                }

                            // The project's notes, nested like a file tree
                            // (locked or code-guarded projects keep their contents secret)
                            if !appState.isProjectLocked(project) && !appState.isProjectCodeLocked(project) {
                                ForEach(appState.notes.filter {
                                    project.noteIDs.contains($0.id) && !$0.isTrashed
                                }) { note in
                                    noteRow(note, icon: "note.text",
                                            inProject: (team.id, project.id))
                                        .padding(.leading, 32)
                                }
                            }
                        }
                    }

                    Button {
                        showNewTeam = true
                    } label: {
                        Label {
                            Text("New Team…")
                                .foregroundColor(Color.notionSecondaryText)
                        } icon: {
                            Image(systemName: "plus")
                                .foregroundColor(Color.notionSecondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .selectionDisabled()

                    Button {
                        joinLink = ""
                        showJoinTeam = true
                    } label: {
                        Label {
                            Text("Join Team…")
                                .foregroundColor(Color.notionSecondaryText)
                        } icon: {
                            Image(systemName: "icloud.and.arrow.down")
                                .foregroundColor(Color.notionSecondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .selectionDisabled()
                } header: {
                    sidebarHeader("Teams")
                }

                Section {
                    sidebarLink("Task Board", icon: "rectangle.split.3x1", tag: .board)
                    sidebarLink("Calendar", icon: "calendar", tag: .calendar)
                    sidebarLink("Trash", icon: "trash", tag: .trash)
                    sidebarLink("Settings", icon: "gearshape", tag: .settings)
                } header: {
                    sidebarHeader("More")
                }
            }
            .scrollContentBackground(.hidden)

            RetroStripes()  // the app's signature flourish
            }
            .background(Color.notionSidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .toolbar {
                // Click = blank note. The little arrow = pick a template.
                Menu {
                    Button("Blank Note") { makeNote { appState.newNote() } }
                    Divider()
                    ForEach(NoteTemplate.allCases) { template in
                        Button {
                            makeNote { appState.newNote(from: template) }
                        } label: {
                            Label(template.rawValue, systemImage: template.icon)
                        }
                    }
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                } primaryAction: {
                    makeNote { appState.newNote() }
                }
                .help("New note — hold for templates")
            }
        } detail: {
            Group {
            // RIGHT SIDE: whatever was picked
            switch selection {
            case .note(let id):
                if let note = appState.notes.first(where: { $0.id == id && !$0.isTrashed }) {
                    if appState.isNoteLocked(note) {
                        PasswordGateView(
                            title: "\"\(note.title.isEmpty ? "Untitled" : note.title)\" is locked",
                            onTry: { password in
                                appState.unlockNote(id: note.id, password: password)
                            },
                            onForgot: {
                                appState.unlockedNotes.insert(note.id)
                            }
                        )
                    } else {
                        VStack(spacing: 0) {
                            tabBar
                            NoteEditorView(note: note)
                                .id(note.id) // fresh editor for each note
                        }
                        .navigationTitle(note.title.isEmpty ? "Untitled" : note.title)
                    }
                } else {
                    placeholder
                }
            case .label(let id):
                LabelNotesView(labelID: id, selection: $selection)
            case .team(let id):
                TeamDetailView(teamID: id, selection: $selection)
            case .project(let teamID, let projectID):
                ProjectDetailView(teamID: teamID, projectID: projectID, selection: $selection)
            case .board:
                TaskBoardView()
            case .calendar:
                CalendarSyncView()
            case .trash:
                TrashView()
            case .settings:
                SettingsDetailView()
            case nil:
                placeholder
            }
            }
            // Browser-style Back — you can always turn around
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        if let previous = selectionHistory.popLast() {
                            navigatingBack = true
                            selection = previous
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(selectionHistory.isEmpty)
                    .help("Back")
                    .accessibilityLabel("Back")
                }
            }
        }
        .frame(minWidth: 700, minHeight: 450)
        .alert(
            "Delete \"\(teamPendingDelete?.name ?? "team")\"?",
            isPresented: Binding(
                get: { teamPendingDelete != nil },
                set: { if !$0 { teamPendingDelete = nil } }
            )
        ) {
            Button("Delete Team Forever", role: .destructive) {
                if let team = teamPendingDelete {
                    appState.deleteTeam(id: team.id)
                }
                teamPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                teamPendingDelete = nil
            }
        } message: {
            Text("This erases all the team's projects, members, roles, and chat history for good. Your notes stay safe. This cannot be undone.")
        }
        .alert("Rename Team", isPresented: Binding(
            get: { renameTeamTarget != nil },
            set: { if !$0 { renameTeamTarget = nil } }
        )) {
            TextField("Team name", text: $renameText)
            Button("Rename") {
                if let team = renameTeamTarget {
                    appState.renameTeam(id: team.id, name: renameText)
                }
                renameTeamTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTeamTarget = nil }
        }
        .alert("New Project in \"\(newProjectTeam?.name ?? "")\"", isPresented: Binding(
            get: { newProjectTeam != nil },
            set: { if !$0 { newProjectTeam = nil } }
        )) {
            TextField("Project name", text: $newProjectName)
            SecureField("Password", text: $newProjectPassword)
            Button("Create") {
                if let team = appState.teams.first(where: { $0.id == newProjectTeam?.id }) {
                    let name = newProjectName.trimmingCharacters(in: .whitespaces)
                    let needsPassword = team.projects.count >= 2
                    if !name.isEmpty && !(needsPassword && newProjectPassword.isEmpty) {
                        appState.addProject(to: team.id, named: name,
                                            password: newProjectPassword.isEmpty ? nil : newProjectPassword)
                    }
                }
                newProjectTeam = nil
            }
            Button("Cancel", role: .cancel) { newProjectTeam = nil }
        } message: {
            Text("Password is optional — unless the team already has 2+ projects, then it's required.")
        }
        .alert("Add Member to \"\(addMemberTeam?.name ?? "")\"", isPresented: Binding(
            get: { addMemberTeam != nil },
            set: { if !$0 { addMemberTeam = nil } }
        )) {
            TextField("Name", text: $newMemberName)
            TextField("Email (optional)", text: $newMemberEmail)
            Button("Add") {
                if let team = addMemberTeam,
                   !newMemberName.trimmingCharacters(in: .whitespaces).isEmpty {
                    appState.addMember(to: team.id, name: newMemberName, email: newMemberEmail)
                }
                addMemberTeam = nil
            }
            Button("Cancel", role: .cancel) { addMemberTeam = nil }
        }
        .alert("Rename Project", isPresented: Binding(
            get: { renameProjectInfo != nil },
            set: { if !$0 { renameProjectInfo = nil } }
        )) {
            TextField("Project name", text: $renameText)
            Button("Rename") {
                if let info = renameProjectInfo {
                    appState.renameProject(teamID: info.teamID, projectID: info.projectID, name: renameText)
                }
                renameProjectInfo = nil
            }
            Button("Cancel", role: .cancel) { renameProjectInfo = nil }
        }
        .alert("Delete \"\(deleteProjectInfo?.name ?? "project")\"?", isPresented: Binding(
            get: { deleteProjectInfo != nil },
            set: { if !$0 { deleteProjectInfo = nil } }
        )) {
            Button("Delete Project Forever", role: .destructive) {
                if let info = deleteProjectInfo {
                    appState.deleteProject(teamID: info.teamID, projectID: info.projectID)
                }
                deleteProjectInfo = nil
            }
            Button("Cancel", role: .cancel) { deleteProjectInfo = nil }
        } message: {
            Text("The project, its member rights, and its lock are erased. The notes inside stay safe in your library.")
        }
        .alert("Join a Shared Team", isPresented: $showJoinTeam) {
            TextField("Paste the invite link here", text: $joinLink)
            Button("Join") {
                if !joinLink.trimmingCharacters(in: .whitespaces).isEmpty {
                    appState.joinTeam(inviteLink: joinLink)
                }
                joinLink = ""
            }
            Button("Cancel", role: .cancel) { joinLink = "" }
        } message: {
            Text("Ask the team owner for their iCloud invite link (they get it from Share Team via iCloud).")
        }
        .alert("New Team", isPresented: $showNewTeam) {
            TextField("Team name", text: $newTeamName)
            Button("Create") {
                let name = newTeamName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    appState.createTeam(named: name)
                }
                newTeamName = ""
            }
            Button("Cancel", role: .cancel) {
                newTeamName = ""
            }
        } message: {
            Text("You'll be the admin. Add members and projects on the team page.")
        }
        // If iCloud sync is on, sync quietly when the app opens
        .task {
            if appState.syncProvider == .icloud {
                appState.performManualSync()
            }
        }
        // If the sidebar ever tries to hide, it springs back open
        .onChange(of: columnVisibility) { _, newValue in
            if newValue != .all {
                columnVisibility = .all
            }
        }
        // ⌘F jumps into the search box
        .onChange(of: appState.searchFocusRequest) {
            searchFocused = true
        }
        // ⌘W closes the current tab (or the window when no tab is open)
        .onChange(of: appState.closeTabRequest) {
            if case .note(let id) = selection {
                closeTab(id)
            } else {
                NSApp.keyWindow?.performClose(nil)
            }
        }
        // New notes (from anywhere — menus, quick capture, templates) open right away
        .onChange(of: appState.selectedNoteID) { _, newID in
            if let newID {
                selection = .note(newID)
            }
        }
        // Opening a note adds it to the tab row
        .onChange(of: selection) { oldSelection, newSelection in
            // Breadcrumbs: remember where we came from (unless we're going back)
            if navigatingBack {
                navigatingBack = false
            } else if let oldSelection, oldSelection != newSelection {
                selectionHistory.append(oldSelection)
                if selectionHistory.count > 30 {
                    selectionHistory.removeFirst()
                }
            }
            // Leaving a locked note starts its re-lock countdown;
            // coming back cancels it.
            if case .note(let oldID) = oldSelection, oldSelection != newSelection {
                appState.noteLeft(id: oldID)
            }
            if case .note(let newID) = newSelection {
                appState.noteOpened(id: newID)
            }
            if case .note(let id) = newSelection, !openTabs.contains(id) {
                openTabs.append(id)
            }
            // If the chat drawer is open, it follows the team you click
            if appState.chatPanelTeamID != nil {
                if case .team(let id) = newSelection {
                    appState.chatPanelTeamID = id
                } else if case .project(let teamID, _) = newSelection {
                    appState.chatPanelTeamID = teamID
                }
            }
        }
    }

    // MARK: - Note tabs (like browser tabs)

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(openTabs, id: \.self) { id in
                    if let note = appState.notes.first(where: { $0.id == id }) {
                        tabChip(note)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(Color.notionSidebar)
        .borderBottom()
    }

    private func tabChip(_ note: Note) -> some View {
        let isActive = selection == .note(note.id)
        return HStack(spacing: 6) {
            Image(systemName: "note.text")
                .font(.caption2)
                .foregroundColor(Color.notionSecondaryText)
            Text(note.title.isEmpty ? "Untitled" : note.title)
                .font(.callout)
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            Button {
                closeTab(note.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(Color.notionSecondaryText)
            }
            .buttonStyle(.plain)
            .help("Close tab")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isActive ? Color.notionPaper : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isActive ? Color.notionBorder : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selection = .note(note.id)
        }
    }

    private func closeTab(_ id: UUID) {
        openTabs.removeAll { $0 == id }
        if selection == .note(id) {
            if let lastOpen = openTabs.last {
                selection = .note(lastOpen)
            } else {
                selection = nil
            }
        }
    }

    // Small quiet capital-letter section titles, like Notion's
    private func sidebarHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(Color.notionSecondaryText)
            .kerning(0.5)
    }

    // A gray-icon row for Task Board / Calendar / Settings
    private func sidebarLink(_ title: String, icon: String, tag: SidebarItem) -> some View {
        Label {
            Text(title)
                .foregroundColor(Color.notionText)
        } icon: {
            Image(systemName: icon)
                .foregroundColor(Color.notionSecondaryText)
        }
        .tag(tag)
    }

    // One sidebar row for a note, with right-click actions.
    private func noteRow(_ note: Note, icon: String,
                         inProject: (teamID: UUID, projectID: UUID)? = nil) -> some View {
        Label {
            Text(note.title.isEmpty ? "Untitled" : note.title)
                .foregroundColor(Color.notionText)
        } icon: {
            // padlock tells the truth: shut = locked, open & orange = unlocked
            if note.passwordHash != nil {
                if appState.isNoteLocked(note) {
                    Image(systemName: "lock.fill")
                        .foregroundColor(Color.notionSecondaryText)
                } else {
                    Image(systemName: "lock.open.fill")
                        .foregroundColor(Color.retroAccent)
                }
            } else {
                Image(systemName: icon)
                    .foregroundColor(Color.notionSecondaryText)
            }
        }
        .tag(SidebarItem.note(note.id))
        .contextMenu {
            Button("Open Note") {
                selection = .note(note.id)
            }
            Button(note.isPinned ? "Unpin" : "Pin to Top") {
                appState.togglePin(id: note.id)
            }
            Button("Duplicate") {
                appState.duplicateNote(id: note.id)
            }
            if let context = inProject {
                Button("Remove from Project") {
                    appState.toggleNote(note.id, inProject: context.projectID, teamID: context.teamID)
                }
            }
            Divider()
            Button("Move to Trash", role: .destructive) {
                appState.deleteNote(note)
            }
        }
    }

    // Make a note and jump straight into it.
    private func makeNote(_ create: () -> Void) {
        create()
        if let id = appState.selectedNoteID {
            selection = .note(id)
        }
    }

    private var placeholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "note.text")
                .font(.system(size: 44))
                .foregroundColor(Color.notionSecondaryText.opacity(0.6))
            Text("Pick a note on the left, or click the pencil to make a new one")
                .foregroundColor(Color.notionSecondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.notionPaper)
    }
}

#Preview {
    ContentView()
        .environment(AppState())
}
