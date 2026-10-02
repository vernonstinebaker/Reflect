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
                Button("New from Template…") { appState.showTemplatePicker = true }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button("Today's Note") { appState.openToday() }
                    .keyboardShortcut("d", modifiers: .command)
            }
            CommandGroup(after: .newItem) {
                Button("Back") { appState.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                Button("Forward") { appState.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                Divider()
                Button("Command Palette…") { appState.showPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Ask Your Notes…") { appState.showChat = true }
                    .keyboardShortcut("j", modifiers: .command)
                Button("Show Graph") { appState.viewMode = .graph }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Keyboard Shortcuts") { appState.showShortcuts = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appState.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("appearance") private var appearance = "system"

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
        .sheet(isPresented: Binding(
            get: { appState.showShortcuts },
            set: { appState.showShortcuts = $0 }
        )) {
            ShortcutsDialog()
        }
        .sheet(isPresented: Binding(
            get: { appState.showChat },
            set: { appState.showChat = $0 }
        )) {
            ChatView()
                .environment(appState)
        }
        .sheet(isPresented: Binding(
            get: { appState.showTemplatePicker },
            set: { appState.showTemplatePicker = $0 }
        )) {
            TemplatePickerView()
                .environment(appState)
        }
        .overlay {
            if appState.showPalette {
                ZStack {
                    Color.black.opacity(0.2)
                        .onTapGesture { appState.showPalette = false }
                    CommandPaletteView()
                        .padding(.top, 80)
                }
                .environment(appState)
            }
        }
        .preferredColorScheme(appearanceScheme)
        .onOpenURL { url in
            if let link = DeepLinkRouter.parse(url) {
                appState.handleDeepLink(link)
            }
        }
        .onAppear {
            appState.startWatching()
        }
    }

    private var appearanceScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
