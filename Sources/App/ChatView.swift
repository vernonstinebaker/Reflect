import SwiftUI
import Reflect

@MainActor
@Observable
final class ChatState {
    var input = ""
    var busy = false
    var statusText: String?
    private(set) var messages: [ChatMessage] = []

    private var sessionID: String?
    private let history: ChatHistory
    private let configStore = AIProviderConfigStore()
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

        let config = configStore.config.sanitized
        guard !config.apiKey.isEmpty, !config.baseURL.isEmpty else {
            statusText = "Configure your AI provider (URL and API key) in Settings first."
            busy = false
            return
        }

        let client = AIChatClient(
            provider: .openaiCompatible,
            model: config.chatModel,
            apiKey: config.apiKey,
            baseURL: config.chatEndpointBase
        )

        // Retrieval runs across ALL notes — the question is embedded and the
        // most relevant notes become the grounded context (with citations).
        // The active note is pinned in front so "this note" questions keep
        // working. Heavy embedding work stays off the main actor.
        let store = appState.store
        let candidates = store.notes
        let active = appState.selectedNote
        let embeddingsDir = config.embeddingsCacheDirectory(fallback: store.folder)
        let provider = EmbeddingsResolver.provider(for: config)
        let retrieved = await Task.detached(priority: .userInitiated) {
            await ChatContext.retrieve(
                query: question,
                notes: candidates,
                activeNote: active,
                provider: provider,
                embeddingsDirectory: embeddingsDir)
        }.value

        // Full-text fallback when embeddings produced nothing (e.g. provider
        // failure) — private notes stay out of either path.
        var results = retrieved
        if results.isEmpty {
            results = Array(((try? appState.searchIndex.search(
                question, notes: candidates.filter { !$0.isPrivate })) ?? []).prefix(6))
        }

        let assembled = ChatContext.assemble(results: results, store: appState.store)
        citations = assembled.citations

        if assembled.citations.isEmpty {
            statusText = "No notes matched your question."
            busy = false
            return
        }

        do {
            let answer = try await client.complete(
                question: question,
                context: assembled.context,
                systemPrompt: config.systemPrompt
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
        #if os(macOS)
        .frame(width: 620, height: 520)
        #else
        .presentationDetents([.large])
        #endif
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
            TextField("Ask about your notes…", text: Bindable(chat).input)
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
