import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Reflect
import Security

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var settings = BYOKSettings()
    @State private var settingsStore = SettingsStore()
    @State private var gitStatus: String = ""
    @State private var aiSettings = AIProviderSettings()
    @State private var aiStore = AIProviderSettingsStore()
    @State private var gitName = UserDefaults.standard.string(forKey: "gitName") ?? ""
    @State private var gitEmail = UserDefaults.standard.string(forKey: "gitEmail") ?? ""
    @State private var gitRemote = UserDefaults.standard.string(forKey: "gitRemote") ?? ""
    @State private var gitHasRemote = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Settings")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    appearanceSection
                    calendarSection
                    graphSection
                    aiSection
                    apiKeySection
                    gitSection
                    dataSection
                    aboutSection
                }
                .padding(20)
            }
        }
        .frame(width: 460, height: 560)
        .background(Theme.surface)
        .onAppear {
            settings = settingsStore.settings
            aiSettings = aiStore.settings
            refreshGitStatus()
        }
    }

    private var graphSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GRAPH")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(alignment: .leading, spacing: 8) {
                Text(appState.store.folder.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                Button("Choose Notes Folder…") {
                    chooseGraphFolder()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    private var apiKeySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("EMBEDDINGS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(spacing: 8) {
                HStack {
                    Text("Provider")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Picker("", selection: $settings.providerName) {
                        Text("OpenAI").tag("OpenAI")
                        Text("Local").tag("Local")
                    }
                    .labelsHidden()
                    .frame(width: 100)
                }

                HStack {
                    Text("Semantic Search")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Toggle("", isOn: $settings.semanticSearchEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                HStack {
                    Text("API Key")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    SecureField("sk-...", text: $settings.apiKey)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }

                HStack {
                    Text("Model")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    TextField("text-embedding-3-small", text: $settings.model)
                        .font(.system(size: 12))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))

            Button {
                settingsStore.settings = settings
                appState.settingsDidChange()
            } label: {
                Text("Save")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("APPEARANCE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)
            VStack(spacing: 8) {
                HStack {
                    Text("Theme")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Picker("", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    @AppStorage("appearance") private var appearance = "system"
    @State private var calendarSettings = CalendarSettingsStore()

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CALENDAR")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)
            VStack(spacing: 8) {
                HStack {
                    Text("Show events on daily notes")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { calendarSettings.settings.enabled },
                        set: { calendarSettings.settings = CalendarSettings(enabled: $0, calendarIDs: calendarSettings.settings.calendarIDs) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("AI PROVIDERS (BYOK)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(spacing: 8) {
                HStack {
                    Text("Provider")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Picker("", selection: $aiSettings.providerID) {
                        ForEach(AIProviderCatalog.all) { catalog in
                            Text(catalog.label).tag(catalog.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }

                HStack {
                    Text("Model")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Picker("", selection: $aiSettings.model) {
                        let catalog = AIProviderCatalog.catalog(for: aiSettings.providerID)
                        ForEach(catalog?.models ?? []) { model in
                            Text(model.label).tag(model.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }

                HStack {
                    Text("API Key")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    SecureField("Provider API key", text: Binding(
                        get: { aiSettings.keys[aiSettings.providerID] ?? "" },
                        set: { aiSettings.keys[aiSettings.providerID] = $0 }
                    ))
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                }

                Button {
                    aiStore.settings = aiSettings
                } label: {
                    Text("Save AI Settings")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    private var gitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GIT SYNC")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(alignment: .leading, spacing: 8) {
                Text(gitStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                HStack {
                    TextField("Your name", text: $gitName)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 130)
                    TextField("you@example.com", text: $gitEmail)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 170)
                }
                HStack {
                    TextField("git remote URL (SSH or HTTPS)", text: $gitRemote)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    Text(gitHasRemote ? "✓" : "")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.accent)
                }
                HStack(spacing: 8) {
                    Button("Check Status") {
                        refreshGitStatus()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Commit & Push") {
                        gitCommitAndPush()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("Pull") {
                        gitPull()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("IMPORT / EXPORT / BACKUPS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button("Export JSON…") { exportJSON() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Export ZIP…") { exportZip() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Backup Now") { backupNow() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                HStack(spacing: 8) {
                    Button("Import Markdown Folder…") { importFolder() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                if !dataStatus.isEmpty {
                    Text(dataStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    @State private var dataStatus = ""

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "reflect-export.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try ExportService.exportJSON(store: appState.store).write(to: url, options: .atomic)
                dataStatus = "Exported to \(url.lastPathComponent)."
            } catch {
                dataStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportZip() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "ReflectGraph.zip"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try ExportService.exportZip(store: appState.store, to: url)
                dataStatus = "Exported to \(url.lastPathComponent)."
            } catch {
                dataStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func importFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let report = try ImportService.importFolder(at: url, into: appState.store)
                appState.reindex()
                dataStatus = "Imported \(report.imported) notes (\(report.skipped) already present)."
            } catch {
                dataStatus = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private func backupNow() {
        do {
            let snapshot = try BackupService.backup(store: appState.store)
            dataStatus = "Backup written to \(snapshot.path)."
        } catch {
            dataStatus = "Backup failed: \(error.localizedDescription)"
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ABOUT")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(alignment: .leading, spacing: 4) {
                Text("Reflect")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("Local-first, Markdown-based note-taking")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Text("Version 1.0")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
        }
    }

    private func chooseGraphFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            appState.switchGraph(to: url, name: url.lastPathComponent)
        }
    }

    private func refreshGitStatus() {
        let gitSync = GitSync(directory: appState.store.folder)
        do {
            let status = try gitSync.status()
            if status.hasChanges {
                gitStatus = "Uncommitted changes: \(status.modifiedFiles.count + status.untrackedFiles.count) files"
            } else {
                gitStatus = "Repository is clean"
            }
            gitHasRemote = (try? gitSync.remoteURL(name: "origin")) != nil
        } catch {
            gitStatus = "Not a git repository"
        }
    }

    private func gitCommitAndPush() {
        let gitSync = GitSync(directory: appState.store.folder)
        do {
            try gitSync.initRepo()
            try gitSync.commit(
                message: "Sync from Reflect \(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short))",
                name: gitName.isEmpty ? "Reflect" : gitName,
                email: gitEmail.isEmpty ? "reflect@localhost" : gitEmail
            )
            if !gitRemote.isEmpty {
                if !gitHasRemote {
                    try gitSync.addRemote(name: "origin", url: gitRemote)
                }
                try gitSync.push(remote: "origin", branch: try gitSync.currentBranch(), setUpstream: true)
                gitStatus = "Committed and pushed."
            } else {
                gitStatus = "Committed locally (no remote configured)."
            }
            UserDefaults.standard.set(gitName, forKey: "gitName")
            UserDefaults.standard.set(gitEmail, forKey: "gitEmail")
            UserDefaults.standard.set(gitRemote, forKey: "gitRemote")
        } catch {
            gitStatus = "Sync failed: \(error.localizedDescription)"
        }
        refreshGitStatus()
    }

    private func gitPull() {
        let gitSync = GitSync(directory: appState.store.folder)
        do {
            let branch = try gitSync.currentBranch()
            try gitSync.pull(remote: "origin", branch: branch)
            try appState.store.reload()
            appState.reindex()
            gitStatus = "Pulled from origin/\(branch)."
        } catch {
            gitStatus = "Pull failed: \(error.localizedDescription)"
        }
    }
}
