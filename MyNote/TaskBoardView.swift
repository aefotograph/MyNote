import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

// Lets a task card be picked up and dragged between columns.
// ("nonisolated" keeps drag & drop outside the main room, as Swift prefers.)
nonisolated extension TaskItem: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

// Each column gets its own dot color, like your screenshot.
extension TaskStatus {
    var color: Color {
        switch self {
        case .todo: .purple
        case .inProgress: .orange
        case .inReview: .blue
        case .complete: .green
        }
    }
}

// MARK: - The whole board

struct TaskBoardView: View {
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(TaskStatus.allCases) { status in
                    TaskColumnView(status: status)
                }
            }
            .padding()
        }
        .background(Color.notionPaper)
    }
}

// MARK: - One column (like "To-do")

struct TaskColumnView: View {
    @Environment(AppState.self) private var appState
    let status: TaskStatus

    private var tasksHere: [TaskItem] {
        appState.tasks.filter { $0.status == status }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Column header: colored dot + name + count
            HStack(spacing: 6) {
                Circle()
                    .fill(status.color)
                    .frame(width: 8, height: 8)
                Text(status.rawValue)
                    .font(.headline)
                Text("\(tasksHere.count)")
                    .foregroundColor(.gray)
                Spacer()
            }

            // The cards
            ForEach(tasksHere) { task in
                TaskCardView(task: task)
            }

            // Add a card to this column
            Button {
                appState.addTask(status: status)
            } label: {
                Label("New", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .foregroundColor(.gray)
            .padding(.top, 4)
        }
        .padding(12)
        .frame(width: 250, alignment: .top)
        .background(Color.notionSidebar, in: RoundedRectangle(cornerRadius: 12))
        // Dragged cards dropped here land in this column
        .dropDestination(for: TaskItem.self) { dropped, _ in
            for item in dropped {
                appState.moveTask(id: item.id, to: status)
            }
            return true
        }
    }
}

// MARK: - One card

struct TaskCardView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    let task: TaskItem

    var body: some View {
        HStack(spacing: 8) {
            // Click the text to rename the task
            TextField("Task name", text: Binding(
                get: { task.title },
                set: { appState.renameTask(id: task.id, to: $0) }
            ))
            .textFieldStyle(.plain)

            Button {
                appState.nudgeTask(id: task.id, forward: false)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)
            .help("Move one column left")

            Button {
                appState.nudgeTask(id: task.id, forward: true)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
            .help("Move one column right")

            Button {
                let deleted = task
                appState.deleteTask(id: task.id)
                // ⌘Z brings it right back
                undoManager?.registerUndo(withTarget: appState) { state in
                    Task { @MainActor in
                        state.restoreTask(deleted)
                    }
                }
                undoManager?.setActionName("Delete Task")
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .help("Delete this task")
            .accessibilityLabel("Delete task")
        }
        .padding(10)
        .background(Color.notionPaper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.notionBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 1.5, y: 1)
        .draggable(task) // pick me up and drop me on another column!
    }
}

#Preview {
    TaskBoardView()
        .environment(AppState())
}
