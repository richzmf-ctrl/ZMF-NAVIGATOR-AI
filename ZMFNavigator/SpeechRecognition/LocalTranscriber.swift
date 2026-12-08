import Foundation
import Speech
import AVFoundation
import Observation

/// Speech-to-text that is forced to run on-device (`requiresOnDeviceRecognition`).
/// If the device/language can't do on-device recognition, it reports that instead of
/// silently sending audio to a server.
@MainActor
@Observable
final class LocalTranscriber {
    private(set) var isListening = false
    private(set) var liveText = ""
    private(set) var error: String?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    var supportsOnDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func requestAuthorization() async -> Bool {
        let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return status == .authorized && mic
    }

    /// Transcribes a file on-device (used for voice-profile transcripts).
    func transcribe(file: URL) async throws -> String {
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            throw NSError(domain: "ZMF", code: 1, userInfo: [NSLocalizedDescriptionKey: "On-device speech recognition isn't available for this language."])
        }
        let req = SFSpeechURLRecognitionRequest(url: file)
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = false
        final class Once: @unchecked Sendable { var done = false }
        let once = Once()
        return try await withCheckedThrowingContinuation { c in
            recognizer.recognitionTask(with: req) { result, error in
                if once.done { return }
                if let error { once.done = true; c.resume(throwing: error); return }
                if let result, result.isFinal { once.done = true; c.resume(returning: result.bestTranscription.formattedString) }
            }
        }
    }

    /// Push-to-talk live recognition. Call `stop()` to finish; returns final text.
    func start() throws {
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            error = "On-device speech recognition isn't available for this language."
            return
        }
        stopEngine()
        liveText = ""
        error = nil
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        request = req

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        engine.prepare()
        try engine.start()
        isListening = true
        task = recognizer.recognitionTask(with: req) { [weak self] result, err in
            let text = result?.bestTranscription.formattedString
            let message = err?.localizedDescription
            Task { @MainActor in
                if let text { self?.liveText = text }
                if let message, self?.isListening == true { self?.error = message }
            }
        }
    }

    @discardableResult
    func stop() -> String {
        stopEngine()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.allowBluetoothA2DP, .allowAirPlay])
        return liveText
    }

    private func stopEngine() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        isListening = false
    }
}
