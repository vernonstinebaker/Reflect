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
    private let settingsStore = AIProviderSettingsStore()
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
        do {
            // macOS prompts for microphone access via NSMicrophoneUsageDescription
            // on first use; there is no AVAudioSession on this platform.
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

        let apiKey = settingsStore.settings.key(for: "openai")
        guard let apiKey else {
            statusText = "Add an OpenAI key in Settings to transcribe audio memos."
            phase = .idle
            return
        }
        let transcriptionSettings = transcriptionStore.settings
        let client = TranscriptionClient(
            apiKey: apiKey,
            model: transcriptionSettings.model,
            baseURL: URL(string: "https://api.openai.com")!,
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
