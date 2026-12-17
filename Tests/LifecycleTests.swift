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
    var pair: Direction?
    var currentRange: ClosedRange<Double>?
    var replacingRange: ClosedRange<Double>?
    var routed: (@MainActor (Channel, String, Bool, Direction) -> Void)?
    var text: (@MainActor (Channel, String, Bool) -> Void)?
    var error: (@MainActor (String) -> Void)?
    var waitForCancellation = false
    var cancelled = false
    var finished = false
    var finalText: String?
    let received = Mutex<[Channel]>([])

    func prepare(channels: Set<Channel>, pair: Direction,
                 onText: @escaping @MainActor (Channel, String, Bool, Direction) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws {
        self.pair = pair
        self.channels = channels
        routed = onText
        text = { onText($0, $1, $2, pair) }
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
        model = LiveModel(prefs: prefs, guest: guest, input: audio, refineTitle: { _, _ in nil }, makeRecognizer: { factory.make() })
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
        try await corrections(root: root, prefs: prefs)
        try await timeouts(root: root, prefs: prefs)
        try await conversation(root: root,prefs:prefs)
        try await titles(root: root, prefs: prefs)
        print("PASS LiveModel: audio routing, pause/resume, history, encrypted accounts, no-save, cancellation, errors")
    }

    private static func translation(root: URL,prefs: UserDefaults) async throws {
        let input = TestInput()
        let speech = TestRecognizer()
        let storage = RecordStore(directory:root.appendingPathComponent("translation"))
        var started = false
        var failedOnce = false
        let language = LanguageService(status:{_,_ in .installed}, installed:{_,_ in
            { text in
                if text == "Error" { throw CocoaError(.fileReadUnknown) }
                if text == "Retry", !failedOnce { failedOnce = true; return " " }
                started = true
                try await Task.sleep(for:.milliseconds(80))
                return "译：" + text
            }
        })
        let m = LiveModel(prefs:prefs,guest:storage,input:input,languages:language,refineTitle:{_,_ in nil},makeRecognizer:{speech})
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
        speech.text?(.mic,"Retry",true)
        speech.text?(.mic,"Tail",false)
        m.end()
        try await wait(m,.idle)
        let stored = try storage.read().items.first
        try check(stored?.lines.map(\.translation) == ["译：Latest","","译：After","译：Retry","译：Tail"] && m.issue != nil,
                  "Late partial overwrote final, translation failure lost text or queue failed to drain")
        let unsupported = LanguageService(status:{_,_ in .unsupported},installed:language.installed)
        let other = LiveModel(prefs:prefs,guest:storage,input:input,languages:unsupported,refineTitle:{_,_ in nil},makeRecognizer:{ speech })
        other.start()
        try await wait(other,.idle)
        try check(other.issue != nil && input.channels.isEmpty, "Unsupported language started recording")
        print("PASS translation queue: partial, final, failure, unsupported, stop with work in flight")
    }


    private static func corrections(root: URL, prefs: UserDefaults) async throws {
        let input = TestInput()
        let speech = TestRecognizer()
        let storage = RecordStore(directory: root.appendingPathComponent("corrections"))
        var requests = [String]()
        let service = LanguageService(status: { _,_ in .installed }, installed: { _,_ in
            { text in
                requests.append(text)
                if text == "Please cancel." { try await Task.sleep(for: .milliseconds(100)) }
                if text == "Retry" && requests.filter({ $0 == text }).count == 1 { return "" }
                return "translated " + text
            }
        })
        let m = LiveModel(prefs: prefs, guest: storage, input: input, languages: service,
                          refineTitle: { _,_ in nil }, makeRecognizer: { speech })
        m.keep = true
        m.from = .en
        m.to = .zh
        m.source = .both
        m.start()
        try await wait(m, .live)
        // Simulate a burst. The wall clock clamps displayed times even
        // though the two ASR channels have identical 5.8...8.8 s ranges.
        speech.currentRange = 5.8...8.8
        speech.text?(.system, "Please cancel.", true)
        let original = m.current!.lines[0].id
        m.toggleMark(original)
        for _ in 0..<100 where requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try check(requests == ["Please cancel."], "Correction test requires an in-flight request")
        speech.text?(.mic, "Speaker", true)
        speech.currentRange = 5.82...8.78
        speech.replacingRange = 5.8...8.8
        speech.text?(.system, "Please do not cancel.", true)
        speech.replacingRange = 2...3
        speech.text?(.system, "Unknown", true)
        speech.replacingRange = nil
        speech.currentRange = nil
        speech.text?(.system, "Retry", true)
        speech.text?(.system, "Tail", true)
        m.end()
        try await wait(m, .idle)
        let lines = try storage.read().items[0].lines
        try check(lines.map(\.original) == ["Please do not cancel.", "Speaker", "Retry", "Tail"] &&
                  lines[0].id == original && lines[0].marked == true &&
                  lines.allSatisfy { $0.translation == "translated " + $0.original },
                  "A corrected final was lost, duplicated or given a stale translation")
        try check(requests.suffix(3) == ["Retry", "Tail", "Retry"] && m.issue == nil,
                  "A retry blocked the end of the conversation or left a false warning")
        print("PASS correction during translation: clipped timing, channel identity, bookmarks and tail before retry")
    }

    private static func timeouts(root: URL, prefs: UserDefaults) async throws {
        let input = TestInput()
        let speech = TestRecognizer()
        let storage = RecordStore(directory: root.appendingPathComponent("deadlines"))
        let stalled = LanguageService(status: { _, _ in
            // The service replies even if Swift has already cancelled the caller.
            await withCheckedContinuation { result in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) { result.resume(returning: .installed) }
            }
        }, installed: { _, _ in { _ in "ignored" } }, lookupTimeout: .milliseconds(30))
        let checkOnly = LiveModel(prefs: prefs, guest: storage, input: input, languages: stalled,
                                  refineTitle: { _, _ in nil }, makeRecognizer: { speech })
        checkOnly.from = .en; checkOnly.to = .zh; checkOnly.ui = .zh
        checkOnly.start()
        try await wait(checkOnly, .idle)
        try check(checkOnly.issue?.contains("语言包") == true && input.channels.isEmpty, "Stalled status opened audio")

        let consent = LanguageService(status: { _, _ in .supported }, installed: stalled.installed)
        let setup = LiveModel(prefs: prefs, guest: storage, input: input, languages: consent,
                              refineTitle: { _, _ in nil }, makeRecognizer: { speech })
        setup.start()
        for _ in 0..<100 where setup.config == nil { try await Task.sleep(for: .milliseconds(5)) }
        try check(setup.config != nil && input.channels.isEmpty, "Missing pack did not wait for download consent")
        setup.cancelPreparation()
        try await wait(setup, .idle)
        try check(setup.config == nil && setup.issue == nil, "Download cancellation retained a stale session")

        let service = LanguageService(status: { _, _ in .installed }, installed: { _, _ in
            { text in
                if text == "Slow" {
                    await withCheckedContinuation { result in
                        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { result.resume() }
                    }
                }
                return "translated " + text
            }
        }, requestTimeout: .milliseconds(40))
        let live = LiveModel(prefs: prefs, guest: storage, input: input, languages: service,
                             refineTitle: { _, _ in nil }, makeRecognizer: { speech })
        live.keep = true; live.source = .system
        live.start()
        try await wait(live, .live)
        speech.text?(.system, "Slow", true)
        speech.text?(.system, "Next", true)
        live.end()
        try await wait(live, .idle)
        try check(live.issue != nil && live.selected?.lines.map(\.translation) == ["", "translated Next"],
                  "Translation timeout blocked the next sentence or dropped the original")
        live.start()
        try await wait(live, .live)
        speech.text?(.system, "New", true)
        try await Task.sleep(for: .milliseconds(320))
        try check(checkOnly.idle && checkOnly.current == nil && live.current?.lines.count == 1 &&
                  live.latestTranslation == "translated New", "A late service result affected a new session")
        live.end()
        try await wait(live, .idle)
        print("PASS deadlines: stalled status, cancelled model setup, stalled translation and late replies")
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
        let m = LiveModel(prefs:prefs,guest:storage,input:audio,languages:languages,refineTitle:{_,_ in nil},makeRecognizer:{
            let pipeline = TestRecognizer()
            pipelines.append(pipeline)
            return pipeline
        })
        m.from = .zh
        m.to = .en
        m.source = .both
        m.ui = .zh
        try check(m.isTwoWay, "Different languages must always use both directions")
        m.start()
        try await wait(m,.live)
        let forward = Direction(from:.zh,to:.en)
        let first = pipelines[0]
        try check(first.channels == [.system, .mic] && first.pair == forward,
                  "Both sources must listen to the full language pair")
        try await Task.sleep(for: .milliseconds(70))
        first.currentRange = 0.01...0.05
        first.routed?(.system, "报价", true, forward)
        first.currentRange = nil
        first.routed?(.mic, "Yes", true, forward.inverse)
        for _ in 0..<30 where m.latestTranslation.isEmpty {try await Task.sleep(for:.milliseconds(5))}
        try check(m.latestTranslation == "en>zh Yes" && m.current?.lines.first?.translation == "",
                  "Slow system translation blocked an independent reply")
        let id = m.current?.id
        first.routed?(.mic, "You", false, forward.inverse)
        let marked = m.current!.latest!.id
        m.toggleMark(marked)
        first.routed?(.mic, "你好", true, forward)
        first.routed?(.system, "Hi", true, forward.inverse)
        first.routed?(.system, "Wrong language", true, Direction(from: .de, to: .en))
        try check(m.current?.id == id && pipelines.count == 1,
                  "Language change unexpectedly restarted the recording")
        m.togglePause()
        try await wait(m,.paused)
        try check(m.current?.lines.map(\.translation) == ["zh>en 报价","en>zh Yes","zh>en 你好","en>zh Hi"],
                  "A delayed response, provisional caption or switched route overwrote another speaker")
        try check(m.current?.lines[0].start == 0.01 && m.current?.lines[0].end == 0.05 &&
                  m.current?.lines[2].id == marked && m.current?.lines[2].marked == true,
                  "Recognition time or bookmark lost during direction correction")
        try check(audio.channels.isEmpty, "Pause did not close both channels")
        m.togglePause()
        try await wait(m,.live)
        first.text?(.system,"stale",true)
        try check(pipelines.last?.pair == first.pair, "Resume ignored current languages")
        m.end()
        try await wait(m,.idle)
        let result = try storage.read().items[0]
        try check(result.isTwoWay && result.lines.map(\.direction) == [forward,forward.inverse,forward,forward.inverse]
                  && m.pair(result).contains("↔"),"Saved record lost its route")
        m.toggleMark(marked)
        try check(try storage.read().items[0].lines[2].marked == false, "Bookmark removal not persisted")

        for source in [Source.system, .mic] {
            m.source = source
            m.start()
            try await wait(m,.live)
            let channel = source.channels.first!
            try check(pipelines.last?.channels == [channel] && pipelines.last?.pair == forward, "Wrong source")
            pipelines.last?.routed?(channel,"中文",true,forward)
            pipelines.last?.routed?(channel,"English",true,forward.inverse)
            pipelines.last?.routed?(channel,"下周见",false,forward)
            pipelines.last?.routed?(channel == .mic ? .system : .mic,"disabled",true,forward)
            m.end()
            try await wait(m,.idle)
            try check(m.selected?.lines.map(\.translation) == ["zh>en 中文","en>zh English","zh>en 下周见"],
                      "Single source lost or duplicated a turn, or failed to flush the final partial")
        }
        let oneWay = LanguageService(status:{source,_ in source == .zh ? .installed:.unsupported},installed:languages.installed)
        let other = LiveModel(prefs:prefs,guest:storage,input:audio,languages:oneWay,refineTitle:{_,_ in nil},makeRecognizer:{TestRecognizer()})
        other.source = .both
        other.start()
        try await wait(other,.idle)
        try check(other.issue?.contains("反向") == true && audio.channels.isEmpty, "Missing reverse model opened audio")
        other.testSound()
        try await wait(other,.testing)
        audio.level?(.mic,0.5)
        other.stopTest()
        try await wait(other,.idle)
        try check(other.testResult?.contains("电脑声音") == true, "Missing system audio was not diagnosed")
        print("PASS conversation: independent recognition and translations, per-source turns, corrections, reverse unavailable, bookmarks, one silent input")
    }

    private static func titles(root: URL, prefs: UserDefaults) async throws {
        let storage = RecordStore(directory: root.appendingPathComponent("Titles"))
        let input = TestInput()
        let speech = TestRecognizer()
        var respond: CheckedContinuation<String?, Never>?
        let m = LiveModel(prefs: prefs, guest: storage, input: input, refineTitle: { _, _ in
            await withCheckedContinuation { respond = $0 }
        }, makeRecognizer: { speech })
        m.from = .en; m.to = .en; m.source = .mic; m.keep = true
        func record() async throws {
            respond = nil
            m.start()
            try await wait(m, .live)
            speech.text?(.mic, "Discuss the schedule for next quarter", true)
            m.end()
            try await wait(m, .idle)
            for _ in 0..<100 where respond == nil { try await Task.sleep(for: .milliseconds(5)) }
            try check(respond != nil && m.selected?.title.isEmpty == false, "No immediate title or local refinement")
        }
        func finish() async throws {
            respond?.resume(returning: "下季度计划")
            respond = nil
            try await Task.sleep(for: .milliseconds(40))
        }
        try await record()
        m.toggleMark(m.selected!.lines[0].id)
        try await finish()
        try check(try storage.read().items.first?.title == "下季度计划" && m.selected?.lines[0].marked == true,
                  "Generated title did not preserve bookmarks")
        try await record()
        let custom = String(repeating: "我的标题：\n", count: 50) + "结尾"
        m.saveSelected(title: custom)
        try await finish()
        try check(try storage.read().items.first?.title == custom && m.selected?.customTitle == true,
                  "Manual title overwritten or truncated")
        try await record()
        m.deleteSelected()
        try await finish()
        try check(try storage.read().items.count == 2, "Late generated title recreated a deleted record")
        try await record()
        let previous = m.selected!.title
        m.changeAccount(nil)
        try await finish()
        try check(try storage.read().items.first?.title == previous, "Late title update crossed account reload")
        print("PASS titles: non-blocking suggestion, manual multiline title, marks, deletion, account reload")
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
        try check(m.config == nil && first.pair == Direction(from:.en, to:.en) &&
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
        m.toggleMark(m.selected!.lines[0].id)
        try check(try test.guest.read().items.isEmpty && m.selected?.lines[0].marked == true,
                  "Bookmarking a transient record wrote it to disk")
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
