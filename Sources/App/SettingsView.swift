import SwiftUI
import Reflect
import Security

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings = BYOKSettings()
    @State private var settingsStore = SettingsStore()
    @State private var gitStatus: String = ""
    @State private var isConfigured: Bool = false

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
                    apiKeySection
                    gitSection
                    aboutSection
                }
                .padding(20)
            }
        }
        .frame(width: 420, height: 480)
        .background(Theme.surface)
        .onAppear {
            settings = settingsStore.settings
            isConfigured = !settings.apiKey.isEmpty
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
                    Text("API Key")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    SecureField("sk-...", text: $settings.apiKey)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }

                HStack {
                    Text("Model")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    TextField("text-embedding-3-small", text: $settings.model)
                        .font(.system(size: 12))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.surfaceSunken)
            )

            Button {
                settingsStore.settings = settings
                isConfigured = !settings.apiKey.isEmpty
            } label: {
                Text("Save")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.radius)
                            .fill(Theme.accent)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var gitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GIT SYNC")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)

            VStack(spacing: 8) {
                if !gitStatus.isEmpty {
                    Text(gitStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 8) {
                    Button("Check Status") {
                        checkGitStatus()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Commit & Push") {
                        checkGitStatus()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.surfaceSunken)
            )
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
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.surfaceSunken)
            )
        }
    }

    private func checkGitStatus() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Reflect", isDirectory: true)
        let gitSync = GitSync(directory: base)
        do {
            let status = try gitSync.status()
            if status.hasChanges {
                gitStatus = "Uncommitted changes: \(status.modifiedFiles.count + status.untrackedFiles.count) files"
            } else {
                gitStatus = "Repository is clean"
            }
        } catch {
            gitStatus = "Not a git repo: \(error.localizedDescription)"
        }
    }
}
