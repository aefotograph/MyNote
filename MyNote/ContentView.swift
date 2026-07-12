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
        return living.filter {
            $0.title.lowercased().contains(q) ||
            String($0.content.characters).lowercased().contains(q)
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
    }

    private var navigationBody: some View {
        NavigationSplitView {
            // LEFT SIDE: the sidebar
            List(selection: $selection) {
                // Notion-style search box, tucked inside the sidebar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                    TextField("Search", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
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
                .listRowSeparator(.hidden)
                .selectionDisabled()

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

                            // The project's notes, nested like a file tree
                            // (locked or code-guarded projects keep their contents secret)
                            if !appState.isProjectLocked(project) && !appState.isProjectCodeLocked(project) {
                                ForEach(appState.notes.filter {
                                    project.noteIDs.contains($0.id) && !$0.isTrashed
                                }) { note in
                                    noteRow(note, icon: "note.text")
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
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .scrollContentBackground(.hidden)
            .background(Color.notionSidebar)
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
        // Opening a note adds it to the tab row
        .onChange(of: selection) { _, newSelection in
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
    private func noteRow(_ note: Note, icon: String) -> some View {
        Label {
            Text(note.title.isEmpty ? "Untitled" : note.title)
                .foregroundColor(Color.notionText)
        } icon: {
            // locked notes show a little padlock instead
            Image(systemName: note.passwordHash != nil ? "lock.fill" : icon)
                .foregroundColor(Color.notionSecondaryText)
        }
        .tag(SidebarItem.note(note.id))
        .contextMenu {
            Button(note.isPinned ? "Unpin" : "Pin to Top") {
                appState.togglePin(id: note.id)
            }
            Button("Delete", role: .destructive) {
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
