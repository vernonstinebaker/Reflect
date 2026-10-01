import SwiftUI
import Reflect

@main
struct ReflectApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var store = NotesStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Reflect", isDirectory: true))
    @State private var selectedNote: Note?

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(store: store, selectedNote: $selectedNote)
                .frame(width: 220)
            Divider()
            WorkspaceView(note: selectedNote)
                .frame(minWidth: 400)
            Divider()
            ContextSidebarView()
                .frame(width: 200)
        }
    }
}

struct SidebarView: View {
    let store: NotesStore
    @Binding var selectedNote: Note?
    @State private var notes: [Note] = []
    @State private var searchText = ""

    var filteredNotes: [Note] {
        guard !searchText.isEmpty else { return notes }
        return notes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .padding(8)
            List(filteredNotes, selection: Binding(
                get: { selectedNote?.id },
                set: { id in selectedNote = notes.first { $0.id == id } }
            )) { note in
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.title)
                        .font(.headline)
                    Text(note.content.prefix(60))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .tag(note.id)
            }
            .listStyle(.sidebar)
        }
        .onAppear { reload() }
        .onChange(of: searchText) { reload() }
    }

    private func reload() {
        notes = store.allNotes
    }
}

struct WorkspaceView: View {
    let note: Note?

    var body: some View {
        Group {
            if let note {
                ScrollView {
                    Text(note.content)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(note.title)
            } else {
                ContentUnavailableView("No Note Selected", systemImage: "doc.text")
            }
        }
    }
}

struct ContextSidebarView: View {
    var body: some View {
        VStack {
            Text("Context")
                .font(.headline)
            Spacer()
        }
        .padding()
    }
}
