import AVFoundation
import CoreMedia
import Foundation
import Speech

private struct RecognitionError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
    static let invalidFormat = Self("无法转换当前音频格式。请切换输入设备后重新开始。")
    static let resources = Self("系统暂时无法启动语音识别。请关闭占用大量内存的应用，或只选一个声音来源后重试。")
}

/// One converter per input. Called on that source's serial queue with owned PCM buffers.
final class SpeechPCMConverter {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(target: AVAudioFormat) { self.target = target }

    private final class Feed: @unchecked Sendable {
        var next: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer?) { next = buffer }
    }

    func convert(_ input: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
        guard input.frameLength > 0 else { return nil }
        let format = input.format
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecognitionError.invalidFormat }
        if format == target {
            converter = nil
            return input
        }
        if converter?.inputFormat != format {
            converter = AVAudioConverter(from: format, to: target)
            converter?.primeMethod = .none
            if target.channelCount == 1 && format.channelCount > 1 { converter?.downmix = true }
        }
        guard let converter else { throw RecognitionError.invalidFormat }
        let count = ceil(Double(input.frameLength) * target.sampleRate / format.sampleRate)
        guard count > 0, count < Double(UInt32.max) - 32 else { throw RecognitionError.invalidFormat }
        return try read(converter, input: input, capacity: AVAudioFrameCount(count) + 32)
    }

    func flush() throws -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        defer { self.converter = nil }
        return try read(converter, input: nil, capacity: 1024)
    }

    private func read(_ converter: AVAudioConverter, input: AVAudioPCMBuffer?,
                      capacity: AVAudioFrameCount) throws -> AVAudioPCMBuffer? {
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw RecognitionError.invalidFormat
        }
        let feed = Feed(input)
        let finishing = input == nil
        var error: NSError?
        let state = converter.convert(to: output, error: &error) { _, status in
            guard let buffer = feed.next else {
                status.pointee = finishing ? .endOfStream : .noDataNow
                return nil
            }
            feed.next = nil
            status.pointee = .haveData
            return buffer
        }
        guard state != .error, error == nil else { throw RecognitionError.invalidFormat }
        return output.frameLength > 0 ? output : nil
    }
}

/// Volatile updates replace the visible line. Audio time, rather than text, identifies
/// committed results so saying the same sentence twice produces two history entries.
struct SpeechResultFilter {
    private var committedUntil = CMTime.negativeInfinity
    private var partial = ""
    mutating func accept(text: String, end: CMTime, final: Bool) -> Bool {
        if end.isNumeric && CMTimeCompare(end, committedUntil) <= 0 { return false }
        if final {
            if end.isNumeric { committedUntil = end }
            defer { partial = "" }
            return !text.isEmpty || !partial.isEmpty
        }
        // Empty interim hypotheses must not erase the information that a line
        // is still open. An empty final event still closes the displayed line.
        guard !text.isEmpty, partial != text else { return false }
        partial = text
        return true
    }
}

private protocol TextResult: SpeechModuleResult {
    var text: AttributedString { get }
}
extension SpeechTranscriber.Result: TextResult {}
extension DictationTranscriber.Result: TextResult {}

/// Select models before requesting any download. Each channel gets its own
/// module and analyzer, even when both share the same recognition assets.
struct SpeechRoutes {
    let channels: [(channel: Channel, locale: Locale)]
    let languages: [Locale]

    init(_ locales: [Channel: Locale]) throws {
        guard !locales.isEmpty else { throw RecognitionError("请选择至少一个声音来源。") }
        channels = Channel.allCases.compactMap { channel in
            locales[channel].map { (channel, $0) }
        }
        var seen = Set<Locale>()
        languages = channels.map(\.locale).filter { seen.insert($0).inserted }
    }

    /// Reserved locales may be returned with different script/region variants.
    /// Never release either conversation language to make room for the other.
    func idleReservation(in reserved: [Locale]) -> Locale? {
        reserved.first { candidate in
            !languages.contains {
                candidate.language.languageCode == $0.language.languageCode
            }
        }
    }
}

private enum SpeechModel {
    case speech(Locale), dictation(Locale)

    static func select(_ locale: Locale) async throws -> SpeechModel {
        if SpeechTranscriber.isAvailable,
           let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return .speech(match)
        }
        if let match = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return .dictation(match)
        }
        throw RecognitionError("这台 Mac 暂不支持所选原文语言的本机识别。请选择其他原文语言。")
    }

    func module() -> any TextModule {
        switch self {
        case .speech(let locale): return SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        case .dictation(let locale): return DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
        }
    }

    func install(_ module: any SpeechModule, for routes: SpeechRoutes) async throws {
        let status = await AssetInventory.status(forModules: [module])
        guard status != .unsupported else {
            throw RecognitionError("此 Mac 无法使用所选语音模型。请更换原文语言。")
        }
        guard status != .installed else { return }
        do {
            try Task.checkCancellation()
            let request: AssetInstallationRequest?
            do {
                request = try await AssetInventory.assetInstallationRequest(supporting: [module])
            } catch let error as SFSpeechError where error.code == .tooManyAssetLocalesAllocated {
                // Only free a slot when Speech actually reports a shortage.
                let reserved = await AssetInventory.reservedLocales
                try Task.checkCancellation()
                guard let old = routes.idleReservation(in: reserved),
                      await AssetInventory.release(reservedLocale: old) else {
                    throw RecognitionError.resources
                }
                try Task.checkCancellation()
                request = try await AssetInventory.assetInstallationRequest(supporting: [module])
            }
            try Task.checkCancellation()
            try await request?.downloadAndInstall()
            try Task.checkCancellation()
            guard await AssetInventory.status(forModules: [module]) == .installed else {
                throw RecognitionError("语音模型还未就绪。")
            }
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if let issue = error as? RecognitionError { throw issue }
            throw RecognitionError("语音模型下载未完成。请检查网络和磁盘空间，再重新开始。")
        }
    }
}

private protocol TextModule: SpeechModule where Result: TextResult {}
extension SpeechTranscriber: TextModule {}
extension DictationTranscriber: TextModule {}

private typealias TextHandler = @MainActor (Channel, String, Bool) -> Void
private typealias FailureHandler = @MainActor (String) -> Void

/// A task group would also wait for a stalled XPC call after cancellation.
/// Return to the caller on deadline even if the speech service ignores cancel.
enum SpeechShutdown {
    static func wait(upTo limit: Duration, operation: @escaping @Sendable () async throws -> Void) async -> Bool {
        let (events, completion) = AsyncStream<Bool>.makeStream()
        let worker = Task {
            defer { completion.finish() }
            do {
                try await operation()
                completion.yield(true)
            } catch { completion.yield(false) }
        }
        let deadline = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            completion.finish()
        }
        defer { worker.cancel(); deadline.cancel() }
        var iterator = events.makeAsyncIterator()
        return await iterator.next() == true
    }
}

private final class SpeechLane: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let pcm: SpeechPCMConverter
    private let input = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(128))
    private let onError: FailureHandler
    private var consumer: Task<Void, Never>?
    private let lock = NSLock()
    private var closed = false
    private var failed = false
    private var submitted = false

    init(module: any SpeechModule, format: AVAudioFormat, onError: @escaping FailureHandler) {
        self.format = format
        self.pcm = SpeechPCMConverter(target: format)
        self.analyzer = SpeechAnalyzer(modules: [module])
        self.onError = onError
    }

    func start<M: TextModule>(_ module: M, channel: Channel, onText: @escaping TextHandler) async throws {
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()
        let results = module.results
        consumer = Task { [weak self] in
            var filter = SpeechResultFilter()
            do {
                for try await result in results {
                    guard !Task.isCancelled else { return }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if filter.accept(text: text, end: result.range.end, final: result.isFinal) {
                        await onText(channel, text, result.isFinal)
                    }
                }
                if let self, !self.lock.withLock({ self.closed }) {
                    self.fail("语音识别已中断。请结束本次同传后重新开始。")
                }
            } catch {
                if !Task.isCancelled { self?.fail("语音识别已中断。请检查输入设备后重新开始。") }
            }
        }
        try await analyzer.start(inputSequence: input.stream)
    }

    private func firstFailure() -> Bool {
        lock.withLock {
            guard !failed else { return false }
            failed = true
            return true
        }
    }

    private func fail(_ message: String) {
        if firstFailure() { Task { @MainActor [onError] in onError(message) } }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        do {
            try lock.withLock {
                guard !closed, !failed else { return }
                if let chunk = try pcm.convert(buffer) { try send(chunk) }
            }
        } catch { fail(error.localizedDescription) }
    }

    private func send(_ buffer: AVAudioPCMBuffer) throws {
        switch input.continuation.yield(AnalyzerInput(buffer: buffer)) {
        case .enqueued: submitted = true
        case .dropped: throw RecognitionError("语音识别未能跟上音频，部分字幕可能缺失。请关闭高负载应用后重新开始。")
        default: throw RecognitionError("语音识别已停止。请重新开始同传。")
        }
    }

    func close(drain: Bool) async {
        let hasInput: Bool
        do {
            hasInput = try lock.withLock {
                closed = true
                defer { input.continuation.finish() }
                if drain, let tail = try pcm.flush() { try send(tail) }
                return submitted
            }
        } catch {
            if !Task.isCancelled, firstFailure() { await onError("语音识别未能正常收尾，最后一句字幕可能不完整。") }
            // Drain previously queued speech even if flushing the last PCM block failed.
            hasInput = lock.withLock { submitted }
        }
        let finish = drain && hasInput
        let complete = await SpeechShutdown.wait(upTo: .seconds(finish ? 8 : 2)) { [analyzer, consumer] in
            if finish {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } else {
                consumer?.cancel()
                await analyzer.cancelAndFinishNow()
            }
            await consumer?.value
        }
        if !complete {
            consumer?.cancel()
            if finish { Task { [analyzer] in await analyzer.cancelAndFinishNow() } }
            if finish, !Task.isCancelled, firstFailure() {
                await onError("语音识别未能正常收尾，最后一句字幕可能不完整。")
            }
        }
    }
}

final class SpeechPipeline: @unchecked Sendable {
    private let lock = NSLock()
    private var lanes = [Channel: SpeechLane]()
    @MainActor private var generation = UUID()

    @MainActor
    func prepare(locale: Locale, channels: Set<Channel>,
                 onText: @escaping @MainActor (Channel, String, Bool) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws {
        try await prepare(locales: Dictionary(uniqueKeysWithValues: channels.map { ($0, locale) }),
                          onText: onText, onError: onError)
    }

    @MainActor
    func prepare(locales: [Channel: Locale],
                 onText: @escaping @MainActor (Channel, String, Bool) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws {
        let routes = try SpeechRoutes(locales)
        let token = UUID()
        generation = token
        await shutDown(drain: false)
        func checkActive() throws {
            try Task.checkCancellation()
            guard token == generation else { throw CancellationError() }
        }
        try checkActive()
        var prepared = [Channel: SpeechLane]()
        do {
            var models = [Locale: SpeechModel]()
            for language in routes.languages {
                models[language] = try await SpeechModel.select(language)
                try checkActive()
            }
            var modules = [(Channel, any TextModule)]()
            var installed = Set<Locale>()
            for (channel, language) in routes.channels {
                guard let model = models[language] else { throw RecognitionError.resources }
                let module = model.module()
                if installed.insert(language).inserted {
                    try await model.install(module, for: routes)
                    try checkActive()
                }
                modules.append((channel, module))
            }
            for (channel, module) in modules {
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw RecognitionError.invalidFormat
                }
                try checkActive()
                let lane = SpeechLane(module: module, format: format) { [weak self] message in
                    if self?.generation == token { onError(message) }
                }
                prepared[channel] = lane
                try await lane.start(module, channel: channel) { [weak self] source, text, final in
                    if self?.generation == token { onText(source, text, final) }
                }
                try checkActive()
            }
            lock.withLock { lanes = prepared }
        } catch {
            let superseded = token != generation
            if token == generation { generation = UUID() }
            for lane in prepared.values { await lane.close(drain: false) }
            if superseded || Task.isCancelled || error is CancellationError { throw CancellationError() }
            throw (error as? RecognitionError) ?? RecognitionError.resources
        }
    }

    func append(_ channel: Channel, _ buffer: AVAudioPCMBuffer) {
        let lane = lock.withLock { lanes[channel] }
        lane?.append(buffer)
    }

    @MainActor func finish() async {
        let token = generation
        await shutDown(drain: true)
        if generation == token { generation = UUID() }
    }

    @MainActor func cancel() async {
        generation = UUID()
        await shutDown(drain: false)
    }

    private func shutDown(drain: Bool) async {
        let active = lock.withLock {
            defer { lanes.removeAll() }
            return Array(lanes.values)
        }
        await withTaskGroup(of: Void.self) { group in
            for lane in active { group.addTask { await lane.close(drain: drain) } }
        }
    }
}
