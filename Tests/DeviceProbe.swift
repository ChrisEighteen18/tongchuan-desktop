#if DEVICE_PROBE
import AVFoundation
import CoreMedia
import Foundation
import Speech
import Translation

// Synthetic speech stays in memory. Never install models, request permissions or capture audio.
private struct Unverified: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

private enum Sample: String, CaseIterable {
    case meeting, negation, count, time

    func sentence(_ language: Tongue) -> String {
        let chinese = language == .zh
        switch self {
        case .meeting: return chinese ? "欢迎参加今天的会议。" : "Welcome to today's meeting."
        case .negation: return chinese ? "请不要取消会议。" : "Please do not cancel the meeting."
        case .count: return chinese ? "请准备十二份报告。" : "Please prepare twelve copies of the report."
        case .time: return chinese ? "会议将于明天下午三点半开始。" : "The meeting starts at three thirty tomorrow afternoon."
        }
    }

    // Require the important facts in BOTH the transcript and translation. Keep the actual
    // strings in the log for human review. These lexical checks cannot rate general fluency.
    func accepts(_ text: String, in language: Tongue) -> Bool {
        let line = text.folding(options: [.widthInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "’", with: "'")
        func has(_ pattern: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }
        let chinese = language == .zh
        let meeting = chinese ? has("会议|會議|开会|開會|例会|例會") : has(#"\b(meeting|conference|session)\b"#)
        let negative = chinese ? has("不|别|別|勿|禁止|没有|沒有") : has(#"\b(not|never|no)\b|n't\b"#)
        switch self {
        case .meeting:
            return meeting && !negative && (chinese ? has("欢迎|歡迎") && has("今天|今日") : has(#"\bwelcome\b"#) && has(#"\btoday\b"#))
        case .negation:
            return meeting && (chinese ? has("(?:不要|别|別|勿|禁止|不可|不能|不得|不应|不應)取消") :
                has(#"\b(?:do not|don't|not to|never|must not|should not|shouldn't|mustn't)\s+(?:cancel|call off)\b"#))
        case .count:
            return !negative && (chinese ?
                has(#"(?<![\d一二三四五六七八九十百])(?:12|十二)\s*份"#) && has("报告|報告") && has("准备|準備|备好|備好") :
                has(#"\b(?:12|twelve)\s+(?:copies|reports)\b"#) && has(#"\breports?\b"#) && has(#"\bprepare\b|\bget\b.*\bready\b"#))
        case .time:
            guard meeting && !negative else { return false }
            if chinese {
                return has("明天|明日") && has("开始|開始") &&
                    has(#"下午\s*(?:3|三)\s*(?::30|[点點时時](?:半|30|三十))(?!\d)|(?<!\d)15:30(?!\d)"#)
            }
            return has(#"\btomorrow\b"#) && has(#"\b(?:starts?|begins?|scheduled)\b"#) &&
                (has(#"\b15:30\b"#) || has(#"\b(?:3:30|three[ -]thirty|half past three)\b"#) && has(#"\b(?:afternoon|p\.?\s?m)\b"#))
        }
    }
}

#if !QUALITY_APP
@main
#endif
enum DeviceProbe {
    #if !QUALITY_APP
    static func main() async {
        setbuf(stdout, nil)
        let strict = CommandLine.arguments.contains("--strict")
        print("Local en ↔ zh speech quality probe | \(strict ? "strict" : "report only") | \(ProcessInfo.processInfo.operatingSystemVersionString)")
        DispatchQueue.global().asyncAfter(deadline: .now() + 240) {
            print("UNVERIFIED: overall probe timed out after 240 s")
            exit(strict ? 1 : 0)
        }

        let passed = await run(realtime: strict || CommandLine.arguments.contains("--realtime"))
        if strict && !passed { exit(1) }
    }
    #else
    static func print(_ values: Any...) {
        let text = values.map { String(describing: $0) }.joined(separator: " ")
        Task { @MainActor in QualityReport.shared.append(text) }
    }
    #endif

    private struct Turn {
        let sample: Sample
        let direction: Direction
        let start: Double
        let end: Double
        var label: String { "\(direction.from.short) → \(direction.to.short) \(sample.rawValue)" }
    }

    private struct Line {
        let direction: Direction
        let text: String
        let interval: ClosedRange<Double>
    }

    private struct Track {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        var frames = [Float]()
        var turns = [Turn]()
        var seconds: Double { Double(frames.count) / format.sampleRate }

        mutating func add(_ audio: [AVAudioPCMBuffer], _ sample: Sample, _ pair: Direction) throws {
            let converter = SpeechPCMConverter(target: format)
            var samples = [Float]()
            func append(_ pcm: AVAudioPCMBuffer?) {
                guard let pcm, let data = pcm.floatChannelData?[0] else { return }
                samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(pcm.frameLength)))
            }
            for buffer in audio { append(try converter.convert(buffer)) }
            append(try converter.flush())
            guard samples.contains(where: { abs($0) > 0.002 }) else { throw Unverified("TTS contained only silence") }
            let start = seconds
            frames += samples
            turns.append(Turn(sample: sample, direction: pair, start: start, end: seconds))
            frames += [Float](repeating: 0, count: 25_600)
        }
    }

    @MainActor
    private static func recognize(_ track: Track, pair: Direction, realtime: Bool) async throws -> [Line] {
        let pipeline = SpeechPipeline(localOnly: true) { print($0) }
        var lines = [Line]()
        var failure: String?
        do {
            try await pipeline.prepare(channels: [.system], pair: pair, onText: {
                [weak pipeline] _, text, final, direction in
                guard final, let interval = pipeline?.currentRange else { return }
                print(String(format: "[auto %.2f–%.2f %@ → %@] %@", interval.lowerBound, interval.upperBound,
                             direction.from.short, direction.to.short, text))
                let line = Line(direction: direction, text: text, interval: interval)
                if let previous = pipeline?.replacingRange, let index = lines.lastIndex(where: { $0.interval == previous }) {
                    print(String(format: "[correction %.2f–%.2f] %@", previous.lowerBound, previous.upperBound, text))
                    lines[index] = line
                } else { lines.append(line) }
            }, onError: { message in
                failure = message
                print("ASR service error:", message)
            })
            // Both recognizers see this one continuous stream with the same clock.
            // No label, expected direction or boundary is supplied to the recognizer.
            let started = ContinuousClock.now
            for offset in stride(from: 0, to: track.frames.count, by: 3_200) {
                try Task.checkCancellation()
                guard failure == nil else { break }
                let count = min(3_200, track.frames.count - offset)
                guard let pcm = AVAudioPCMBuffer(pcmFormat: track.format, frameCapacity: AVAudioFrameCount(count)),
                      let channel = pcm.floatChannelData?[0] else { throw Unverified("cannot allocate probe buffer") }
                pcm.frameLength = AVAudioFrameCount(count)
                track.frames.withUnsafeBufferPointer { data in
                    channel.update(from: data.baseAddress!.advanced(by: offset), count: count)
                }
                pipeline.append(.system, pcm)
                if realtime {
                    let elapsed = Double(offset + count) / track.format.sampleRate
                    try await Task.sleep(until: started + .seconds(elapsed), clock: .continuous)
                } else { try await Task.sleep(for: .milliseconds(30)) }
            }
            await pipeline.finish()
            if let failure { throw Unverified(failure) }
            return lines
        } catch {
            await pipeline.cancel()
            throw error
        }
    }

    static func run(realtime: Bool = false) async -> Bool {
        print(realtime ? "Realtime input: 200 ms per 200 ms chunk" : "Accelerated input: 30 ms per 200 ms chunk")
        async let english = checkTranslation(.en, .zh)
        async let chinese = checkTranslation(.zh, .en)
        _ = await timed("ASR inventory") {
            let speech = await SpeechTranscriber.installedLocales.filter(relevant)
            let dictation = await DictationTranscriber.installedLocales.filter(relevant)
            print("SpeechTranscriber available:", SpeechTranscriber.isAvailable)
            print("SpeechTranscriber installed (en, zh):", speech.map(\.identifier))
            print("DictationTranscriber installed (en, zh):", dictation.map(\.identifier))
            return true
        }
        let pair = Direction(from: .en, to: .zh)
        var track = Track()
        var unavailable = Set<Tongue>()
        for sample in Sample.allCases {
            for direction in [pair, pair.inverse] where !unavailable.contains(direction.from) {
                let source = direction.from
                let label = "\(source.short) \(sample.rawValue)"
                let sentence = sample.sentence(source)
                print("[\(label)] input:", sentence)
                guard let audio = await timed("\(label) TTS", operation: { try await synthesize(sentence, language: source) }) else {
                    unavailable.insert(source)
                    continue
                }
                do { try track.add(audio, sample, direction) }
                catch { print("UNVERIFIED \(label):", error.localizedDescription) }
            }
        }
        let input = track
        print(String(format: "One continuous track: %d turns, %.2f seconds", input.turns.count, input.seconds))
        let timeout = 60 + (realtime ? Int(input.seconds.rounded(.up)) : 0)
        let lines = await timed("Dual ASR", seconds: timeout) {
            try await recognize(input, pair: pair, realtime: realtime)
        } ?? []
        var grouped = [Int: [Line]]()
        var extra = false
        for line in lines.sorted(by: { $0.interval.lowerBound < $1.interval.lowerBound }) {
            func overlap(_ turn: Turn) -> Double {
                min(turn.end, line.interval.upperBound) - max(turn.start, line.interval.lowerBound)
            }
            guard let index = input.turns.indices.max(by: { overlap(input.turns[$0]) < overlap(input.turns[$1]) }),
                  overlap(input.turns[index]) > 0 else {
                print("FAIL unexpected transcript outside the spoken intervals:", line.text)
                extra = true
                continue
            }
            grouped[index, default: []].append(line)
        }
        var verified = 0, transcribed = 0
        for (index, turn) in input.turns.enumerated() {
            let target = turn.direction.to, source = turn.direction.from, label = turn.label
            let parts = grouped[index, default: []]
            let transcript = parts.map(\.text).joined(separator: source == .en ? " " : "")
            guard let detected = parts.first?.direction, !transcript.isEmpty else {
                print("UNVERIFIED \(label): no final transcript")
                continue
            }
            print("[\(label)] ASR:", transcript)
            let correct = parts.allSatisfy { $0.direction == turn.direction }
            if !correct { print("FAIL \(label) automatic language direction") }
            let recognized = turn.sample.accepts(transcript, in: source)
            if !recognized { print("FAIL \(label) ASR: missing or altered facts") }
            if correct && recognized {
                transcribed += 1
                print("PASS \(label) recognition and automatic direction")
            }
            let translatorReady = detected.from == .en ? await english : await chinese
            guard translatorReady, let output = await translate(transcript, detected, label: label) else {
                print("UNVERIFIED \(label): translation unavailable")
                continue
            }
            print("[\(label)] translation:", output)
            guard turn.sample.accepts(output, in: target) else {
                print("FAIL \(label) translation: missing or altered facts")
                continue
            }
            guard correct && recognized else { continue }
            verified += 1
            print("PASS \(label)")
        }
        _ = await (english, chinese)
        let total = 2 * Sample.allCases.count
        print("Speech → ASR + automatic direction: \(transcribed)/\(total) passed")
        print("Speech → ASR → translation: \(verified)/\(total) passed")
        return !extra && verified == total
    }


    // Cancellation alone cannot unblock a stalled system service.
    private static func timed<T>(_ label: String, seconds: Int = 12, operation: @escaping @Sendable () async throws -> T) async -> T? {
        let (stream, completion) = AsyncThrowingStream<T, Error>.makeStream()
        let request = Task.detached {
            do { completion.yield(try await operation()); completion.finish() }
            catch { completion.finish(throwing: error) }
        }
        let deadline = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            completion.finish(throwing: Unverified("timed out after \(seconds) s"))
        }
        defer { request.cancel(); deadline.cancel() }
        var iterator = stream.makeAsyncIterator()
        do { return try await iterator.next() }
        catch {
            print("UNVERIFIED \(label):", error.localizedDescription)
            return nil
        }
    }

    private static func relevant(_ locale: Locale) -> Bool {
        ["en", "zh"].contains(locale.language.languageCode?.identifier)
    }

    private static func checkTranslation(_ from: Tongue, _ to: Tongue) async -> Bool {
        let name = "\(from.short) → \(to.short)"
        return await timed("\(name) translation status") {
            let status = await TranslationProvider.status(from: from, to: to)
            guard status == .installed else { throw Unverified("translation pair not installed (\(status))") }
            return true
        } ?? false
    }

    private static func translate(_ text: String, _ direction: Direction, label: String) async -> String? {
        await timed("\(label) translation") {
            let session = TranslationProvider.installed(from: direction.from, to: direction.to)
            defer { session.cancel() }
            guard !session.canRequestDownloads, await session.isReady else {
                throw Unverified("installed translation session unavailable")
            }
            return try await session.translate(text).targetText
        }
    }

    private static func synthesize(_ sentence: String, language: Tongue) async throws -> [AVAudioPCMBuffer] {
        guard let voice = AVSpeechSynthesisVoice.speechVoices().first(where: {
            $0.identifier.hasPrefix("com.apple.voice.compact.") && $0.language == language.rawValue
        }) else { throw Unverified("no resident system voice") }
        let utterance = AVSpeechUtterance(string: sentence)
        utterance.voice = voice
        let synth = AVSpeechSynthesizer()
        defer { withExtendedLifetime(synth) {} }
        let (stream, feed) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        synth.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                feed.finish()
                return
            }
            feed.yield(pcm)
        }
        var audio = [AVAudioPCMBuffer]()
        for await chunk in stream { audio.append(chunk) }
        let frames = audio.reduce(0) { $0 + Int($1.frameLength) }
        guard frames > 0 else { throw Unverified("system voice returned no audio") }
        print("TTS \(voice.identifier): \(frames) frames")
        return audio
    }

}
#endif
