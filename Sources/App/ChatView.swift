import SwiftUI
import Reflect

@MainActor
@Observable
final class ChatState {
    enum ContextSource: String, CaseIterable, Identifiable {
        case search
        case note
        var id: String { rawValue }
        var label: String {
            switch self {
            case .search: return "Search results"
            case .note: return "Current note"
            }
        }
    }

    var input = ""
    var busy = false
    var statusText: String?
    var contextSource: ContextSource = .search
    private(set) var messages: [ChatMessage] = []

    private var sessionID: String?
    private let history: ChatHistory
    private let settingsStore = AIProviderSettingsStore()
    private unowned let appState: AppState

    init(appState: AppState) {
        self.appState = appState
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Reflect", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.history = ChatHistory(directory: support)
        sessionID = history.newSession().id
    }

    var citations: [ChatCitation] = []

    var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy
    }

    func send() async {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy, let sessionID else { return }
        input = ""
        busy = true
        statusText = nil
        history.append(role: .user, text: question, to: sessionID)
        messages = history.session(id: sessionID)?.messages ?? []

        let settings = settingsStore.settings
        guard let providerID = AIProviderID(rawValue: settings.providerID),
              let apiKey = settings.key(for: settings.providerID) else {
            statusText = "Add an AI provider key in Settings first."
            busy = false
            return
        }

        let baseURL: URL
        switch providerID {
        case .openai: baseURL = URL(string: "https://api.openai.com")!
        case .anthropic: baseURL = URL(string: "https://api.anthropic.com")!
        case .google: baseURL = URL(string: "https://generativelanguage.googleapis.com")!
        case .openrouter: baseURL = URL(string: "https://openrouter.ai/api")!
        case .openaiCompatible: baseURL = URL(string: "https://api.openai.com")!
        }

        let client = AIChatClient(
            provider: providerID,
            model: settings.model,
            apiKey: apiKey,
            baseURL: baseURL
        )

        let results: [SearchResult]
        if contextSource == .note, let note = appState.selectedNote {
            results = [SearchResult(id: "note", note: note, snippet: "")]
        } else {
            results = appState.searchResults
        }
        let assembled = ChatContext.assemble(results: results, store: appState.store)
        citations = assembled.citations

        if assembled.citations.isEmpty {
            statusText = "No note context to ask over. Select a note or run a search first."
            busy = false
            return
        }

        do {
            let answer = try await client.complete(
                question: question,
                context: assembled.context,
                systemPrompt: settings.systemPrompt
            )
            history.append(role: .assistant, text: answer, to: sessionID)
            messages = history.session(id: sessionID)?.messages ?? []
        } catch let error as AIError {
            switch error {
            case .unauthorized: statusText = "The AI provider rejected the key (401)."
            case .rateLimited: statusText = "The AI provider rate limited the request (429)."
            case .httpStatus(let code): statusText = "AI request failed (HTTP \(code))."
            case .badResponse: statusText = "The AI provider returned an unreadable response."
            }
        } catch {
            statusText = "AI request failed: \(error.localizedDescription)"
        }
        busy = false
    }
}

struct ChatView: View {
    @State private var chat: ChatState?
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let chat {
                ChatMessagesView(chat: chat)
                Divider()
                composer(chat)
            }
        }
        .frame(width: 620, height: 520)
        .background(Theme.surface)
        .task {
            if chat == nil {
                chat = ChatState(appState: appState)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Ask your notes")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
            Spacer()
            if let chat {
                Picker("", selection: Bindable(chat).contextSource) {
                    ForEach(ChatState.ContextSource.allCases) { source in
                        Text(source.label).tag(source)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func composer(_ chat: ChatState) -> some View {
        HStack(spacing: 8) {
            TextField("Ask about the current context…", text: Bindable(chat).input)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onSubmit {
                    Task { await chat.send() }
                }
            Button {
                Task { await chat.send() }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(chat.canSend ? Theme.accent : Theme.coolgray300)
            }
            .buttonStyle(.plain)
            .disabled(!chat.canSend)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

struct ChatMessagesView: View {
    var chat: ChatState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let status = chat.statusText {
                        Text(status)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.indigo600)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.accentSoft))
                    }
                    ForEach(chat.messages) { message in
                        messageBubble(message)
                    }
                    if chat.busy {
                        Text("Thinking…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(16)
            }
            .onChange(of: chat.messages.count) {
                if let last = chat.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private func messageBubble(_ message: ChatMessage) -> some View {
        let isUser = message.role == .user
        HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                if !isUser {
                    let cited = ChatContext.citedNotes(in: message.text, citations: chat.citations)
                    if !cited.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(cited) { citation in
                                Text("[\(citation.id)] \(citation.title)")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.accentSoftText)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.accentSoft))
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(isUser ? Theme.accentSoft : Theme.surfaceSunken)
            )
            if !isUser { Spacer(minLength: 40) }
        }
        .id(message.id)
    }
}
