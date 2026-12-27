import AVFoundation
import Speech

/// Text out of a recording, with the system's on-device model. Nothing
/// leaves the Mac and no permission is asked for: the microphone is not used.
@available(macOS 26, *)
enum AudioTranscriber {
    enum Step: Equatable { case downloading(Double), listening(Double) }

    static var languages: [Locale] {
        get async {
            guard SpeechTranscriber.isAvailable else { return [] }
            return await SpeechTranscriber.supportedLocales
        }
    }

    static func text(of url: URL, language: String, onStep: @escaping @Sendable (Step) -> Void) async throws -> String {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else {
            throw AISourceError("這台 Mac 無法把這種語言的錄音轉成文字。")
        }
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else {
            throw AISourceError("無法讀取「\(url.lastPathComponent)」。請使用 m4a、mp3 或 wav 錄音。")
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        try await install(transcriber, onStep)

        let seconds = Double(file.length) / file.processingFormat.sampleRate
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        return try await withTaskCancellationHandler {
            onStep(.listening(0))
            async let lines = {
                var lines: [String] = []
                for try await result in transcriber.results where result.isFinal {
                    let line = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty { lines.append(line) }
                    onStep(.listening(min(result.range.end.seconds / seconds, 1)))
                }
                return lines
            }()
            do {
                if let end = try await analyzer.analyzeSequence(from: file) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
            } catch {
                // Ends `lines` too, which would wait for ever.
                await analyzer.cancelAndFinishNow()
                try Task.checkCancellation()
                throw AISourceError("無法把「\(url.lastPathComponent)」轉成文字：\(error.localizedDescription)")
            }
            let text = try await lines.joined(separator: "\n")
            try Task.checkCancellation()
            guard !text.isEmpty else { throw AISourceError("「\(url.lastPathComponent)」裡沒有聽到說話的聲音。") }
            return text
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// The system fetches the language once and shares it between apps.
    private static func install(_ transcriber: SpeechTranscriber, _ onStep: @escaping @Sendable (Step) -> Void) async throws {
        do {
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else { return }
            onStep(.downloading(0))
            let watch = Task {
                while !Task.isCancelled {
                    onStep(.downloading(request.progress.fractionCompleted))
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            defer { watch.cancel() }
            try await request.downloadAndInstall()
        } catch {
            try Task.checkCancellation()
            throw AISourceError("無法下載這種語言的語音模型。請確認網路連線後再試一次。\n\(error.localizedDescription)")
        }
    }
}
