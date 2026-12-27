import AVFoundation
import Speech
import SwiftUI

/// Speech into the text field. It never sends anything by itself.
@MainActor
final class Dictation: ObservableObject {
    enum Problem { case notAllowed, failed }

    /// Not every language has speech recognition.
    static let isPossible = SFSpeechRecognizer() != nil

    @Published private(set) var isListening = false
    @Published var problem: Problem?
    /// What the field held after the last words came in. Anything else means the person typed or sent.
    private(set) var written = ""
    private let engine = AVAudioEngine()
    private var ear: Ear?
    /// Goes up with every start and every hard end. Words of an earlier round are not taken any more.
    private var round = 0

    /// One recogniser at work.
    fileprivate struct Ear: Sendable {
        let heard: AsyncThrowingStream<DictatedText.Heard, any Error>
        let take: @Sendable (AVAudioPCMBuffer) -> Void
        /// No more sound; the last words still arrive.
        let finish: @Sendable () -> Void
        let cancel: @Sendable () -> Void
    }

    /// New words go below what `draft` holds.
    func start(in draft: Binding<String>, language: Locale) async {
        guard !isListening else { return }
        cancel()
        let mine = round
        isListening = true
        guard await Self.isAllowed() else {
            isListening = false
            problem = .notAllowed
            return
        }
        // Stopped again while iOS was asking.
        guard isListening, mine == round else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true)
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            let ear = if let new = try? await Self.analyzer(language, from: format) { new } else { try Self.recognizer(language) }
            guard isListening, mine == round else { return ear.cancel() }
            self.ear = ear
            try Self.record(engine, format, into: ear.take)
            written = draft.wrappedValue
            var text = DictatedText(after: written)
            Task {
                // An error after some words, such as a long silence, only ends the listening. The words stay.
                var hasHeard = false, hasFailed = false
                do {
                    for try await heard in ear.heard {
                        guard mine == round else { return }
                        // Typed or sent in the same moment: the person's text wins.
                        guard draft.wrappedValue == written else { return cancel() }
                        hasHeard = true
                        text.hear(heard)
                        written = text.text
                        if draft.wrappedValue != written { draft.wrappedValue = written }
                    }
                } catch { hasFailed = true }
                guard mine == round else { return }
                if hasFailed, !hasHeard, isListening { problem = .failed }
                cancel()
            }
        } catch {
            guard mine == round else { return }
            cancel()
            problem = .failed
        }
    }

    /// Ends the recording. Words that were said already may still come in for a moment.
    func stop() {
        guard isListening else { return }
        silence()
        ear?.finish()
        let mine = round
        Task {
            try? await Task.sleep(for: .seconds(3))
            if mine == round { cancel() }
        }
    }

    /// Ends everything at once. What is in the field stays.
    func cancel() {
        round += 1
        silence()
        ear?.cancel()
        ear = nil
    }

    private func silence() {
        guard isListening else { return }
        isListening = false
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // iOS calls back on its own threads, so nothing below may belong to the main actor.

    private nonisolated static func isAllowed() async -> Bool {
        let speech = await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) } }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private nonisolated static func record(_ engine: AVAudioEngine, _ format: AVAudioFormat, into take: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in take(buffer) }
        engine.prepare()
        try engine.start()
    }

    /// Apple's newer recogniser, always on the device. It marks what is final, so pauses are no problem.
    /// nil without this language's model. iOS then fetches it in the background, for the next time.
    private nonisolated static func analyzer(_ language: Locale, from source: AVAudioFormat) async throws -> Ear? {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language) else { return nil }
        let transcriber = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                               reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        if let missing = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            Task { try? await missing.downloadAndInstall() }
            return nil
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              let converter = AVAudioConverter(from: source, to: format) else { return nil }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (sound, input) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: sound)
        let heard = AsyncThrowingStream<DictatedText.Heard, any Error> { out in
            let reading = Task {
                do {
                    for try await result in transcriber.results { out.yield(.part(String(result.text.characters), isFinal: result.isFinal)) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in reading.cancel() }
        }
        // Only the audio thread uses these two, one buffer after the other.
        let change = converter, to = format
        return Ear(heard: heard, take: { buffer in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / buffer.format.sampleRate) + 64
            guard let ready = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
            nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
            change.convert(to: ready, error: nil) { _, status in
                defer { next = nil }
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            if ready.frameLength > 0 { input.yield(AnalyzerInput(buffer: ready)) }
        }, finish: {
            input.finish()
            Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
        }, cancel: {
            input.finish()
            Task { await analyzer.cancelAndFinishNow() }
        })
    }

    /// The older recogniser, for a language the newer one lacks or has not loaded yet.
    private nonisolated static func recognizer(_ language: Locale) throws -> Ear {
        guard let recognizer = SFSpeechRecognizer(locale: language) ?? SFSpeechRecognizer(), recognizer.isAvailable else { throw CocoaError(.featureUnsupported) }
        // `append` and `endAudio` may be called from any thread.
        nonisolated(unsafe) let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        // Where iOS can do it on the device, the voice does not leave it.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let (heard, out) = AsyncThrowingStream<DictatedText.Heard, any Error>.makeStream()
        nonisolated(unsafe) let task = recognizer.recognitionTask(with: request) { result, error in
            if let result { out.yield(.soFar(result.bestTranscription.formattedString, endsPart: result.speechRecognitionMetadata != nil || result.isFinal)) }
            if let error { out.finish(throwing: error) } else if result?.isFinal == true { out.finish() }
        }
        return Ear(heard: heard, take: { request.append($0) }, finish: { request.endAudio() }, cancel: {
            request.endAudio()
            task.cancel()
            out.finish()
        })
    }
}

/// Starts and ends dictation into a chat's draft. A long press offers the person's other languages.
struct DictateButton: View {
    @ObservedObject var chat: ChatModel
    @StateObject private var dictation = Dictation()
    @AppStorage(Preference.dictation) private var chosen = ""
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    private static let languages = Locale.preferredLanguages.filter { SFSpeechRecognizer(locale: Locale(identifier: $0)) != nil }
    private var language: String { Self.languages.contains(chosen) ? chosen : Self.languages.first ?? Locale.current.identifier }

    private func listen() { Task { await dictation.start(in: $chat.draft, language: Locale(identifier: language)) } }

    var body: some View {
        Button {
            if dictation.isListening { dictation.stop() } else { listen() }
        } label: { Icon("mic", 18).foregroundStyle(dictation.isListening ? theme.accent : theme.mutedOnGlass) }
            .buttonStyle(IconButton())
            .accessibilityLabel(dictation.isListening ? "Stop dictating" : "Dictate")
            .contextMenu {
                if Self.languages.count > 1 {
                    ForEach(Self.languages, id: \.self) { id in
                        Button {
                            dictation.cancel()
                            chosen = id
                            listen()
                        } label: {
                            let name = Text(verbatim: Locale.current.localizedString(forIdentifier: id) ?? id)
                            if id == language { Label { name } icon: { Image(systemName: "checkmark") } } else { name }
                        }
                    }
                }
            }
            .onChange(of: chat.draft) { if chat.draft != dictation.written { dictation.cancel() } }
            .onChange(of: phase) { if phase == .background { dictation.stop() } }
            .onDisappear { dictation.cancel() }
            .alert(dictation.problem == .notAllowed ? "Dictation isn't allowed" : "Dictation didn't start",
                   isPresented: Binding { dictation.problem != nil } set: { if !$0 { dictation.problem = nil } }) {
                if dictation.problem == .notAllowed, let settings = URL(string: UIApplication.openSettingsURLString) { Button("Open Settings") { openURL(settings) } }
                Button("OK", role: .cancel) {}
            } message: {
                Text(dictation.problem == .notAllowed ? "Allow the microphone and speech recognition for MyCrew in Settings." : "Please try again in a moment.")
            }
    }
}
