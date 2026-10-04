import AVFoundation
import Reflect

@MainActor
@Observable
final class AudioMemoController {
    enum Phase: Equatable {
        case idle
        case recording
        case transcribing
    }

    private(set) var phase: Phase = .idle
    var statusText: String?

    private var recorder: AVAudioRecorder?
    private var memoURL: URL?
    private let configStore = AIProviderConfigStore()
    private let transcriptionStore = TranscriptionSettingsStore()

    func toggle(appState: AppState) {
        switch phase {
        case .idle:
            startRecording(appState: appState)
        case .recording, .transcribing:
            stopAndProcess(appState: appState)
        }
    }

    private func startRecording(appState: AppState) {
        beginRecording(appState: appState)
    }

    private func beginRecording(appState: AppState) {
        Task { @MainActor in
            #if os(iOS)
            // iOS gates the microphone behind AVAudioSession + a permission
            // prompt; macOS prompts via the usage description on first use.
            let session = AVAudioSession.sharedInstance()
            let granted = await withCheckedContinuation { continuation in
                session.requestRecordPermission { continuation.resume(returning: $0) }
            }
            guard granted else {
                statusText = "Microphone access is required to record memos."
                return
            }
            do {
                try session.setCategory(.playAndRecord, mode: .default)
                try session.setActive(true)
            } catch {
                statusText = "Could not activate the microphone: \(error.localizedDescription)"
                return
            }
            #endif
            beginRecordingNow(appState: appState)
        }
    }

    private func beginRecordingNow(appState: AppState) {
        do {
            let url = AudioMemo.memoURL(in: appState.store.folder, at: Date())
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            recorder.record()
            self.recorder = recorder
            self.memoURL = url
            phase = .recording
        } catch {
            statusText = "Could not start recording: \(error.localizedDescription)"
        }
    }

    private func stopAndProcess(appState: AppState) {
        guard let recorder, let memoURL else { return }
        recorder.stop()
        self.recorder = nil
        phase = .transcribing

        let config = configStore.config.sanitized
        guard !config.apiKey.isEmpty else {
            statusText = "Add your provider API key in Settings to transcribe audio memos."
            phase = .idle
            return
        }
        let transcriptionSettings = transcriptionStore.settings
        let client = TranscriptionClient(
            apiKey: config.apiKey,
            model: transcriptionSettings.model,
            baseURL: config.chatEndpointBase,
            language: transcriptionSettings.language,
            prompt: nil
        )

        Task { @MainActor [weak self] in
            do {
                let text = try await client.transcribe(audioURL: memoURL)
                let daily = try appState.store.ensureDaily(date: Date())
                try AudioMemo.insertTranscript(
                    text,
                    memoName: memoURL.lastPathComponent,
                    into: daily,
                    store: appState.store
                )
                self?.statusText = "Transcript added to today's note."
            } catch {
                self?.statusText = "Transcription failed: \(error.localizedDescription)"
            }
            self?.phase = .idle
        }
    }
}
