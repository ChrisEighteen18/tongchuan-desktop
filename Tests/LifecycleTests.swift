#if LIFECYCLE_TESTS
import AVFoundation
import Foundation
import Synchronization

// Feed only memory buffers and recognition events to LiveModel. No NSApplication,
// windows, audio devices, permission prompts, or speech/translation models.
@MainActor
private final class TestInput: AudioInput {
    var channels = Set<Channel>()
    var buffer: (@Sendable (Channel, AVAudioPCMBuffer) -> Void)?
    var level: (@MainActor (Channel, Double) -> Void)?
    var error: (@MainActor (String) -> Void)?
    var reject = false

    func start(channels: Set<Channel>,
               onBuffer: @escaping @Sendable (Channel, AVAudioPCMBuffer) -> Void,
               onLevel: @escaping @MainActor (Channel, Double) -> Void,
               onError: @escaping @MainActor (String) -> Void) async throws {
        if reject { throw CocoaError(.fileReadNoPermission) }
        self.channels = channels
        buffer = onBuffer
        level = onLevel
        error = onError
    }

    func stop() async {
        channels.removeAll()
        buffer = nil
        level = nil
        error = nil
    }
}

@MainActor
private final class TestRecognizer: Recognizer {
    var channels = Set<Channel>()
    var locales = [Channel:Locale]()
    var text: (@MainActor (Channel, String, Bool) -> Void)?
    var error: (@MainActor (String) -> Void)?
    var waitForCancellation = false
    var cancelled = false
    var finished = false
    var finalText: String?
    let received = Mutex<[Channel]>([])

    func prepare(locales: [Channel:Locale],
                 onText: @escaping @MainActor (Channel, String, Bool) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws {
        self.locales = locales
        self.channels = Set(locales.keys)
        text = onText
        error = onError
        if waitForCancellation { try await Task.sleep(for: .seconds(10)) }
    }

    nonisolated func append(_ channel: Channel, _ buffer: AVAudioPCMBuffer) {
        if buffer.frameLength > 0 { received.withLock { $0.append(channel) } }
    }

    func finish() async {
        if let finalText { text?(.mic, finalText, true) }
        finished = true
    }

    func cancel() async { cancelled = true }
}

@MainActor
private final class Fixture {
    let guest: RecordStore
    let audio = TestInput()
    let model: LiveModel
    private final class Factory {
        var recognizer: TestRecognizer?
        @MainActor func make() -> TestRecognizer {
            let new = TestRecognizer()
            recognizer = new
            return new
        }
    }
    private let factory = Factory()
    var speech: TestRecognizer? { factory.recognizer }

    init(root: URL, prefs: UserDefaults) {
        guest = RecordStore(directory: root.appendingPathComponent("Guest"))
        let factory = self.factory
        model = LiveModel(prefs: prefs, guest: guest, input: audio, makeRecognizer: { factory.make() })
        model.ui = .zh
        model.source = .both
        model.from = .en
        model.to = .en
        model.keep = true
    }
}

@main @MainActor
enum LifecycleTests {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private static func check(_ ok: Bool, _ message: String, line: Int = #line) throws {
        if !ok { throw Failure(description: "LifecycleTests.swift:\(line) \(message)") }
    }

    private static func wait(_ model: LiveModel, _ target: LiveModel.Phase, line: Int = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while model.phase != target && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(model.phase == target, "Expected \(target), got \(model.phase) / \(model.issue ?? "-")", line: line)
    }

    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("FAIL \(error)\n".utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        let suite = "test.innaio.lifecycle.\(UUID().uuidString)"
        guard let prefs = UserDefaults(suiteName: suite) else { throw Failure(description: "Defaults unavailable") }
        defer { prefs.removePersistentDomain(forName: suite) }
        let root = URL(fileURLWithPath: "/tmp/inn-lifecycle-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let test = Fixture(root: root, prefs: prefs)
        try await recording(test)
        try await accounts(test, root: root.appendingPathComponent("Accounts"))
        try await transient(test)
        try await interruptions(test)
        try await storageFailure(root: root, prefs: prefs)
        try await translation(root: root,prefs: prefs)
        try await conversation(root: root,prefs:prefs)
        print("PASS LiveModel: audio routing, pause/resume, history, encrypted accounts, no-save, cancellation, errors")
    }

    private static func translation(root: URL,prefs: UserDefaults) async throws {
        let input = TestInput()
        let speech = TestRecognizer()
        let storage = RecordStore(directory:root.appendingPathComponent("translation"))
        var started = false
        let language = LanguageService(status:{_,_ in .installed}, installed:{_,_ in
            { text in
                if text == "Error" { throw CocoaError(.fileReadUnknown) }
                started = true
                try await Task.sleep(for:.milliseconds(80))
                return "译：" + text
            }
        })
        let m = LiveModel(prefs:prefs,guest:storage,input:input,languages:language,makeRecognizer:{speech})
        m.keep = true
        m.from = .en
        m.to = .zh
        m.source = .both
        m.start()
        try await wait(m,.live)
        speech.text?(.system,"Late",false)
        for _ in 0..<100 where !started { try await Task.sleep(for:.milliseconds(10)) }
        try check(started, "Partial not submitted for translation")
        speech.text?(.system,"Latest",true)
        speech.text?(.mic,"Error",true)
        speech.text?(.mic,"After",true)
        m.end()
        try await wait(m,.idle)
        let stored = try storage.read().items.first
        try check(stored?.lines.map(\.translation) == ["译：Latest","","译：After"] && m.issue != nil,
                  "Late partial overwrote final, translation failure lost text or queue failed to drain")
        let unsupported = LanguageService(status:{_,_ in .unsupported},installed:language.installed)
        let other = LiveModel(prefs:prefs,guest:storage,input:input,languages:unsupported,makeRecognizer:{ speech })
        other.start()
        try await wait(other,.idle)
        try check(other.issue != nil && input.channels.isEmpty, "Unsupported language started recording")
        print("PASS translation queue: partial, final, failure, unsupported, stop with work in flight")
    }


    private static func conversation(root:URL,prefs:UserDefaults) async throws {
        let storage = RecordStore(directory:root.appendingPathComponent("conversations"))
        let audio = TestInput()
        var pipelines:[TestRecognizer] = []
        let languages = LanguageService(status:{_,_ in .installed}, installed:{source,target in
            { text in
                if text == "报价" { try await Task.sleep(for:.milliseconds(450)) }
                return source.short + ">" + target.short + " " + text
            }
        })
        let m = LiveModel(prefs:prefs,guest:storage,input:audio,languages:languages,makeRecognizer:{
            let pipeline = TestRecognizer()
            pipelines.append(pipeline)
            return pipeline
        })
        m.from = .zh
        m.to = .en
        m.source = .both
        m.ui = .zh
        try check(m.bidirectional && m.inputLanguage(.mic) == .en,"Two-way should be the default")
        m.start()
        try await wait(m,.live)
        let forward = Direction(from:.zh,to:.en)
        let first = pipelines[0]
        try check(first.locales == [.system:Tongue.zh.speechLocale,.mic:Tongue.en.speechLocale],
                  "Two sources used the same recognition model")
        first.text?(.system,"报价",true)
        first.text?(.mic,"Yes",true)
        for _ in 0..<30 where m.latestTranslation.isEmpty {try await Task.sleep(for:.milliseconds(5))}
        try check(m.latestTranslation == "en>zh Yes" && m.current?.lines.first?.translation == "",
                  "Slow system translation blocked an independent reply")
        let id = m.current?.id
        m.swapDirections()
        m.swapDirections()
        try await wait(m,.live)
        try check(m.reversed && m.current?.id == id && pipelines.count == 2 &&
                  pipelines[1].locales == [.system:Tongue.en.speechLocale,.mic:Tongue.zh.speechLocale],
                  "Switch did not update both recognizers or started a separate session")
        first.text?(.system,"stale",true)
        pipelines[1].text?(.mic,"你好",true)
        pipelines[1].text?(.system,"Hi",true)
        m.togglePause()
        try await wait(m,.paused)
        try check(m.current?.lines.map(\.translation) == ["zh>en 报价","en>zh Yes","zh>en 你好","en>zh Hi"],
                  "A delayed response or switched route overwrote another speaker")
        m.swapDirections()
        try check(!m.reversed && audio.channels.isEmpty, "Switch resumed a paused recording")
        m.togglePause()
        try await wait(m,.live)
        try check(pipelines.last?.locales == first.locales, "Resume ignored current languages")
        m.end()
        try await wait(m,.idle)
        let result = try storage.read().items[0]
        try check(result.isTwoWay && result.lines.map(\.direction) == [forward,forward.inverse,forward,forward.inverse]
                  && m.pair(result).contains("↔"),"Saved record lost its route")

        m.source = .mic
        m.start()
        try await wait(m,.live)
        pipelines.last?.text?(.mic,"中文",true)
        m.swapDirections()
        try await wait(m,.live)
        try check(pipelines.last?.locales == [.mic:Tongue.en.speechLocale], "Single microphone failed to reverse")
        pipelines.last?.text?(.mic,"English",true)
        m.end()
        try await wait(m,.idle)
        try check(m.selected?.lines.map(\.translation) == ["zh>en 中文","en>zh English"],"Single source lost previous turn")
        let oneWay = LanguageService(status:{source,_ in source == .zh ? .installed:.unsupported},installed:languages.installed)
        let other = LiveModel(prefs:prefs,guest:storage,input:audio,languages:oneWay,makeRecognizer:{TestRecognizer()})
        other.source = .both
        other.start()
        try await wait(other,.idle)
        try check(other.issue?.contains("反向") == true && audio.channels.isEmpty, "Missing reverse model opened audio")
        other.bidirectional = false
        other.start()
        try await wait(other,.live)
        other.swapDirections()
        try check(other.inputLanguage(.mic) == .zh && !other.reversed && other.current?.isTwoWay == false,
                  "One-way fallback did not preserve the original input language")
        other.end()
        try await wait(other,.idle)
        other.testSound()
        try await wait(other,.testing)
        audio.level?(.mic,0.5)
        other.stopTest()
        try await wait(other,.idle)
        try check(other.testResult?.contains("电脑声音") == true, "Missing system audio was not diagnosed")
        print("PASS conversation: independent recognition and translations, same-session switch, mic turns, reverse unavailable, single direction, one silent input")
    }

    private static func recording(_ test: Fixture) async throws {
        let m = test.model
        m.start()
        try await wait(m, .live)
        guard let first = test.speech, let id = m.current?.id,
              let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16) else {
            throw Failure(description: "Missing session, recognizer or PCM buffer")
        }
        try check(m.config == nil && first.locales == [.system:Tongue.en.speechLocale,.mic:Tongue.en.speechLocale] &&
                  first.channels == [.system, .mic] && first.channels == test.audio.channels,
                  "Transcription unexpectedly requested translation or missed a channel")
        m.start()
        try check(test.speech === first, "Duplicate start replaced the active recognizer")
        pcm.frameLength = 16
        test.audio.buffer?(.system, pcm)
        test.audio.buffer?(.mic, pcm)
        try check(first.received.withLock { $0 } == [.system, .mic], "PCM routed incorrectly")
        test.audio.level?(.mic, 0.6)
        try check(m.levels[.mic] == 0.6, "Missing audio level")
        first.text?(.system, "Meeting", false)
        first.text?(.mic, "We are", false)
        first.text?(.system, "Meeting starts.", true)
        try check(m.latestOriginal == "Meeting starts." && m.current?.lines.count == 2, "Wrong latest caption")
        first.finalText = "We are ready."
        let oldError = test.audio.error
        m.togglePause()
        try await wait(m, .paused)
        let saved = try test.guest.read().items
        try check(first.finished && test.audio.channels.isEmpty && m.levels.isEmpty, "Capture not drained")
        try check(saved.count == 1 && saved.first == m.current && saved.first?.id == id &&
                  saved[0].lines.map(\.original) == ["Meeting starts.", "We are ready."] &&
                  saved[0].lines.allSatisfy(\.isFinal), "Lost final callback or checkpoint at pause")
        m.togglePause()
        try await wait(m, .live)
        first.text?(.mic, "stale", true)
        oldError?("stale error")
        try check(m.phase == .live && m.issue == nil && m.current == saved.first && test.speech !== first,
                  "An outdated callback affected the resumed session")
        test.speech?.text?(.mic, "Next topic.", false)
        m.requestEnd()
        try check(m.showEnd && m.phase == .live, "End confirmation stopped capture too soon")
        m.end()
        try await wait(m, .idle)
        guard let item = m.selected else { throw Failure(description: "Missing completed session") }
        try check(!m.showEnd && m.page == .detail && m.current == nil && item.id == id && item.lines.count == 3
                  && item.lines.allSatisfy(\.isFinal) && item.duration >= saved[0].duration, "Bad session closure")
        try check(m.records == [item] && test.speech?.finished == true, "History not updated exactly once")
        m.page = .history
        m.select(item)
        m.saveSelected(title: "   会议纪要 \n")
        try check(try test.guest.read().items == m.records && m.selected?.title == "会议纪要"
                  && m.records.first?.title == "会议纪要", "Rename missing in storage or selection")
    }

    private static func accounts(_ test: Fixture, root: URL) async throws {
        let m = test.model
        let email = "fixture@example.com", password = UUID().uuidString
        let user = try LocalVault.register(account: email, password: password, root: root)
        m.changeAccount(user)
        try check(m.account == email && m.records.isEmpty && m.selected == nil, "Guest data exposed after login")
        m.start()
        try await wait(m, .live)
        m.changeAccount(nil)
        try check(m.account == email, "Account changed during capture")
        let secret = "Private meeting phrase 998"
        test.speech?.text?(.mic, secret, true)
        m.end()
        try await wait(m, .idle)
        guard let record = m.selected else { throw Failure(description: "No account history") }
        let file = user.directory.appendingPathComponent("\(record.id).sealed")
        let bytes = try Data(contentsOf: file)
        try check(bytes.range(of: Data(secret.utf8)) == nil && m.records == [record], "Record leaked plaintext")
        m.changeAccount(nil)
        try check(m.account == nil && m.selected == nil && m.records.count == 1 &&
                  m.records.first?.title == "会议纪要", "Logging out exposed account data")
        m.changeAccount(try LocalVault.login(account: email, password: password, root: root))
        try check(m.records == [record], "Reopening the account did not restore its encrypted record")
        m.select(record)
        m.deleteSelected()
        try check(m.page == .history && m.selected == nil && m.records.isEmpty
                  && !FileManager.default.fileExists(atPath: file.path), "Encrypted record not deleted")
        m.changeAccount(nil)
        guard let guest = m.records.first else { throw Failure(description: "Account deletion erased guest data") }
        m.select(guest)
        m.deleteSelected()
        try check(try test.guest.read().items.isEmpty && m.records.isEmpty, "Guest deletion not persisted")
    }

    private static func transient(_ test: Fixture) async throws {
        let m = test.model
        m.keep = false
        m.start()
        try await wait(m, .live)
        test.speech?.text?(.system, "Do not save", false)
        try check(!m.checkpoint(), "Checkpoint ignored disabled saving")
        m.togglePause()
        try await wait(m, .paused)
        m.end()
        try await wait(m, .idle)
        try check(try test.guest.read().items.isEmpty && m.records.isEmpty
                  && m.selected?.lines.first?.original == "Do not save", "Transient history saved or lost")
        m.keep = true
        m.start()
        try await wait(m, .live)
        m.end()
        try await wait(m, .idle)
        try check(m.issue != nil && m.page == .home && m.records.isEmpty, "Silence should not create a record")
    }

    private static func interruptions(_ test: Fixture) async throws {
        let m = test.model
        m.testSound()
        try await wait(m, .testing)
        test.audio.level?(.mic, 0.6)
        test.audio.level?(.system, 0.2)
        m.stopTest()
        try await wait(m, .idle)
        try check(m.testResult == "已检测到声音" && test.audio.channels.isEmpty, "Sound check did not stop")
        m.start()
        guard let preparing = test.speech else { throw Failure(description: "No recognizer to cancel") }
        preparing.waitForCancellation = true
        let deadline = ContinuousClock.now + .seconds(3)
        while preparing.text == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(preparing.text != nil && m.phase == .preparing, "No pending preparation to cancel")
        m.cancelPreparation()
        try await wait(m, .idle)
        preparing.text?(.mic, "Cancelled", true)
        try check(preparing.cancelled && m.current == nil && m.issue == nil && test.audio.channels.isEmpty,
                  "Cancelled preparation left active resources")
        test.audio.reject = true
        m.start()
        try await wait(m, .idle)
        try check(test.speech?.cancelled == true && m.issue != nil && m.current == nil,
                  "Input startup failure not reported or recognizer left running")
        test.audio.reject = false
        m.start()
        try await wait(m, .live)
        test.speech?.text?(.mic, "Keep this.", false)
        test.audio.error?("Input lost")
        try await wait(m, .paused)
        try check(m.issue == "Input lost" && test.audio.channels.isEmpty && test.speech?.finished == true,
                  "Active input failure did not pause or drain")
        test.audio.reject = true
        m.togglePause()
        try await wait(m, .paused)
        try check(m.current?.lines.first?.original == "Keep this." && m.issue != nil, "Resume failure lost text")
        test.audio.reject = false
        m.togglePause()
        try await wait(m, .live)
        test.speech?.error?("Recognition lost")
        try await wait(m, .paused)
        try check(m.issue == "Recognition lost", "Recognition failure not reported")
        m.end()
        try await wait(m, .idle)
        try check(try test.guest.read().items == m.records && m.records.count == 1 &&
                  m.records.first?.lines.first?.original == "Keep this.", "Error recovery lost history")
    }

    private static func storageFailure(root: URL, prefs: UserDefaults) async throws {
        let test = Fixture(root: root.appendingPathComponent("Blocked"), prefs: prefs)
        let m = test.model
        let file = test.guest.directory
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let marker = Data("an existing file".utf8)
        try marker.write(to: file)
        m.start()
        try await wait(m, .live)
        test.speech?.text?(.mic, "Available for export", true)
        m.end()
        try await wait(m, .idle)
        try check(m.issue != nil && m.records.isEmpty && m.page == .detail &&
                  m.selected?.lines.first?.original == "Available for export", "Failed save discarded the transcript")
        try check(try Data(contentsOf: file) == marker, "Storage failure overwrote an existing file")
    }
}
#endif
