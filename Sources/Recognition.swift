import AVFoundation
import CoreMedia
import Foundation
import Speech
import NaturalLanguage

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

/// Recognition models can transcribe the same audio with very different words. Compare
/// acoustic confidence over spoken tokens, not length (one Han character can be a word).
struct SpeechChoice: Sendable {
    let model: Direction
    let text: String
    let start: Double
    let end: Double
    var final: Bool
    // A split provisional phrase may be shown as complete before the
    // recognizer sends its authoritative wording for this time range.
    let recognizerFinal: Bool
    let confidence: Double?
    let detected: Tongue?
    private var timedText: AttributedString?
    var replacing: ClosedRange<Double>?

    init(model: Direction, text: String, start: Double, end: Double, final: Bool, confidence: Double?) {
        self.model = model
        self.text = text
        self.start = start
        self.end = end
        self.final = final
        self.recognizerFinal = final
        self.confidence = confidence
        detected = Self.language(of: text, pair: model)
    }

    init(model: Direction, transcript: AttributedString, range: CMTimeRange, final: Bool) {
        var total = 0.0, weight = 0.0
        var start = Double.infinity, end = -Double.infinity
        for run in transcript.runs {
            let word = transcript[run.range].characters
            guard word.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let timing = run.audioTimeRange
            if let timing, timing.isValid, timing.duration.seconds > 0 {
                start = min(start, timing.start.seconds)
                end = max(end, timing.end.seconds)
            }
            if let value = run.transcriptionConfidence, value.isFinite, (0...1).contains(value) {
                let duration = timing?.duration.seconds ?? 0
                let w = duration.isFinite && duration > 0 ? duration : 0.2
                total += value * w
                weight += w
            }
        }
        self.init(model: model, text: String(transcript.characters).trimmingCharacters(in: .whitespacesAndNewlines),
                  start: start.isFinite ? start : range.start.seconds,
                  end: end.isFinite ? end : range.end.seconds, final: final,
                  confidence: weight > 0 ? total / weight : nil)
        if start.isFinite { timedText = transcript }
    }

    // Apple's recognizers have independent ideas of a sentence boundary. In
    // particular a multilingual model can return an entire conversation in one
    // final result. Align by the spoken words, never by result arrival order.
    static func fragments(model: Direction, transcript: AttributedString, range: CMTimeRange,
                          final: Bool) -> [SpeechChoice] {
        var result: [SpeechChoice] = []
        var first = transcript.startIndex
        var lastEnd: Double?
        var previous: Character?
        for run in transcript.runs {
            let characters = transcript[run.range].characters
            guard let time = run.audioTimeRange, time.duration.seconds > 0,
                  let next = characters.first(where: { $0.isLetter || $0.isNumber }) else { continue }
            let point = run.range.lowerBound
            if let lastEnd, let previous {
                let gap = time.start.seconds - lastEnd
                let changesScript = (previous.isASCII != next.isASCII) && previous.isLetter && next.isLetter
                let ended = transcript[first..<point].characters.last(where: { !$0.isWhitespace })
                    .map { "。！？.!?".contains($0) } ?? false
                // The last syllable can be aligned to the preceding silence. A
                // substantial CJK sentence after several Latin words remains a
                // separate turn even when punctuation and the pause disappear.
                let scriptBoundary = changesScript && Self.scriptBoundary(
                    left: String(transcript[first..<point].characters.suffix(60)),
                    right: String(transcript[point...].characters.prefix(60)))
                if gap >= 0.5 || scriptBoundary || (ended && (changesScript || gap >= 0.20)) {
                    let part = AttributedString(transcript[first..<point])
                    var split = SpeechChoice(model: model, transcript: part, range: range, final: final)
                    split.final = true
                    result.append(split)
                    first = point
                }
            }
            previous = characters.last(where: { $0.isLetter || $0.isNumber })
            lastEnd = time.end.seconds
        }
        let tail = AttributedString(transcript[first...])
        result.append(SpeechChoice(model: model, transcript: tail, range: range, final: final))
        return result
    }

    private static func scriptBoundary(left: String, right: String) -> Bool {
        func asian(_ char: Character) -> Bool {
            guard let code = char.unicodeScalars.first?.value else { return false }
            return (0x3040...0x9fff).contains(code) || (0xac00...0xd7af).contains(code)
        }
        let before = String(left.reversed().drop(while: { !$0.isLetter }))
        let after = String(right.drop(while: { !$0.isLetter }))
        let (local, western) = before.first.map(asian) == true ? (before, after) : (after, before)
        let ideographs = local.prefix(while: { asian($0) || $0.isWhitespace || $0.isNumber }).filter(asian)
        let phrase = western.prefix(while: { !asian($0) })
        let words = phrase.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return ideographs.count >= 3 && words.count >= 2 && words.joined().count >= 5
    }

    // Native models sometimes place the first syllable of a long sentence
    // just inside the preceding turn. Allow a small fraction of that turn,
    // never an entire short word or a substantial duplicate.
    var edgeTolerance: Double {
        guard detected == model.from, (confidence ?? 0) >= 0.8 else { return 0.12 }
        return max(0.12, min(0.30, (end - start) * 0.10))
    }

    func after(_ boundary: Double, excludingSuffixOf previous: String = "") -> SpeechChoice? {
        guard end > boundary else { return nil }
        if start >= boundary || start >= boundary - edgeTolerance && (start + end) / 2 > boundary { return self }
        guard let timedText else {
            // An untimed late result substantially overlapping a finalized interval
            // is normally a revision, not an extra utterance.
            return start + (end - start) / 2 > boundary ? self : nil
        }
        for run in timedText.runs {
            guard let interval = run.audioTimeRange,
                  interval.start.seconds >= boundary - 0.05 ||
                    (interval.end.seconds > boundary + 0.20 && interval.start.seconds + interval.end.seconds > 2 * boundary),
                  interval.end.seconds > boundary,
                  timedText[run.range].characters.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            // A peer can place the very same final word a few hundred ms
            // later. Ignore only matching *overlapping* tokens, preserving
            // both a new word across the seam and deliberate repetition.
            if interval.start.seconds < boundary, !previous.isEmpty {
                let words = String(timedText[run.range].characters).lowercased()
                    .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                let prior = previous.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                if !words.isEmpty, prior.suffix(words.count).elementsEqual(words) { continue }
            }
            let suffix = AttributedString(timedText[run.range.lowerBound...])
            var remainder = SpeechChoice(model: model, transcript: suffix, range: interval, final: recognizerFinal)
            remainder.final = final
            return remainder
        }
        return nil
    }

    // Spelling of a proper noun, an acronym or a number alone isn't language evidence.
    // Do not assume that either microphone or computer audio belongs to one speaker.
    private static func language(of text: String, pair: Direction) -> Tongue? {
        guard pair.from != pair.to else { return pair.from }
        let languages = [pair.from, pair.to]
        var han = 0, kana = 0, hangul = 0, letters = 0
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            letters += 1
            switch scalar.value {
            case 0x3400...0x9fff, 0x20000...0x3134f: han += 1
            case 0x3040...0x30ff, 0xff66...0xff9f: kana += 1
            case 0x1100...0x11ff, 0xac00...0xd7af: hangul += 1
            default: break
            }
        }
        let eastAsian = han + kana + hangul
        if eastAsian * 4 >= letters, kana > 0, languages.contains(.ja) { return .ja }
        if eastAsian * 4 >= letters, hangul > 0, languages.contains(.ko) { return .ko }
        if eastAsian * 4 >= letters, han > 0 {
            let possible = languages.filter { $0 == .zh || $0 == .ja }
            if possible.count == 1 { return possible.first }
        }
        guard letters >= 5 else { return nil }
        let detector = NLLanguageRecognizer()
        detector.processString(text)
        let scores = detector.languageHypotheses(withMaximum: 2)
        guard let top = detector.dominantLanguage, scores[top, default: 0] >= 0.8 else { return nil }
        return languages.first { $0.short == top.rawValue.prefix(2) }
    }

    var direction: Direction { detected == model.to ? model.inverse : model }
    var score: Double {
        // A language recognizer only checks the transcript. Prefer actual ASR confidence
        // whenever available, using language agreement to break near ties.
        let agreement = detected == nil ? 0.0 : (detected == model.from ? 0.06 : -0.08)
        return (confidence ?? 0.5) + agreement + (final ? 0.04 : 0)
    }
}

/// Each physical input has its own queue of acoustic intervals. A fast recognizer
/// may already be on turn two before its peer sends the final for turn one. Hold
/// those turns separately so arrival order cannot decide the language.
@MainActor
final class SpeechArbiter {
    private struct Turn {
        var samples = [Direction: SpeechChoice]()
        var firstFinal: ContinuousClock.Instant?
        var updated = ContinuousClock.now
        var start: Double { samples.values.map(\.start).min() ?? .infinity }
        var end: Double { samples.values.map(\.end).max() ?? -.infinity }

        mutating func add(_ sample: SpeechChoice) {
            updated = .now
            if sample.final && firstFinal == nil { firstFinal = updated }
            samples[sample.model] = sample
        }

        func overlap(_ sample: SpeechChoice) -> Double {
            guard samples[sample.model]?.final != true else { return 0 }
            let common = min(sample.end, end) - max(sample.start, start)
            let shortest = min(sample.end - sample.start, end - start)
            if shortest <= 0 { return abs(start - sample.start) < 0.04 ? 1 : 0 }
            return common / shortest
        }

        func best(_ pair: Direction, keeping: Direction?) -> SpeechChoice? {
            guard let a = samples[pair] else { return samples[pair.inverse] }
            guard let b = samples[pair.inverse], a.model != b.model else { return a }
            // A short, confident interjection must not replace an entire sentence
            // decoded from the same interval by the other recognizer.
            let length = max(0.1, end - start)
            func rank(_ sample: SpeechChoice) -> Double {
                sample.score + min(1, (sample.end - sample.start) / length) * 0.2
            }
            let difference = rank(a) - rank(b)
            if let keeping, abs(difference) < 0.06 { return samples[keeping] }
            return difference >= 0 ? a : b
        }
    }

    private let pair: Direction
    private let emit: (SpeechChoice) -> Void
    private var turns: [Turn] = []
    private var preview: SpeechChoice?
    private var deadline: Task<Void, Never>?
    private var committedEnd = -Double.infinity
    private var lastCommittedText = ""
    // A model may skip a whole turn, and its peer may report that turn only
    // after later sentences have already been shown. Track actual occupied
    // intervals instead of treating the entire prefix as transcribed.
    private struct Commit {
        let range: ClosedRange<Double>
        let model: Direction
        let confidence: Double?
        let crossLanguage: Bool
        let provisionalText: String?
        init(_ sample: SpeechChoice) {
            range = sample.start...sample.end
            model = sample.model
            confidence = sample.confidence
            crossLanguage = sample.direction != sample.model
            provisionalText = sample.recognizerFinal ? nil : sample.text
        }

        func canReplace(with input: SpeechChoice) -> Bool {
            let common = min(input.end, range.upperBound) - max(input.start, range.lowerBound)
            let length = max(input.end - input.start, range.upperBound - range.lowerBound)
            guard common > 0, common >= length * 0.60 else { return false }
            if model == input.model {
                // A recognizer can revise a provisional split, including a
                // missing negation, but never rewrite a genuine final twice.
                return common >= length * 0.80 && provisionalText != nil && provisionalText != input.text
            }
            guard let strength = input.confidence, strength >= 0.8 else { return false }
            if crossLanguage, input.detected == input.model.from,
               strength >= max(0.85, confidence ?? 0), common >= length * 0.80 {
                return true
            }
            guard let score = confidence else { return false }
            return score < 0.68 && strength - score >= 0.22
        }
    }
    private var committed = [Commit]()
    private let grace: Duration

    init(pair: Direction, grace: Duration = .milliseconds(450), emit: @escaping (SpeechChoice) -> Void) {
        self.pair = pair
        self.grace = grace
        self.emit = emit
    }

    func accept(_ input: SpeechChoice) {
        guard input.model == pair || input.model == pair.inverse,
              input.start.isFinite, input.end.isFinite, input.end >= input.start else { return }
        if input.recognizerFinal, input.start < committedEnd,
           input.text.contains(where: { $0.isLetter || $0.isNumber }),
           let index = committed.lastIndex(where: { $0.canReplace(with: input) }) {
            var correction = input
            correction.replacing = committed[index].range
            if committed[index].range.upperBound == committedEnd || input.end >= committedEnd {
                lastCommittedText = input.text
            }
            committed[index] = Commit(input)
            committedEnd = max(committedEnd, input.end)
            emit(correction)
            return
        }
        if input.end <= committedEnd {
            guard input.final, input.end > committedEnd - 180,
                  input.text.contains(where: { $0.isLetter || $0.isNumber }),
                  !committed.contains(where: {
                      let overlap = min(input.end, $0.range.upperBound) - max(input.start, $0.range.lowerBound)
                      let shorter = min(input.end - input.start, $0.range.upperBound - $0.range.lowerBound)
                      return overlap > min(input.edgeTolerance, 0.25 * shorter)
                  }) else { return }
            committed.append(Commit(input))
            emit(input)
            return
        }
        let open = turns.lastIndex { $0.samples[input.model]?.final == false }
        if !input.text.contains(where: { $0.isLetter || $0.isNumber }) {
            guard input.final, let open, var last = turns[open].samples[input.model] else { return }
            last.final = true
            turns[open].add(last)
        } else if let sample = input.after(committedEnd, excludingSuffixOf: lastCommittedText) {
            // Progressive aggregate results repeat earlier fragments until the
            // analyzer finalizes the whole block. Replace those provisional words
            // without consuming a later turn from the same language.
            let repeated = turns.firstIndex(where: { turn in
                guard let previous = turn.samples[sample.model], previous.final else { return false }
                return abs(previous.start - sample.start) < 0.15 && sample.end > previous.start
            })
            let revision = repeated ?? open.flatMap { i in
                sample.start <= turns[i].end + 0.05 && sample.end > turns[i].start ? i : nil
            }
            if let revision {
                // A provisional aggregate may cover two speakers. Once the
                // recognizer splits it, compare the new interval to the peer
                // alone. Two now-disjoint sentences must not compete.
                turns[revision].samples.removeValue(forKey: sample.model)
                if turns[revision].samples.isEmpty || turns[revision].overlap(sample) > 0.35 {
                    turns[revision].add(sample)
                } else {
                    if !turns[revision].samples.values.contains(where: \.final) {
                        turns[revision].firstFinal = nil
                    }
                    turns.sort { $0.start < $1.start }
                    place(sample)
                }
            } else {
                if let open, var previous = turns[open].samples[sample.model] {
                    previous.final = true
                    turns[open].add(previous)
                }
                place(sample)
            }
        } else { return }
        drain(force: false)
    }

    func flush() { drain(force: true) }

    private func place(_ sample: SpeechChoice) {
        let match = turns.indices.max { turns[$0].overlap(sample) < turns[$1].overlap(sample) }
        if let match, turns[match].overlap(sample) > 0.35 {
            turns[match].add(sample)
        } else {
            var turn = Turn()
            turn.add(sample)
            turns.insert(turn, at: turns.firstIndex { $0.start > sample.start } ?? turns.count)
        }
    }

    private func drain(force: Bool) {
        deadline?.cancel()
        deadline = nil
        while let turn = turns.first, var winner = turn.best(pair, keeping: nil) {
            let complete = turn.samples.count == (pair.from == pair.to ? 1 : 2) &&
                turn.samples.values.allSatisfy(\.final)
            var due = turn.firstFinal.map { $0 + grace }
            if turn.samples.count == 1, let first = turn.firstFinal,
               winner.direction != winner.model || (winner.confidence ?? 1) < 0.72 ||
               turn.start - max(0, committedEnd) > 2.0 {
                // A low-confidence phonetic rendering often arrives before a
                // bilingual analyzer finishes its longer, higher-confidence turn.
                due = first + max(grace, .seconds(2))
            }
            if !winner.final, let first = turn.firstFinal {
                // Give a still-growing winner time to finish even if the competing
                // recognizer split it into shorter phrases. Never stall a live queue.
                due = min(first + .seconds(2), turn.updated + grace)
            }
            if !force, !complete, turns.count < 8, due.map({ $0 > .now }) ?? true {
                // If only a final (no live partial) arrives first, wait for its peer
                // instead of briefly displaying and translating a likely wrong guess.
                if preview != nil || !winner.final || turn.samples.count > 1,
                   var update = turn.best(pair, keeping: preview?.model),
                   preview?.text != update.text || preview?.direction != update.direction {
                    update.final = false
                    preview = update
                    emit(update)
                }
                if let due {
                    deadline = Task { [weak self] in
                        do { try await Task.sleep(until: due, clock: .continuous) } catch { return }
                        self?.drain(force: false)
                    }
                }
                return
            }
            winner.final = true
            committedEnd = max(committedEnd, winner.end)
            lastCommittedText = winner.text
            committed.append(Commit(winner))
            committed.removeAll { $0.range.upperBound <= committedEnd - 180 }
            turns.removeFirst()
            preview = nil
            // Some models segment one sentence into several fragments. Drop only
            // already spoken tokens, preserving any fresh suffix with word timings.
            for i in turns.indices where turns[i].start < committedEnd {
                turns[i].samples = turns[i].samples.compactMapValues {
                    $0.after(committedEnd, excludingSuffixOf: lastCommittedText)
                }
            }
            turns.removeAll { $0.samples.isEmpty }
            emit(winner)
        }
    }
}


/// Every input listens in both languages. Only model assets are shared.
struct SpeechRoutes {
    let channels: [(channel: Channel, direction: Direction)]
    let languages: [Locale]

    init(channels: Set<Channel>, pair: Direction) throws {
        guard !channels.isEmpty else { throw RecognitionError("请选择至少一个声音来源。") }
        let directions = pair.from == pair.to ? [pair] : [pair, pair.inverse]
        self.channels = Channel.allCases.filter(channels.contains).flatMap { channel in
            directions.map { (channel, $0) }
        }
        languages = directions.map { $0.from.speechLocale }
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

    static func format(_ module: any SpeechModule) async -> AVAudioFormat? {
        if let recommended = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) {
            return recommended
        }
        // Some on-device dictation modules publish a supported format without
        // selecting a preferred one. Never invent an unsupported sample rate.
        let formats = await module.availableCompatibleAudioFormats
        return formats.first { $0.channelCount == 1 && $0.sampleRate > 0 } ?? formats.first
    }

    static func select(_ locale: Locale, localOnly: Bool,
                       report: ((String) -> Void)?) async throws -> SpeechModel? {
        var choices = [SpeechModel]()
        if SpeechTranscriber.isAvailable,
           let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            choices.append(.speech(match))
        }
        if let match = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            choices.append(.dictation(match))
        }
        guard !choices.isEmpty else {
            report?("ASR \(locale.identifier) no equivalent supported model")
            return nil
        }
        var downloadable: SpeechModel?
        var installed: SpeechModel?
        for model in choices {
            try Task.checkCancellation()
            let module = model.module()
            let status = await AssetInventory.status(forModules: [module])
            let format = await format(module)
            if let report {
                let description = format.map { "\($0.sampleRate) Hz \($0.channelCount)ch \($0.commonFormat.rawValue)" } ?? "nil"
                let alternatives = await module.availableCompatibleAudioFormats
                report("ASR \(locale.identifier) \(model) status=\(status) format=\(description) availableFormats=\(alternatives.count)")
            }
            if status == .installed, format != nil {
                if installed == nil { installed = model }
                if report == nil { break }
            } else if status != .unsupported && status != .installed && downloadable == nil {
                downloadable = model
            }
        }
        return installed ?? (localOnly ? nil : downloadable)
    }

    func module() -> any TextModule {
        switch self {
        case .speech(let locale):
            var preset = SpeechTranscriber.Preset.progressiveTranscription
            preset.attributeOptions.formUnion([.transcriptionConfidence, .audioTimeRange])
            return SpeechTranscriber(locale: locale, preset: preset)
        case .dictation(let locale):
            var preset = DictationTranscriber.Preset.progressiveLongDictation
            preset.attributeOptions.formUnion([.transcriptionConfidence, .audioTimeRange])
            return DictationTranscriber(locale: locale, preset: preset)
        }
    }

    func install(_ module: any SpeechModule, for routes: SpeechRoutes) async throws {
        let status = await AssetInventory.status(forModules: [module])
        guard status != .unsupported else {
            throw RecognitionError("此 Mac 无法使用所选语音模型。请更换语言。")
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

private typealias TextHandler = @MainActor (SpeechChoice) -> Void
private typealias FailureHandler = @MainActor (String) -> Void

/// A task group would wait for a stalled XPC call even after cancellation. Never
/// hold the caller (or a live session) open when the system service ignores cancel.
enum ServiceDeadline {
    static func value<T: Sendable>(upTo limit: Duration,
                                   operation: @escaping @Sendable () async throws -> T) async -> T? {
        guard !Task.isCancelled else { return nil }
        let (events, completion) = AsyncStream<T>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let worker = Task {
            defer { completion.finish() }
            guard !Task.isCancelled, let result = try? await operation() else { return }
            completion.yield(result)
        }
        let deadline = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            completion.finish()
        }
        defer { worker.cancel(); deadline.cancel() }
        var iterator = events.makeAsyncIterator()
        return await iterator.next()
    }

    static func wait(upTo limit: Duration, operation: @escaping @Sendable () async throws -> Void) async -> Bool {
        await value(upTo: limit) {
            try await operation()
            return true
        } == true
    }
}

/// Suppress forced sentence boundaries during accelerated input. This measures
/// arrival rate only. The separate AsyncStream capacity check catches a stalled
/// consumer even when the device itself keeps perfect time.
struct InputClock {
    private var lastArrival: Double?
    private var excess = 0.0
    mutating func add(duration: Double, at now: Double) -> Bool {
        let elapsed = max(0, now - (lastArrival ?? now))
        lastArrival = now
        // Forget transient bursts as normal delivery resumes. A one-second
        // cap bounds recovery even after a long batch of prerecorded audio.
        excess = min(1, max(0, excess - elapsed * 1.2) + duration)
        return excess <= 0.5
    }
}

/// Detect a sustained quiet gap after speech. This is a hint to both system
/// analyzers to finalize the same interval. It never discards audio or assigns
/// a language. Work in short windows independent of the input callback size.
struct SpeechPauseDetector {
    private var received: Int64 = 0
    private var level = 0.0
    private var count = 0
    private var voiced = 0
    private var quiet = 0
    private var silentStart = 0.0
    private var through = 0.0
    private var silentIntervals: [ClosedRange<Double>] = []

    // Some recognizers invent a low-confidence token after the final pause.
    // Reject only time ranges backed entirely by near-silent PCM. Keep
    // ambiguous boundaries, including very soft words adjacent to speech.
    func isSilent(start: Double, end: Double) -> Bool {
        guard start.isFinite, end.isFinite, end > start else { return false }
        if start >= silentStart + 0.06, end <= through + 0.025 { return true }
        return silentIntervals.reversed().contains { start >= $0.lowerBound + 0.06 && end <= $0.upperBound + 0.025 }
    }

    mutating func consume(_ buffer: AVAudioPCMBuffer) -> CMTime? {
        let rate = Int(buffer.format.sampleRate)
        let window = max(1, rate / 50)
        let stride = buffer.stride
        let pcm16 = buffer.int16ChannelData?[0]
        let floats = buffer.floatChannelData?[0]
        guard rate > 0, pcm16 != nil || floats != nil else { return nil }
        var cutoff: CMTime?
        for index in 0..<Int(buffer.frameLength) {
            let offset = index * stride
            let value = pcm16.map { Double($0[offset]) / 32768.0 } ?? Double(floats![offset])
            level += value * value
            count += 1
            received += 1
            guard count == window else { continue }
            let power = level / Double(window)
            level = 0
            count = 0
            through = Double(received) / Double(rate)
            if power > 0.0004 * 0.0004 {
                let last = through - Double(window) / Double(rate)
                if last - silentStart > 0.18 {
                    silentIntervals.append(silentStart...last)
                    silentIntervals.removeAll { $0.upperBound < through - 180 }
                }
                silentStart = through
            }
            if power > 0.004 * 0.004 {
                voiced = min(voiced + 1, 6)
                quiet = 0
            } else if power < 0.0016 * 0.0016 {
                quiet += 1
                if quiet == 32 {
                    if voiced == 6 {
                        // Leave 200 ms in the input queue to tolerate processing latency.
                        cutoff = CMTime(value:received - Int64(10 * window),timescale:Int32(rate))
                    }
                    voiced = 0
                }
            } else {
                quiet = 0
            }
        }
        return cutoff
    }
}


private final class SpeechLane: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let pcm: SpeechPCMConverter
    private static let capacity = 128
    private let input = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(SpeechLane.capacity))
    private let onError: FailureHandler
    private var consumer: Task<Void, Never>?
    private let lock = NSLock()
    private var closed = false
    private var failed = false
    private var submitted = false
    private var pauseDetector = SpeechPauseDetector()
    private var boundary: Task<Void, Never>?
    private var inputClock = InputClock()

    init(module: any SpeechModule, format: AVAudioFormat, onError: @escaping FailureHandler) {
        self.format = format
        self.pcm = SpeechPCMConverter(target: format)
        self.analyzer = SpeechAnalyzer(modules: [module])
        self.onError = onError
    }

    func start<M: TextModule>(_ module: M, direction: Direction, onText: @escaping TextHandler) async throws {
        guard await ServiceDeadline.wait(upTo: .seconds(20), operation: { [self] in
            try await analyzer.prepareToAnalyze(in: format)
        }) else { throw RecognitionError.resources }
        try Task.checkCancellation()
        let results = module.results
        consumer = Task { [weak self] in
            var filter = SpeechResultFilter()
            do {
                for try await result in results {
                    guard !Task.isCancelled else { return }
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if filter.accept(text: text, end: result.range.end, final: result.isFinal) {
                        for fragment in SpeechChoice.fragments(model: direction, transcript: result.text,
                                                               range: result.range, final: result.isFinal) {
                            if let self, self.lock.withLock({
                                self.pauseDetector.isSilent(start:fragment.start, end:fragment.end)
                            }) { continue }
                            await onText(fragment)
                        }
                    }
                }
                if let self, !self.lock.withLock({ self.closed }) {
                    self.fail("语音识别已中断。请结束本次同传后重新开始。")
                }
            } catch {
                if !Task.isCancelled { self?.fail("语音识别已中断。请检查输入设备后重新开始。") }
            }
        }
        guard await ServiceDeadline.wait(upTo: .seconds(15), operation: { [self] in
            try await analyzer.start(inputSequence: input.stream)
        }) else { throw RecognitionError.resources }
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
        case .enqueued(let remaining):
            submitted = true
            let caughtUp = inputClock.add(duration: Double(buffer.frameLength) / buffer.format.sampleRate,
                                          at: ProcessInfo.processInfo.systemUptime)
            if !closed, let cutoff = pauseDetector.consume(buffer), caughtUp,
               remaining >= Self.capacity - 1, boundary == nil {
                // Hints are optional. Never build a chain of stale requests
                // behind a slow analyzer. close() still flushes all input.
                boundary = Task { [weak self, analyzer] in
                    defer { self?.lock.withLock { self?.boundary = nil } }
                    guard !Task.isCancelled else { return }
                    try? await analyzer.finalize(through: cutoff)
                }
            }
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
        let lastBoundary = lock.withLock { boundary }
        if !finish { lastBoundary?.cancel() }
        let complete = await ServiceDeadline.wait(upTo: .seconds(finish ? 8 : 2)) { [analyzer, consumer] in
            if finish {
                await lastBoundary?.value
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } else {
                consumer?.cancel()
                await analyzer.cancelAndFinishNow()
            }
            await consumer?.value
        }
        if !complete {
            consumer?.cancel()
            // Cancellation may have arrived before the bounded worker even started.
            Task { [analyzer] in await analyzer.cancelAndFinishNow() }
            if finish, !Task.isCancelled, firstFailure() {
                await onError("语音识别未能正常收尾，最后一句字幕可能不完整。")
            }
        }
    }
}

final class SpeechPipeline: @unchecked Sendable {
    private let lock = NSLock()
    private var lanes = [Channel: [SpeechLane]]()
    @MainActor private var generation = UUID()
    @MainActor private var arbiters = [Channel: SpeechArbiter]()
    @MainActor private(set) var currentRange: ClosedRange<Double>?
    @MainActor private(set) var replacingRange: ClosedRange<Double>?
    private let localOnly: Bool
    private let report: ((String) -> Void)?

    init(localOnly: Bool = false, report: ((String) -> Void)? = nil) {
        self.localOnly = localOnly
        self.report = report
    }

    @MainActor
    func prepare(channels: Set<Channel>, pair: Direction,
                 onText: @escaping @MainActor (Channel, String, Bool, Direction) -> Void,
                 onError: @escaping @MainActor (String) -> Void) async throws {
        let routes = try SpeechRoutes(channels: channels, pair: pair)
        let token = UUID()
        generation = token
        arbiters.removeAll()
        await shutDown(drain: false)
        func checkActive() throws {
            try Task.checkCancellation()
            guard token == generation else { throw CancellationError() }
        }
        try checkActive()
        var prepared = [Channel: [SpeechLane]]()
        for channel in channels {
            arbiters[channel] = SpeechArbiter(pair: pair) { [weak self] result in
                guard let self, self.generation == token else { return }
                self.currentRange = result.start...result.end
                self.replacingRange = result.replacing
                onText(channel, TranscriptNormalizer.normalize(result.text, language: result.direction.from), result.final, result.direction)
                self.currentRange = nil
                self.replacingRange = nil
            }
        }
        do {
            var models = [Locale: SpeechModel]()
            for language in routes.languages {
                models[language] = try await SpeechModel.select(language, localOnly: localOnly, report: report)
                try checkActive()
            }
            guard models.count == routes.languages.count else {
                throw RecognitionError("这台 Mac 暂不支持所选语言的本机识别。请选择其他语言。")
            }
            var modules = [(Channel, Direction, any TextModule)]()
            var installed = Set<Locale>()
            for (channel, direction) in routes.channels {
                let language = direction.from.speechLocale
                guard let model = models[language] else { throw RecognitionError.resources }
                let module = model.module()
                if !localOnly, installed.insert(language).inserted {
                    try await model.install(module, for: routes)
                    try checkActive()
                }
                modules.append((channel, direction, module))
            }
            for (channel, direction, module) in modules {
                guard let format = await SpeechModel.format(module) else {
                    throw RecognitionError.invalidFormat
                }
                try checkActive()
                let lane = SpeechLane(module: module, format: format) { [weak self] message in
                    if self?.generation == token { onError(message) }
                }
                prepared[channel, default: []].append(lane)
                try await lane.start(module, direction: direction) { [weak self] candidate in
                    guard let self, self.generation == token else { return }
                    if candidate.final, let report = self.report {
                        report(String(format: "[ASR %@ %.2f–%.2f confidence=%.3f] %@", direction.from.short,
                                      candidate.start, candidate.end, candidate.confidence ?? -1, candidate.text))
                    }
                    self.arbiters[channel]?.accept(candidate)
                }
                try checkActive()
            }
            lock.withLock { lanes = prepared }
        } catch {
            let superseded = token != generation
            if token == generation { generation = UUID(); arbiters.removeAll() }
            await close(prepared.values.flatMap { $0 }, drain: false)
            if superseded || Task.isCancelled || error is CancellationError { throw CancellationError() }
            throw (error as? RecognitionError) ?? RecognitionError.resources
        }
    }

    func append(_ channel: Channel, _ buffer: AVAudioPCMBuffer) {
        let active = lock.withLock { lanes[channel] ?? [] }
        for lane in active { lane.append(buffer) }
    }

    @MainActor func finish() async {
        let token = generation
        await shutDown(drain: true)
        guard generation == token else { return }
        for arbiter in arbiters.values { arbiter.flush() }
        arbiters.removeAll()
        generation = UUID()
    }

    @MainActor func cancel() async {
        generation = UUID()
        arbiters.removeAll()
        await shutDown(drain: false)
    }

    private func shutDown(drain: Bool) async {
        let active = lock.withLock {
            defer { lanes.removeAll() }
            return lanes.values.flatMap { $0 }
        }
        await close(active, drain: drain)
    }

    private func close(_ active: [SpeechLane], drain: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for lane in active { group.addTask { await lane.close(drain: drain) } }
        }
    }
}
