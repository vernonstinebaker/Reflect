import SwiftUI
import AppKit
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
                    graphSection
                    aiSection
                    apiKeySection
                    gitSection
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
                Button("Check Status") {
                    refreshGitStatus()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surfaceSunken))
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
            appState.switchGraph(to: url)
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
        } catch {
            gitStatus = "Not a git repository"
        }
    }
}
