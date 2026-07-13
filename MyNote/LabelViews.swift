import SwiftUI

// MARK: - Label Picker
// A little popover: tick labels on/off for this note, or invent a new one.

struct LabelPickerView: View {
    @Environment(AppState.self) private var appState
    @Binding var note: Note
    @State private var newLabelName = ""
    @State private var newLabelColor = "E53935"

    // 12 label colors (same rainbow spirit as the text palette)
    static let colorChoices = [
        "E53935", "FB8C00", "FDD835", "43A047", "26A69A", "00ACC1",
        "1E88E5", "3949AB", "8E24AA", "D81B60", "6D4C41", "757575"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Labels", systemImage: "tag.fill")
                .font(.headline)

            // Existing labels: click to put on / take off this note
            if !appState.labels.isEmpty {
                VStack(spacing: 4) {
                    ForEach(appState.labels) { label in
                        let isOn = note.labelIDs.contains(label.id)
                        Button {
                            toggle(label)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hex: label.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(label.name)
                                Spacer()
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundColor(.secondary)
                                    .opacity(isOn ? 1 : 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                isOn ? Color.primary.opacity(0.06) : .clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()
            }

            Text("NEW LABEL")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField("Name", text: $newLabelName)
                .textFieldStyle(.roundedBorder)

            // Pick a color — the checkmark shows your choice
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 10), count: 6),
                      spacing: 10) {
                ForEach(Self.colorChoices, id: \.self) { hex in
                    Button {
                        newLabelColor = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 22, height: 22)
                            .overlay {
                                if newLabelColor == hex {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(newLabelColor == hex ? "Selected label color" : "Label color option")
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                let name = newLabelName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let label = appState.addLabel(name: name, colorHex: newLabelColor)
                note.labelIDs.append(label.id)
                appState.updateNote(note)
                newLabelName = ""
            } label: {
                Text("Add Label")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: newLabelColor))
            .disabled(newLabelName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(16)
        .frame(width: 240)
    }

    private func toggle(_ label: NoteLabel) {
        if let i = note.labelIDs.firstIndex(of: label.id) {
            note.labelIDs.remove(at: i)
        } else {
            note.labelIDs.append(label.id)
        }
        appState.updateNote(note)
    }
}

// MARK: - Label page
// Click a label in the sidebar to see every note wearing it.

struct LabelNotesView: View {
    @Environment(AppState.self) private var appState
    let labelID: UUID
    @Binding var selection: SidebarItem?

    var body: some View {
        let label = appState.labels.first { $0.id == labelID }
        let matching = appState.notes.filter { $0.labelIDs.contains(labelID) && !$0.isTrashed }

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: label?.colorHex ?? "888888"))
                    .frame(width: 12, height: 12)
                Text(label?.name ?? "Label")
                    .font(.title2)
                    .bold()
                Text("\(matching.count)")
                    .foregroundColor(.gray)
            }
            .padding([.top, .horizontal])

            if matching.isEmpty {
                Text("No notes wear this label yet. Open a note and click the tag button!")
                    .foregroundColor(.gray)
                    .padding(.horizontal)
                Spacer()
            } else {
                List(matching) { note in
                    Button {
                        selection = .note(note.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title.isEmpty ? "Untitled" : note.title)
                                .font(.headline)
                            Text(String(note.content.characters).prefix(80))
                                .font(.caption)
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
