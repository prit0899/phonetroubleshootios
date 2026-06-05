//
//  SpeechRecognizer.swift
//  phoneTroubleshoot
//
//  Created by prit on 15/05/26.
//

import Foundation
import Speech
import AVFoundation
import Combine

enum SpeechError: LocalizedError {
    case notAuthorized
    case recognizerUnavailable
    case audioEngineError

    var errorDescription: String? {
        switch self {
        case .notAuthorized:        return "Microphone access denied. Enable in Settings."
        case .recognizerUnavailable: return "Speech recognition unavailable."
        case .audioEngineError:     return "Audio engine failed to start."
        }
    }
}

@MainActor
final class SpeechRecognizer: ObservableObject {

    @Published var transcript: String = ""
    @Published var isRecording: Bool = false
    @Published var error: String?

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()

    init() {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    func requestPermission() async -> Bool {
        let speechStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speechStatus == .authorized else { return false }

        if #available(iOS 17.0, *) {
            let micStatus = await AVAudioApplication.requestRecordPermission()
            return micStatus
        } else {
            // Fallback for iOS 16 and earlier
            let micStatus = await withCheckedContinuation { cont in
                AVAudioSession.sharedInstance().requestRecordPermission { authorized in
                    cont.resume(returning: authorized)
                }
            }
            return micStatus
        }
    }

    func startRecording() async throws {
        guard let recognizer, recognizer.isAvailable else {
            throw SpeechError.recognizerUnavailable
        }

        // Ignore a second start request while a session is already live.
        guard !isRecording else { return }

        let authorized = await requestPermission()
        guard authorized else { throw SpeechError.notAuthorized }

        transcript = ""
        request = SFSpeechAudioBufferRecognitionRequest()
        guard let request else { return }
        request.shouldReportPartialResults = true

        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        // Remove any stale tap before installing a fresh one (installing twice crashes).
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.request?.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                Task { @MainActor in
                    self.transcript = result.bestTranscription.formattedString
                }
            }
            if error != nil || result?.isFinal == true {
                Task { @MainActor in self.stopRecording() }
            }
        }

        isRecording = true
    }

    func stopRecording() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false

        try? AVAudioSession.sharedInstance().setActive(false)
    }
}
