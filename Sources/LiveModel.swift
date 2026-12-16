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
    @MainActor func prepare(locales: [Channel:Locale],
                 onText: @escaping @MainActor (Channel, String, Bool) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws
    func append(_ channel: Channel, _ buffer: AVAudioPCMBuffer)
    @MainActor func finish() async
    @MainActor func cancel() async
}
extension SpeechPipeline: Recognizer {}

struct LanguageService {
    typealias Translate = @MainActor (String) async throws -> String
    let status: (Tongue,Tongue) async -> LanguageAvailability.Status
    let installed: (Tongue,Tongue) -> Translate
    static let system = Self(status:{ from,to in
        await LanguageAvailability().status(from:from.translationLanguage,to:to.translationLanguage)
    },installed:{ from,to in
        let session = TranslationSession(installedSource:from.translationLanguage,target:to.translationLanguage)
        return { text in try await session.translate(text).targetText }
    })
}

@MainActor
final class LiveModel: ObservableObject {
    enum Page { case home, history, detail, settings }
    enum Phase { case idle, checking, testing, languages, preparing, live, pausing, paused, switching, stopping }
    @Published var page: Page = .home
    @Published private(set) var phase: Phase = .idle
    @Published var source: Source { didSet { prefs.set(source.rawValue, forKey:"input"); testResult = nil } }
    @Published var from: Tongue { didSet { prefs.set(from.rawValue, forKey:"from") } }
    @Published var to: Tongue { didSet { prefs.set(to.rawValue, forKey:"to") } }
    @Published var bidirectional: Bool { didSet { prefs.set(bidirectional, forKey:"bidirectional") } }
    @Published private(set) var reversed = false
    var isTwoWay: Bool { bidirectional && from != to }
    // Two inputs have opposite roles. With one input the same speaker button controls both turns.
    private func route(_ ch: Channel) -> Direction {
        let pair = Direction(from:from,to:to)
        let second = source == .both && ch == .mic
        return isTwoWay && (second != reversed) ? pair.inverse : pair
    }
    func inputLanguage(_ ch: Channel) -> Tongue { route(ch).from }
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
    private var action: Task<Void,Never>?
    private var timer: Task<Void,Never>?
    private var token = UUID()
    private var startTime: Double?
    private var savedSeconds = 0.0
    private var seen = Set<Channel>()
    private let languages: LanguageService
    private var directionsToPrepare: [Direction] = []
    private var translators: [Direction:LanguageService.Translate] = [:]
    private var pending: [Direction:[Caption]] = [:]
    private var translationWorkers: [Direction:Task<Void,Never>] = [:]
    private var translationGeneration = UUID()
    private var savingError = false
    private var activity: NSObjectProtocol?

    init(prefs: UserDefaults = .standard, guest: RecordStore = RecordStore(),
         input: AudioInput? = nil, languages: LanguageService = .system,
         makeRecognizer: @escaping () -> Recognizer = { SpeechPipeline() }) {
        self.prefs = prefs
        self.languages = languages
        self.input = input ?? AudioCapture()
        self.makeRecognizer = makeRecognizer
        self.guest = guest
        self.storage = guest
        source = Source(rawValue:prefs.string(forKey:"input") ?? "") ?? .system
        from = Tongue(rawValue:prefs.string(forKey:"from") ?? "") ?? .en
        to = Tongue(rawValue:prefs.string(forKey:"to") ?? "") ?? .zh
        bidirectional = prefs.object(forKey:"bidirectional") as? Bool ?? true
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
        selected = item
        page = .detail
    }
    func saveSelected(title: String) {
        guard var new = selected else { return }
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        if !name.isEmpty { new.title = String(name.prefix(120)) }
        do { try storage.write(new); selected = new; upsert(new) }
        catch { issue = t("记录保存失败，请检查磁盘空间或导出文本。") }
    }
    private func upsert(_ item: SessionRecord) {
        if let i = records.firstIndex(where: { $0.id == item.id }) { records[i] = item }
        else { records.insert(item,at:0) }
    }
    func deleteSelected() {
        guard let id = selected?.id else { return }
        do {
            try storage.remove(id)
            records.removeAll { $0.id == id }
            selected = nil
            page = .history
        } catch { issue = t("无法删除记录，请检查文件访问权限。") }
    }
    func export(_ record: SessionRecord, _ format: SessionRecord.Format, mode: CaptionMode) {
        let save = NSSavePanel()
        save.allowedContentTypes = [UTType(filenameExtension:format.rawValue) ?? .plainText]
        save.nameFieldStringValue = record.title.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-") + "." + format.rawValue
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
        reversed = false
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
        directionsToPrepare = isTwoWay ? [forward,forward.inverse] : [forward]
        prepareNext(id)
    }
    private func prepareNext(_ id:UUID) {
        guard id == token, phase == .languages else {return}
        guard let pair = directionsToPrepare.first else {
            beginRecording(id)
            return
        }
        action = Task {
            let timeout = Task {
                do { try await Task.sleep(for:.seconds(18)) } catch { return }
                if token == id && phase == .languages && config == nil && directionsToPrepare.first == pair {
                    fail("翻译语言包未准备好，请检查网络后重试，或选择相同语言仅转写。",id)
                }
            }
            let status = await languages.status(pair.from,pair.to)
            timeout.cancel()
            guard id == token else {return}
            switch status {
            case .installed: ready(pair,id)
            case .supported: config = .init(source:pair.from.translationLanguage,target:pair.to.translationLanguage)
            default: fail(pair.from == from ? "此语言组合暂不可用。请更换语言，或选择相同语言仅转写。" : "反向翻译暂不可用。请关闭双向互译或更换语言。",id)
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
        // Freeze the mapping for this recognizer so a late final cannot change direction.
        let routes = Dictionary(uniqueKeysWithValues:source.channels.map { ($0,route($0)) })
        speech = pipeline
        action = Task {
            do {
                try await pipeline.prepare(locales:routes.mapValues { $0.from.speechLocale },
                    onText: { [weak self] ch,text,final in
                        if let direction = routes[ch] {self?.received(ch,text,final,id,direction)}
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
    private func received(_ channel:Channel,_ text:String,_ final:Bool,_ id:UUID,_ direction:Direction) {
        guard token == id else {return}
        let time = now
        if let line = current?.ingest(text,channel:channel,final:final,at:time,direction:direction), !line.ready { enqueue(line) }
    }
    // One queue per direction. A slow translation of the other speaker never blocks this one.
    private func enqueue(_ line: Caption) {
        guard let direction = line.direction,let translator = translators[direction] else {return}
        if let i = pending[direction]?.firstIndex(where:{$0.id == line.id}) { pending[direction]?[i] = line }
        else { pending[direction,default:[]].append(line) }
        guard translationWorkers[direction] == nil else {return}
        let generation = translationGeneration
        translationWorkers[direction] = Task {
            defer { if generation == translationGeneration {translationWorkers[direction] = nil} }
            while let head = pending[direction]?.first, generation == translationGeneration {
                if !head.isFinal {
                    do {try await Task.sleep(for:.milliseconds(260))} catch { return }
                }
                guard generation == translationGeneration, let request = pending[direction]?.first else {return}
                pending[direction]?.removeFirst()
                do {
                    let response = try await translator(request.original)
                    guard generation == translationGeneration else {return}
                    current?.merge(response,for:request)
                } catch {
                    if generation == translationGeneration, request.isFinal {
                        issue = t("部分内容未能翻译，已保留原文。")
                    }
                }
            }
        }
    }
    func swapDirections() {
        guard isTwoWay, canEnd, !showEnd else {return}
        if phase == .paused {reversed.toggle()}
        else {stop(pause:true,swap:true)}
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
    private func stop(pause:Bool,swap:Bool = false) {
        showEnd = false
        phase = swap ? .switching : (pause ? .pausing : .stopping)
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
            token = UUID()
            current?.finalize()
            if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
            if swap {
                // Keep both translation queues alive until the old speaker's last line arrives.
                checkpoint()
                reversed.toggle()
                beginRecording(token)
                return
            }
            for _ in 0..<50 where !translationWorkers.isEmpty { try? await Task.sleep(for:.milliseconds(100)) }
            if !translationWorkers.isEmpty { issue = t("部分内容未能翻译，已保留原文。") }
            translationGeneration = UUID()
            for task in translationWorkers.values {task.cancel()}
            translationWorkers.removeAll()
            pending.removeAll()
            let saved = checkpoint()
            if pause { phase = .paused; return }
            if let item = current, !item.lines.isEmpty {
                if saved { upsert(item) }
                selected = item
                page = .detail
            } else { issue = t("未识别到说话声，没有生成记录。"); page = .home }
            current = nil
            translators.removeAll()
            reversed = false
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
