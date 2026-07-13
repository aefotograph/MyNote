import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

// Lets a task row be picked up and dragged between sections.
nonisolated extension TaskItem: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

extension TaskStatus {
    var color: Color {
        switch self {
        case .todo: Color.retroAccent
        case .inProgress: .orange
        case .inReview: .blue
        case .complete: .green
        }
    }
}

extension TaskPriority {
    var color: Color {
        switch self {
        case .none: Color.notionSecondaryText
        case .low: .blue
        case .medium: .orange
        case .high: .red
        }
    }
}

// MARK: - The board: one calm checklist, grouped by status

struct TaskBoardView: View {
    @Environment(AppState.self) private var appState
    @State private var editingTask: TaskItem?
    @State private var filter: BoardFilter = .all
    @State private var showClearDone = false
    @State private var quickAdd = ""

    enum BoardFilter: String, CaseIterable, Identifiable {
        case all = "All tasks"
        case high = "High priority"
        case dueSoon = "Due soon"

        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Header
                HStack(spacing: 12) {
                    Text("Task Board")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(Color.notionText)
                    Spacer()
                    Picker("", selection: $filter) {
                        ForEach(BoardFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 150)

                    Button("Clear Done…") {
                        showClearDone = true
                    }
                    .disabled(!appState.tasks.contains { $0.status == .complete })
                }

                // Quick add — type, press Return, done
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(Color.retroAccent)
                    TextField("Add a task… (press Return)", text: $quickAdd)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            let title = quickAdd.trimmingCharacters(in: .whitespaces)
                            guard !title.isEmpty else { return }
                            appState.addTask(title: title)
                            quickAdd = ""
                        }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.notionSidebar, in: RoundedRectangle(cornerRadius: 8))

                // The four sections
                ForEach(TaskStatus.allCases) { status in
                    section(for: status)
                }
            }
            .padding(24)
            .frame(maxWidth: 640, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.notionPaper)
        .sheet(item: $editingTask) { task in
            TaskDetailView(task: task)
        }
        .alert("Clear all done tasks?", isPresented: $showClearDone) {
            Button("Clear Done Tasks", role: .destructive) {
                appState.clearDoneTasks()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every task in Complete is deleted for good.")
        }
    }

    private func tasks(in status: TaskStatus) -> [TaskItem] {
        appState.tasks
            .filter { $0.status == status }
            .filter { task in
                switch filter {
                case .all:
                    return true
                case .high:
                    return task.priority == .high
                case .dueSoon:
                    guard let due = task.dueDate else { return false }
                    return due < Date().addingTimeInterval(3 * 24 * 3600)
                }
            }
            .sorted { a, b in
                if a.priority != b.priority { return a.priority > b.priority }
                switch (a.dueDate, b.dueDate) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.dateCreated < b.dateCreated
                }
            }
    }

    @ViewBuilder
    private func section(for status: TaskStatus) -> some View {
        let rows = tasks(in: status)
        // Empty sections stay out of the way (except To-do, which invites you)
        if !rows.isEmpty || status == .todo {
            VStack(alignment: .leading, spacing: 2) {
                // Section header: small caps + count + quick add here
                HStack(spacing: 8) {
                    Text(status.rawValue.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(1.2)
                        .foregroundColor(status.color)
                    Text("\(rows.count)")
                        .font(.caption2)
                        .foregroundColor(Color.notionSecondaryText)
                    Spacer()
                    Button {
                        appState.addTask(status: status)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(Color.notionSecondaryText)
                    .help("New task in \(status.rawValue)")
                    .accessibilityLabel("New task in \(status.rawValue)")
                }
                .padding(.bottom, 4)

                Rectangle()
                    .fill(status.color.opacity(0.3))
                    .frame(height: 1.5)
                    .padding(.bottom, 4)

                if rows.isEmpty {
                    Text("Nothing here — add a task above, or drag one in.")
                        .font(.caption)
                        .foregroundColor(Color.notionSecondaryText)
                        .padding(.vertical, 8)
                } else {
                    ForEach(rows) { task in
                        TaskRowView(task: task, editingTask: $editingTask)
                        if task.id != rows.last?.id {
                            Divider().opacity(0.4)
                        }
                    }
                }
            }
            .dropDestination(for: TaskItem.self) { dropped, _ in
                for item in dropped {
                    appState.moveTask(id: item.id, to: status)
                }
                return true
            }
        }
    }
}

// MARK: - One task row

struct TaskRowView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    let task: TaskItem
    @Binding var editingTask: TaskItem?
    @State private var hovering = false

    private var isDone: Bool { task.status == .complete }

    var body: some View {
        HStack(spacing: 10) {
            // The check-circle: click to complete (or un-complete)
            Button(action: toggleDone) {
                ZStack {
                    Circle()
                        .stroke(isDone ? Color.green : Color.retroAccent, lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                    if isDone {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 10, height: 10)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(isDone ? "Mark as to-do" : "Mark as done")
            .accessibilityLabel(isDone ? "Mark as to-do" : "Mark as done")

            if task.priority != .none {
                Image(systemName: "flag.fill")
                    .font(.caption2)
                    .foregroundColor(task.priority.color)
                    .accessibilityLabel("\(task.priority.label) priority")
            }

            Text(task.title.isEmpty ? "Untitled task" : task.title)
                .foregroundColor(isDone ? Color.notionSecondaryText : Color.notionText)
                .strikethrough(isDone)
                .lineLimit(2)

            Spacer(minLength: 12)

            // Info chips, right-aligned
            if let due = task.dueDate {
                dueChip(due)
            }
            if !task.details.isEmpty {
                Image(systemName: "text.alignleft")
                    .font(.caption2)
                    .foregroundColor(Color.notionSecondaryText)
                    .help("Has notes")
            }
            if let noteID = task.linkedNoteID {
                Button {
                    appState.selectedNoteID = noteID
                } label: {
                    Image(systemName: "note.text")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundColor(Color.retroAccent)
                .help("Open linked note")
                .accessibilityLabel("Open linked note")
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .background(hovering ? Color.notionHover.opacity(0.5) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            editingTask = task  // click anywhere on the row to edit
        }
        .draggable(task)
        .contextMenu {
            Button("Edit…") { editingTask = task }
            Menu("Priority") {
                ForEach(TaskPriority.allCases) { p in
                    Button(p.label) {
                        var changed = task
                        changed.priority = p
                        appState.updateTask(changed)
                    }
                }
            }
            Menu("Move to") {
                ForEach(TaskStatus.allCases) { s in
                    if s != task.status {
                        Button(s.rawValue) {
                            appState.moveTask(id: task.id, to: s)
                        }
                    }
                }
            }
            Divider()
            Button("Delete", role: .destructive) { delete() }
        }
    }

    private func toggleDone() {
        withAnimation(.easeOut(duration: 0.15)) {
            appState.moveTask(id: task.id, to: isDone ? .todo : .complete)
        }
    }

    private func dueChip(_ due: Date) -> some View {
        let cal = Calendar.current
        let overdue = due < cal.startOfDay(for: Date()) && !isDone
        let today = cal.isDateInToday(due)
        let text = today ? "Today"
            : cal.isDateInTomorrow(due) ? "Tomorrow"
            : due.formatted(date: .abbreviated, time: .omitted)
        let color: Color = overdue ? .red : (today ? .orange : Color.notionSecondaryText)

        return HStack(spacing: 3) {
            Image(systemName: overdue ? "exclamationmark.circle" : "calendar")
            Text(text)
        }
        .font(.caption2)
        .foregroundColor(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12), in: Capsule())
    }

    private func delete() {
        let deleted = task
        appState.deleteTask(id: task.id)
        undoManager?.registerUndo(withTarget: appState) { state in
            Task { @MainActor in
                state.restoreTask(deleted)
            }
        }
        undoManager?.setActionName("Delete Task")
    }
}

// MARK: - The task editor (click any row)

struct TaskDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TaskItem
    @State private var hasDue: Bool

    init(task: TaskItem) {
        _draft = State(initialValue: task)
        _hasDue = State(initialValue: task.dueDate != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Task")
                    .font(.system(size: 20, weight: .bold, design: .serif))
                    .foregroundStyle(Color.notionText)
                Spacer()
                Button("Done") {
                    save()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

            TextField("What needs doing?", text: $draft.title)
                .textFieldStyle(.roundedBorder)
                .font(.title3)

            HStack(spacing: 16) {
                Picker("Priority", selection: $draft.priority) {
                    ForEach(TaskPriority.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .frame(maxWidth: 170)

                Picker("Status", selection: $draft.status) {
                    ForEach(TaskStatus.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .frame(maxWidth: 190)
            }

            HStack {
                Toggle("Due date", isOn: $hasDue)
                if hasDue {
                    DatePicker("", selection: Binding(
                        get: { draft.dueDate ?? Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400)) },
                        set: { draft.dueDate = $0 }
                    ), displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                }
                Spacer()
            }

            HStack {
                Text("Linked note")
                Spacer()
                Menu(linkedTitle) {
                    Button("None") { draft.linkedNoteID = nil }
                    Divider()
                    ForEach(appState.notes.filter { !$0.isTrashed }) { note in
                        Button(note.title.isEmpty ? "Untitled" : note.title) {
                            draft.linkedNoteID = note.id
                        }
                    }
                }
                .frame(maxWidth: 220)
            }

            Text("NOTES")
                .font(.caption2.weight(.semibold))
                .foregroundColor(Color.notionSecondaryText)
            TextEditor(text: $draft.details)
                .frame(minHeight: 90)
                .padding(6)
                .scrollContentBackground(.hidden)
                .background(Color.notionHover.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Button("Delete Task", role: .destructive) {
                    appState.deleteTask(id: draft.id)
                    dismiss()
                }
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 430)
        .onDisappear { save() }
    }

    private var linkedTitle: String {
        if let id = draft.linkedNoteID,
           let note = appState.notes.first(where: { $0.id == id }) {
            return note.title.isEmpty ? "Untitled" : note.title
        }
        return "None"
    }

    private func save() {
        if !hasDue {
            draft.dueDate = nil
        } else if draft.dueDate == nil {
            draft.dueDate = Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400))
        }
        appState.updateTask(draft)
    }
}
