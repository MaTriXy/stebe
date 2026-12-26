@preconcurrency import AVFAudio
import Foundation
@preconcurrency import Speech

// Live OS-backed service adapters wired exclusively via `provide live`.

public struct LiveClock: Clock {
    public init() {}

    public func nowIso() -> String {
        Date.now.ISO8601Format()
    }

    public func sleepOneSecond() async -> Bool {
        do {
            try await ContinuousClock().sleep(for: .seconds(1))
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}

public struct FilePersistence: Persistence {
    public let url: URL?

    public init(url: URL? = FilePersistence.defaultPersistenceURL()) {
        self.url = url
    }

    public static func defaultPersistenceURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let bundleId = Bundle.main.bundleIdentifier ?? "dev.stebe.sample.SyncUps"
        return base.appendingPathComponent(bundleId, isDirectory: true).appendingPathComponent("syncups.json")
    }

    public func loadSyncUps() throws -> [SyncUp]? {
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([SyncUp].self, from: data)
    }

    public func saveSyncUps(items: [SyncUp]) throws {
        guard let url else { return }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(items)
        try data.write(to: url, options: .atomic)
    }
}

public struct LiveSystemSettings: SystemSettings {
    public init() {}

    public func openAppSettings() {
        StebeSystemCapabilities.openAppSettings()
    }
}

public struct LiveSpeechRecognizer: SpeechRecognizer {
    public init() {}

    private static func mapStatus(_ status: SFSpeechRecognizerAuthorizationStatus) -> SpeechAuthStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .unspecified
        }
    }

    public func authorizationStatus() -> SpeechAuthStatus {
        Self.mapStatus(SFSpeechRecognizer.authorizationStatus())
    }

    public func requestAuthorization() async -> SpeechAuthStatus {
        let speechStatus: SpeechAuthStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: Self.mapStatus(status))
            }
        }
        guard speechStatus == .authorized else { return speechStatus }
        let micGranted = await AVAudioApplication.requestRecordPermission()
        return micGranted ? .authorized : .denied
    }

    private final class ActiveCapture: @unchecked Sendable {
        let engine: AVAudioEngine
        let request: SFSpeechAudioBufferRecognitionRequest
        let task: SFSpeechRecognitionTask

        init(
            engine: AVAudioEngine,
            request: SFSpeechAudioBufferRecognitionRequest,
            task: SFSpeechRecognitionTask
        ) {
            self.engine = engine
            self.request = request
            self.task = task
        }

        func stop() {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            request.endAudio()
            task.cancel()
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
    }

    public func startTranscription() async -> AsyncThrowingStream<String, Error> {
        guard !Task.isCancelled else {
            return AsyncThrowingStream { $0.finish() }
        }
        return AsyncThrowingStream { continuation in
            let audioEngine = AVAudioEngine()
            guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
                continuation.finish(throwing: CocoaError(.featureUnsupported))
                return
            }
            #if os(iOS)
            do {
                let audioSession = AVAudioSession.sharedInstance()
                try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                continuation.finish(throwing: error)
                return
            }
            #endif
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let result {
                    continuation.yield(result.bestTranscription.formattedString)
                    if result.isFinal {
                        continuation.finish()
                    }
                } else if let error {
                    continuation.finish(throwing: error)
                }
            }
            let capture = ActiveCapture(engine: audioEngine, request: request, task: task)
            continuation.onTermination = { _ in
                capture.stop()
            }
            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                capture.request.append(buffer)
            }
            audioEngine.prepare()
            do {
                try audioEngine.start()
            } catch {
                capture.stop()
                continuation.finish(throwing: error)
            }
        }
    }
}

public final class LiveSoundPlayer: SoundPlayer, @unchecked Sendable {
    private let lock = NSLock()
    private var player: AVAudioPlayer?

    public init() {}

    public func load(fileName: String) {
        let prepared = makeAudioPlayer(fileName: fileName)
        prepared?.prepareToPlay()
        lock.lock()
        player = prepared
        lock.unlock()
    }

    public func play() {
        lock.lock()
        if player == nil {
            player = makeAudioPlayer(fileName: "ding.wav")
        }
        let active = player
        lock.unlock()
        active?.currentTime = 0
        active?.play()
    }

    private func makeAudioPlayer(fileName: String) -> AVAudioPlayer? {
        if let url = Bundle.main.url(forResource: fileName, withExtension: nil),
           let bundled = try? AVAudioPlayer(contentsOf: url) {
            return bundled
        }
        return try? AVAudioPlayer(data: Self.synthesizedChimeWavData())
    }

    private static func synthesizedChimeWavData() -> Data {
        let sampleRate: UInt32 = 44100
        let sampleCount = Int(Double(sampleRate) * 0.22)
        let dataBytes = UInt32(sampleCount * 2)
        var data = Data()
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // RIFF
        var riffSize = (36 + dataBytes).littleEndian
        data.append(Data(bytes: &riffSize, count: 4))
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // WAVE
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // fmt
        var fmtSize = UInt32(16).littleEndian
        data.append(Data(bytes: &fmtSize, count: 4))
        var pcm = UInt16(1).littleEndian
        var channels = UInt16(1).littleEndian
        var rate = sampleRate.littleEndian
        var byteRate = (sampleRate * 2).littleEndian
        var blockAlign = UInt16(2).littleEndian
        var bitsPerSample = UInt16(16).littleEndian
        data.append(Data(bytes: &pcm, count: 2))
        data.append(Data(bytes: &channels, count: 2))
        data.append(Data(bytes: &rate, count: 4))
        data.append(Data(bytes: &byteRate, count: 4))
        data.append(Data(bytes: &blockAlign, count: 2))
        data.append(Data(bytes: &bitsPerSample, count: 2))
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // data
        var subSize = dataBytes.littleEndian
        data.append(Data(bytes: &subSize, count: 4))
        for i in 0..<sampleCount {
            let t = Double(i) / Double(sampleRate)
            let envelope = exp(-14.0 * t)
            let wave = sin(2.0 * .pi * 880.0 * t) * 0.35 * envelope
            var sample = Int16(max(-1.0, min(1.0, wave)) * Double(Int16.max)).littleEndian
            data.append(Data(bytes: &sample, count: 2))
        }
        return data
    }
}
