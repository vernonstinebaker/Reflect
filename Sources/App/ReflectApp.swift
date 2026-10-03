import SwiftUI
import Reflect
import Security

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
        .onAppear {
            icloudCheck()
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

    /// -uitest-icloud-check: print what this Mac sees for the shared iCloud
    /// container and also write it to /tmp/reflect-icloud-check.txt.
    private func icloudCheck() {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-icloud-check") else { return }
        let token = FileManager.default.ubiquityIdentityToken
        var attempts: [String] = []
        var resolved: URL?
        for attempt in 1...6 {
            if let url = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
                resolved = url
                attempts.append("try\(attempt):nil-id=OK \(url.path)")
                break
            }
            if let url = FileManager.default.url(forUbiquityContainerIdentifier: ICloudGraph.containerID) {
                resolved = url
                attempts.append("try\(attempt):explicit=OK \(url.path)")
                break
            }
            attempts.append("try\(attempt):both nil")
            Thread.sleep(forTimeInterval: 5)
        }
        let line = "ICLOUD-CHECK token=\(token.map { String(describing: $0) } ?? "nil") resolved=\(resolved?.path ?? "nil") attempts=[\(attempts.joined(separator: "; "))] graph=\(GraphLocation.current().path)"
        var secResults: [String] = []
        if let task = SecTaskCreateFromSelf(nil) {
            for key in ["com.apple.developer.ubiquity-container-identifiers",
                        "com.apple.developer.icloud-container-identifiers"] {
                let value = SecTaskCopyValueForEntitlement(task, key as CFString, nil)
                secResults.append("\(key)=\(value.map { String(describing: $0) } ?? "nil")")
            }
        }
        print(line + " | SEC " + secResults.joined(separator: " "))
        fflush(stdout)
        try? (line + "\nSEC " + secResults.joined(separator: " "))
            .write(to: URL(fileURLWithPath: "/tmp/reflect-icloud-check.txt"),
                   atomically: true, encoding: .utf8)
    }
}
