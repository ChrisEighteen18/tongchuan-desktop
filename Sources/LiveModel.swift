import AppKit
import AVFoundation
import SwiftUI
import Translation
import UniformTypeIdentifiers

@MainActor
protocol AudioInput: AnyObject {
    func start(channels: Set<Channel>,
               onBuffer: @escaping @Sendable (Channel, AVAudioPCMBuffer) -> Void,
               onLevel: @escaping @MainActor (Channel, Double) -> Void,
               onError: @escaping @MainActor (String) -> Void) async throws
    func stop() async
}
extension AudioCapture: AudioInput {}
protocol Recognizer: AnyObject, Sendable {
    @MainActor var currentRange: ClosedRange<Double>? { get }
    @MainActor var replacingRange: ClosedRange<Double>? { get }
    @MainActor func prepare(channels: Set<Channel>, pair: Direction,
                 onText: @escaping @MainActor (Channel, String, Bool, Direction) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws
    func append(_ channel: Channel, _ buffer: AVAudioPCMBuffer)
    @MainActor func finish() async
    @MainActor func cancel() async
}
extension Recognizer {
    @MainActor var currentRange: ClosedRange<Double>? { nil }
    @MainActor var replacingRange: ClosedRange<Double>? { nil }
}
extension SpeechPipeline: Recognizer {}

struct LanguageService {
    typealias Translate = @MainActor (String) async throws -> String
    let status: (Tongue,Tongue) async -> LanguageAvailability.Status
    let installed: (Tongue,Tongue) -> Translate
    var lookupTimeout: Duration = .seconds(18)
    var requestTimeout: Duration = .seconds(5)
    static let system = Self(status:{ from,to in
        await TranslationProvider.status(from:from,to:to)
    },installed:{ from,to in
        let session = TranslationProvider.installed(from:from,to:to)
        return { text in try await session.translate(text).targetText }
    })
}

@MainActor
final class LiveModel: ObservableObject {
    typealias TitleRefiner = @MainActor (SessionRecord, Tongue) async -> String?
    enum Page { case home, history, detail, settings }
    enum Phase { case idle, checking, testing, languages, preparing, live, pausing, paused, stopping }
    @Published var page: Page = .home
    @Published private(set) var phase: Phase = .idle
    @Published var source: Source { didSet { prefs.set(source.rawValue, forKey:"input"); testResult = nil } }
    @Published var from: Tongue { didSet { prefs.set(from.rawValue, forKey:"from") } }
    @Published var to: Tongue { didSet { prefs.set(to.rawValue, forKey:"to") } }
    var isTwoWay: Bool { from != to }
    @Published var ui: Tongue { didSet { prefs.set(ui.rawValue, forKey:"ui") } }
    @Published var mode: CaptionMode { didSet { prefs.set(mode.rawValue, forKey:"caption") } }
    @Published var fontSize: Double { didSet { prefs.set(fontSize, forKey:"fontSize") } }
    @Published var opacity: Double { didSet { prefs.set(opacity, forKey:"opacity") } }
    @Published var keep: Bool { didSet { prefs.set(keep, forKey:"save") } }
    @Published var account: String?
    @Published var showAccount = false
    @Published var showEnd = false
    @Published var issue: String?
    @Published var testResult: String?
    @Published private(set) var config: TranslationSession.Configuration?
    @Published private(set) var records: [SessionRecord] = []
    @Published private(set) var current: SessionRecord?
    @Published private(set) var selected: SessionRecord?
    @Published private(set) var floating = false
    @Published private(set) var levels: [Channel:Double] = [:]
    @Published private(set) var elapsed = "00:00"
    weak var mainWindow: NSWindow?
    var idle: Bool { phase == .idle }
    var isPaused: Bool { phase == .paused || phase == .pausing }
    var testing: Bool { phase == .checking || phase == .testing }
    var canEnd: Bool { phase == .paused || phase == .live }
    var latestOriginal: String { current?.latest?.original ?? "" }
    var latestTranslation: String {
        guard let item = current?.latest else { return "" }
        return !item.ready && item.isFinal && mode == .translated ? item.original : item.translation
    }
    private let labels = Strings()
    private let prefs: UserDefaults
    private var storage: RecordStore
    private let guest: RecordStore
    private let panel = FloatingPanel()
    private let input: AudioInput
    private let makeRecognizer: () -> Recognizer
    private var speech: Recognizer?
    // Index the recognizer's original ranges. Display timestamps may have
    // been clamped to the recording clock by the time a correction arrives.
    private var recentCaptions = [Channel: [ClosedRange<Double>: UUID]]()
    private var action: Task<Void,Never>?
    private var timer: Task<Void,Never>?
    private var token = UUID()
    private var startTime: Double?
    private var savedSeconds = 0.0
    private var seen = Set<Channel>()
    private let languages: LanguageService
    private let refineTitle: TitleRefiner
    private var titleWorkers = [UUID: Task<Void, Never>]()
    private var directionsToPrepare: [Direction] = []
    private var translators: [Direction:LanguageService.Translate] = [:]
    private struct TranslationJob {
        let line: Caption
        var retry = false
    }
    private var pending: [Direction:[TranslationJob]] = [:]
    private var translationWorkers: [Direction:Task<Void,Never>] = [:]
    private var translationGeneration = UUID()
    private var savingError = false
    private var activity: NSObjectProtocol?

    init(prefs: UserDefaults = .standard, guest: RecordStore = RecordStore(),
         input: AudioInput? = nil, languages: LanguageService = .system,
         refineTitle: @escaping TitleRefiner = { await RecordTitle.refine($0, ui: $1) },
         makeRecognizer: @escaping () -> Recognizer = { SpeechPipeline() }) {
        self.prefs = prefs
        self.languages = languages
        self.refineTitle = refineTitle
        self.input = input ?? AudioCapture()
        self.makeRecognizer = makeRecognizer
        self.guest = guest
        self.storage = guest
        source = Source(rawValue:prefs.string(forKey:"input") ?? "") ?? .system
        from = Tongue(rawValue:prefs.string(forKey:"from") ?? "") ?? .en
        to = Tongue(rawValue:prefs.string(forKey:"to") ?? "") ?? .zh
        let system = Locale.preferredLanguages.first?.prefix(2) ?? "zh"
        ui = Tongue(rawValue:prefs.string(forKey:"ui") ?? "") ?? Tongue.interfaces.first { $0.short == system } ?? .en
        mode = CaptionMode(rawValue:prefs.string(forKey:"caption") ?? "") ?? .bilingual
        fontSize = min(32,max(16,prefs.object(forKey:"fontSize") as? Double ?? 24))
        opacity = min(1,max(0.45,prefs.object(forKey:"opacity") as? Double ?? 0.9))
        keep = prefs.object(forKey:"save") as? Bool ?? true
        reload()
    }
    func t(_ key:String) -> String { labels.get(key,ui) }
    func pair(_ record: SessionRecord) -> String {
        record.from == record.to ? t(record.from.label) + " · " + t("仅转写") :
            t(record.from.label) + (record.isTwoWay ? " ↔ " : " → ") + t(record.to.label)
    }
    func changeAccount(_ vault: LocalVault?) {
        guard idle else { return }
        for worker in titleWorkers.values { worker.cancel() }
        titleWorkers.removeAll()
        account = vault?.account
        storage = vault.map { RecordStore(directory:$0.directory,suffix:"sealed",seal:$0.seal,open:$0.open) } ?? guest
        selected = nil
        showAccount = false
        issue = nil
        page = .home
        reload()
    }
    private func reload() {
        do {
            let archive = try storage.read()
            records = archive.items
            if archive.skipped > 0 { issue = t("部分记录无法读取，已保留原文件。") }
        } catch { records = []; issue = t("无法读取本机记录，请检查文件访问权限。") }
    }
    func select(_ item: SessionRecord) {
        guard idle else { return }
        selected = records.first { $0.id == item.id } ?? item
        page = .detail
    }
    func saveSelected(title: String) {
        guard var new = selected else { return }
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let archived = records.contains { $0.id == new.id }
        if archived || name != new.title {
            new.title = name
            new.customTitle = true
            titleWorkers.removeValue(forKey: new.id)?.cancel()
        }
        do {
            try storage.write(new)
            selected = new
            upsert(new)
            if !archived && new.customTitle != true { requestTitle(for: new) }
        } catch { issue = t("记录保存失败，请检查磁盘空间或导出文本。") }
    }
    private func requestTitle(for record: SessionRecord) {
        let id = record.id
        let owner = account
        titleWorkers[id] = Task { [weak self, refineTitle, ui] in
            let name = await refineTitle(record, ui)
            guard let self, !Task.isCancelled, self.account == owner else { return }
            self.titleWorkers[id] = nil
            // Merge only the title. A user may have edited, bookmarked, deleted or
            // switched accounts while the local model was running.
            guard let name, !name.isEmpty, var live = self.records.first(where: { $0.id == id }),
                  live.customTitle != true, name != live.title,
                  FileManager.default.fileExists(atPath: self.storage.file(id).path) else { return }
            live.title = name
            guard (try? self.storage.write(live)) != nil else { return }
            self.upsert(live)
            if self.selected?.id == id { self.selected = live }
        }
    }
    func toggleMark(_ id: UUID) {
        if let index = current?.lines.lastIndex(where: { $0.id == id }) {
            let marked = current?.lines[index].marked == true
            current?.lines[index].marked = !marked
            checkpoint()
            return
        }
        guard var record = selected, let index = record.lines.lastIndex(where: { $0.id == id }) else { return }
        record.lines[index].marked = record.lines[index].marked != true
        if records.contains(where: { $0.id == record.id }) {
            do { try storage.write(record); upsert(record) }
            catch { issue = t("记录保存失败，请检查磁盘空间或导出文本。"); return }
        }
        selected = record
    }
    private func upsert(_ item: SessionRecord) {
        if let i = records.firstIndex(where: { $0.id == item.id }) { records[i] = item }
        else { records.insert(item,at:0) }
    }
    func deleteSelected() {
        guard let id = selected?.id else { return }
        do {
            try storage.remove(id)
            titleWorkers.removeValue(forKey: id)?.cancel()
            records.removeAll { $0.id == id }
            selected = nil
            page = .history
        } catch { issue = t("无法删除记录，请检查文件访问权限。") }
    }
    func export(_ record: SessionRecord, _ format: SessionRecord.Format, mode: CaptionMode) {
        let save = NSSavePanel()
        save.allowedContentTypes = [UTType(filenameExtension:format.rawValue) ?? .plainText]
        save.nameFieldStringValue = record.exportName(format)
        save.canCreateDirectories = true
        guard save.runModal() == .OK, let url = save.url else {return}
        do { try record.export(format,mode:mode,label:t).write(to:url,atomically:true,encoding:.utf8) }
        catch { issue = t("导出失败，请选择其他位置。") }
    }
    func testSound() {
        guard idle else { return }
        phase = .checking
        issue = nil
        testResult = nil
        seen.removeAll()
        let id = UUID()
        token = id
        action = Task {
            do {
                try await openAudio(id, pipeline:nil)
                guard token == id else { return }
                phase = .testing
                try await Task.sleep(for:.seconds(10))
                if token == id { stopTest() }
            } catch { if token == id { fail(error.localizedDescription,id) } }
        }
    }
    func stopTest() {
        guard testing else { return }
        if phase == .testing {
            let missing = source.channels.subtracting(seen)
            if missing.isEmpty { testResult = t("已检测到声音") }
            else if missing == [.mic] { testResult = t("未检测到麦克风声音，请检查输入设备。") }
            else if missing == [.system] { testResult = t("未检测到电脑声音，请检查播放音量和共享设置。") }
            else { testResult = t("未检测到全部声音，请检查设备和播放音量。") }
        }
        cancelPreparation()
    }
    func cancelPreparation() {
        guard [.checking,.testing,.preparing,.languages].contains(phase) else { return }
        token = UUID()
        action?.cancel()
        config = nil
        directionsToPrepare.removeAll()
        phase = .stopping
        let old = speech
        speech = nil
        action = Task {
            await input.stop()
            await old?.cancel()
            levels = [:]
            phase = current == nil ? .idle : .paused
            if current == nil { translators.removeAll() }
        }
    }
    private func openAudio(_ id: UUID, pipeline: Recognizer?) async throws {
        try await input.start(channels: source.channels,
            onBuffer: { channel,pcm in pipeline?.append(channel,pcm) },
            onLevel: { [weak self] channel,level in
                guard let self, self.token == id else {return}
                self.levels[channel] = level
                if level > 0.04 { self.seen.insert(channel) }
            },
            onError: { [weak self] message in self?.fail(message,id) })
    }
    func start() {
        guard idle else { return }
        selected = nil
        issue = nil
        testResult = nil
        savedSeconds = 0
        savingError = false
        translators.removeAll()
        elapsed = "00:00"
        let id = UUID()
        token = id
        if from == to {
            beginRecording(id)
            return
        }
        phase = .languages
        let forward = Direction(from:from,to:to)
        directionsToPrepare = [forward, forward.inverse]
        prepareNext(id)
    }
    private func prepareNext(_ id:UUID) {
        guard id == token, phase == .languages else {return}
        guard let pair = directionsToPrepare.first else {
            beginRecording(id)
            return
        }
        action = Task {
            let status = await ServiceDeadline.value(upTo: languages.lookupTimeout) { [languages] in
                await languages.status(pair.from, pair.to)
            }
            guard id == token, !Task.isCancelled else { return }
            guard let status else {
                fail("翻译语言包未准备好，请检查网络后重试，或选择相同语言仅转写。", id)
                return
            }
            switch status {
            case .installed: ready(pair,id)
            case .supported: config = TranslationProvider.configuration(for: pair)
            default: fail(pair.from == from ? "此语言组合暂不可用。请更换语言，或选择相同语言仅转写。" : "反向翻译暂不可用。请更换语言组合。",id)
            }
        }
    }
    func prepareTranslation(_ session: TranslationSession) async {
        guard config != nil, phase == .languages, let pair = directionsToPrepare.first, !Task.isCancelled else {return}
        let id = token
        do {
            try await session.prepareTranslation()
            guard token == id, directionsToPrepare.first == pair else {return}
            config = nil
            ready(pair,id)
        } catch {
            guard directionsToPrepare.first == pair else {return}
            fail("翻译语言包未准备好，请检查网络后重试，或选择相同语言仅转写。",id)
        }
    }
    private func ready(_ pair:Direction,_ id:UUID) {
        guard token == id, directionsToPrepare.first == pair else {return}
        translators[pair] = languages.installed(pair.from,pair.to)
        directionsToPrepare.removeFirst()
        prepareNext(id)
    }
    private func beginRecording(_ id: UUID) {
        phase = .preparing
        let pipeline = makeRecognizer()
        // Audio offsets restart on each resume. Do not include pauses or time spent
        // waiting for the speech service to finish flushing a segment.
        let pair = Direction(from: from, to: to)
        let channels = source.channels
        let base = savedSeconds
        recentCaptions.removeAll()
        speech = pipeline
        action = Task {
            do {
                try await pipeline.prepare(channels: channels, pair: pair,
                    onText: { [weak self] ch, text, final, direction in
                        guard channels.contains(ch), direction == pair || direction == pair.inverse else { return }
                        self?.received(ch, text, final, id, direction, base)
                    },
                    onError: { [weak self] error in self?.fail(error,id) })
                guard token == id else { await pipeline.cancel(); return }
                try await openAudio(id,pipeline:pipeline)
                guard token == id else {return}
                if current == nil {
                    let date = Date.now.formatted(.dateTime.month().day().hour().minute().locale(ui.speechLocale))
                    current = SessionRecord(title:t("个人同传") + " · " + date, source:source, from:from,to:to,bidirectional:isTwoWay)
                }
                startTime = ProcessInfo.processInfo.systemUptime
                activity = ProcessInfo.processInfo.beginActivity(options:.userInitiated,reason:"Live captions")
                phase = .live
                timer = Task {
                    var lastSave = now
                    while !Task.isCancelled && token == id {
                        elapsed = TimeFormat.clock(Int(now))
                        if now - lastSave >= 15 { checkpoint(); lastSave = now }
                        do {try await Task.sleep(for:.milliseconds(400))} catch {return}
                    }
                }
            } catch { if token == id { fail(error.localizedDescription,id) } }
        }
    }
    private var now: Double { savedSeconds + (startTime.map {max(0,ProcessInfo.processInfo.systemUptime - $0)} ?? 0) }
    private func fail(_ message: String, _ id: UUID) {
        guard token == id else {return}
        issue = t(message)
        if phase == .live { stop(pause:true) }
        else if phase != .pausing && phase != .stopping { cancelPreparation() }
        if floating { closeFloating() }
    }
    private func received(_ channel: Channel, _ text: String, _ final: Bool,
                          _ id: UUID, _ direction: Direction, _ base: Double) {
        guard token == id else { return }
        let clock = now
        let range = speech?.currentRange
        let start = range.map { min(clock, base + max(0, $0.lowerBound)) } ?? clock
        let end = range.map { min(clock, base + max(0, $0.upperBound)) }
        let replacing = speech?.replacingRange
        let replacingID = replacing.flatMap { recentCaptions[channel]?[$0] }
        guard replacing == nil || replacingID != nil else { return }
        guard let line = current?.ingest(text, channel: channel, final: final, at: start,
                                         direction: direction, revising: true, until: end, replacingID: replacingID) else { return }
        if final, let range {
            if let replacing { recentCaptions[channel]?.removeValue(forKey: replacing) }
            recentCaptions[channel, default: [:]][range] = line.id
            recentCaptions[channel] = recentCaptions[channel]?.filter { $0.key.upperBound > range.upperBound - 180 }
        }
        pending[direction.inverse]?.removeAll { $0.line.id == line.id }
        if !line.ready { enqueue(line) }
    }
    // One queue per direction. A slow translation of the other speaker never blocks this one.
    private func enqueue(_ line: Caption) {
        guard let direction = line.direction,let translator = translators[direction] else {return}
        let job = TranslationJob(line: line)
        if let i = pending[direction]?.firstIndex(where:{$0.line.id == line.id}) { pending[direction]?[i] = job }
        else { pending[direction,default:[]].append(job) }
        guard translationWorkers[direction] == nil else {return}
        let generation = translationGeneration
        translationWorkers[direction] = Task {
            defer { if generation == translationGeneration {translationWorkers[direction] = nil} }
            while pending[direction]?.isEmpty == false, generation == translationGeneration {
                if pending[direction]?.contains(where: { $0.line.isFinal }) != true {
                    do {try await Task.sleep(for:.milliseconds(260))} catch { return }
                }
                guard generation == translationGeneration, pending[direction]?.isEmpty == false else { return }
                // Prefer finalized text over speculative previews, including
                // finals that arrived while a partial was being debounced.
                let index = pending[direction]?.firstIndex(where: { $0.line.isFinal }) ?? 0
                guard let job = pending[direction]?.remove(at: index) else { return }
                let request = job.line
                guard stillNeedsTranslation(request) else { continue }
                let timeout = request.isFinal ? languages.requestTimeout : min(languages.requestTimeout, .seconds(2))
                let response = await ServiceDeadline.value(upTo: timeout) {
                    try await translator(request.original).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard generation == translationGeneration, !Task.isCancelled else { return }
                if let response, !response.isEmpty {
                    current?.merge(response, for:request)
                } else if request.isFinal, stillNeedsTranslation(request) {
                    if job.retry { issue = t("部分内容未能翻译，已保留原文。") }
                    else {
                        // Let other captions through before spending another
                        // service timeout on a single stalled sentence.
                        pending[direction, default: []].append(TranslationJob(line: request, retry: true))
                    }
                }
            }
        }
    }

    private func stillNeedsTranslation(_ request: Caption) -> Bool {
        guard let live = current?.lines.last(where: { $0.id == request.id }) else { return false }
        return live.direction == request.direction && !live.ready && live.original == request.original
    }

    func togglePause() {
        if phase == .live { stop(pause:true) }
        else if phase == .paused {
            issue = nil
            token = UUID()
            beginRecording(token)
        }
    }
    func requestEnd() { if canEnd {showEnd = true} }
    func end() { if canEnd {stop(pause:false)} }
    private func stop(pause:Bool) {
        showEnd = false
        phase = pause ? .pausing : .stopping
        if !pause { panel.hide(); floating = false }
        timer?.cancel()
        savedSeconds = now
        startTime = nil
        elapsed = TimeFormat.clock(Int(savedSeconds))
        current?.duration = savedSeconds
        action = Task {
            await input.stop()
            levels = [:]
            await speech?.finish()
            speech = nil
            recentCaptions.removeAll()
            token = UUID()
            let unfinished = current?.lines.filter { !$0.isFinal && !$0.ready } ?? []
            current?.finalize()
            for var line in unfinished { line.finalize(); enqueue(line) }
            if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
            // One request can already be in flight when stop is pressed.
            // Allow its retry, but never wait indefinitely for a dead service.
            let budget = min(.seconds(11), max(.seconds(5), languages.requestTimeout * 2 + .milliseconds(250)))
            let deadline = ContinuousClock.now + budget
            while !translationWorkers.isEmpty && ContinuousClock.now < deadline && !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(50))
            }
            if !translationWorkers.isEmpty { issue = t("部分内容未能翻译，已保留原文。") }
            translationGeneration = UUID()
            for task in translationWorkers.values {task.cancel()}
            translationWorkers.removeAll()
            pending.removeAll()
            if !pause, let record = current, let name = RecordTitle.suggest(record, ui: ui) {
                current?.title = name
            }
            let saved = checkpoint()
            if pause { phase = .paused; return }
            if let item = current, !item.lines.isEmpty {
                if saved { upsert(item); requestTitle(for: item) }
                selected = item
                page = .detail
            } else { issue = t("未识别到说话声，没有生成记录。"); page = .home }
            current = nil
            translators.removeAll()
            phase = .idle
        }
    }
    @discardableResult func checkpoint() -> Bool {
        guard keep, var item = current, !item.lines.isEmpty else {return false}
        item.duration = now
        do { try storage.write(item); return true }
        catch {
            if !savingError { issue = t("记录保存失败，请检查磁盘空间或导出文本。"); savingError = true }
            return false
        }
    }
    func showFloating() {
        guard canEnd else {return}
        panel.show(model:self)
        floating = true
        mainWindow?.miniaturize(nil)
    }
    func closeFloating() {
        panel.hide()
        floating = false
        NSApp.activate()
        mainWindow?.deminiaturize(nil)
        mainWindow?.makeKeyAndOrderFront(nil)
    }
}
