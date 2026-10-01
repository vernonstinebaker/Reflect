import SwiftUI
import Reflect

@main
struct ReflectApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { appState.createNote() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("Today's Note") { appState.openToday() }
                    .keyboardShortcut("d", modifiers: .command)
            }
            CommandGroup(after: .newItem) {
                Button("Show Graph") { appState.viewMode = .graph }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
        }
    }
}

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 260)
            Divider()
            WorkspaceView()
                .frame(minWidth: 400)
            Divider()
            ContextSidebarView()
                .frame(width: 300)
        }
        .background(Theme.surfaceApp)
        .sheet(isPresented: Binding(
            get: { appState.showSettings },
            set: { appState.showSettings = $0 }
        )) {
            SettingsView()
                .environment(appState)
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { appState.errorMessage != nil },
                set: { if !$0 { appState.errorMessage = nil } }
            )
        ) {
            Button("OK") { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        .onAppear {
            appState.startWatching()
        }
    }
}
