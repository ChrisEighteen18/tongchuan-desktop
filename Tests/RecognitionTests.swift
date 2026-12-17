#if RECOGNITION_TESTS
import AVFoundation
import CoreMedia
import Foundation
import Speech

@main @MainActor
enum RecognitionTests {
    static func main() async throws {
        var clock = InputClock()
        for i in 0..<40 {
            precondition(clock.add(duration:0.2, at:Double(i)*0.2))
        }
        for i in 0..<8 { _ = clock.add(duration:0.2, at:8 + Double(i)*0.03) }
        precondition(!clock.add(duration:0.2, at:8.3))
        precondition(clock.add(duration:0.2, at:10))
        var burst = InputClock()
        for _ in 0..<5 { _ = burst.add(duration:0.2, at:0) }
        precondition(!burst.add(duration:0.2, at:0.2))
        // No idle gap after a callback burst. Pause detection must recover
        // during continuous speech and remain available for a full hour.
        for i in 2...18_000 {
            let ready = burst.add(duration:0.2, at:Double(i)*0.2)
            if i >= 20 { precondition(ready) }
        }
        for i in 1...1_000 {
            let ready = burst.add(duration:0.2, at:3_600 + Double(i)*0.03)
            if i >= 3 { precondition(!ready) }
        }
        var large = InputClock()
        precondition(!large.add(duration:1, at:0))
        let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false)!
        for format in [target, AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!] {
            var detector = SpeechPauseDetector()
            func feed(_ frames: Int, active: Bool) -> CMTime? {
                let n = AVAudioFrameCount(frames)
                let b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:n)!
                b.frameLength = n
                b.floatChannelData?[0].initialize(repeating:active ? 0.1 : 0,count:frames)
                b.int16ChannelData?[0].initialize(repeating:active ? 3000 : 0,count:frames)
                return detector.consume(b)
            }
            precondition(feed(16000,active:false) == nil)
            precondition(feed(320,active:true) == nil)
            precondition(feed(16000,active:false) == nil)
            precondition(feed(8000,active:true) == nil)
            precondition(feed(4800,active:false) == nil)
            precondition(feed(8000,active:true) == nil)
            let cutoff = feed(11001,active:false)
            precondition(abs((cutoff?.seconds ?? 0) - 3.76) < 0.001)
            precondition(feed(32000,active:false) == nil)
            precondition(detector.isSilent(start:4.5,end:5.9))
            precondition(detector.isSilent(start:0.1,end:0.8))
            precondition(!detector.isSilent(start:2.25,end:3.18))
            precondition(!detector.isSilent(start:3.20,end:4.7))
            precondition(!detector.isSilent(start:1.0,end:1.1))
        }
        print("PASS speech pause boundaries: Int16, Float32, silence, short click, internal and final gap")
        let converter = SpeechPCMConverter(target: target)
        for (rate, channels, chunk) in [(48000, 1, 480), (44100, 2, 512), (48000, 2, 1024), (16000, 1, 160)] {
            let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: AVAudioChannelCount(channels))!
            var total = 0, count = 0, peak = 0
            while total < rate {
                let length = min(chunk, rate - total)
                let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length))!
                source.frameLength = AVAudioFrameCount(length)
                for i in 0..<length {
                    let sample = Float(0.4 * sin(2 * Double.pi * 440 * Double(i+total) / Double(rate)))
                    for channel in 0..<channels { source.floatChannelData![channel][i] = sample }
                }
                total += length
                if let output = try converter.convert(source) {
                    precondition(output.format == target)
                    count += Int(output.frameLength)
                    for i in 0..<Int(output.frameLength) { peak = max(peak, abs(Int(output.int16ChannelData![0][i]))) }
                }
            }
            if let tail = try converter.flush() { count += Int(tail.frameLength) }
            precondition(abs(count - 16_000) < 60 && peak > 5500 && peak < 18000,
                         "\(rate) Hz / \(channels) ch: \(count) frames / peak \(peak)")
            print("\(rate) Hz / \(channels) ch → \(count) frames / peak \(peak)")
        }
        let direct = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 10)!
        let empty = try converter.convert(direct)
        precondition(empty == nil)
        direct.frameLength = 10
        let passthrough = try converter.convert(direct)
        precondition(passthrough === direct)

        var filter = SpeechResultFilter()
        let end = CMTime(value: 1, timescale: 1)
        precondition(filter.accept(text: "你好", end: end, final: false))
        precondition(!filter.accept(text: "你好", end: end, final: false))
        precondition(filter.accept(text: "你好！", end: end, final: true))
        precondition(!filter.accept(text: "你好！", end: end, final: true))
        precondition(!filter.accept(text: "你好", end: end, final: false))
        precondition(filter.accept(text: "你好！", end: end + end, final: true))

        // Concurrent channels may have identical time codes but independent languages.
        var computer = SpeechResultFilter(), microphone = SpeechResultFilter()
        precondition(computer.accept(text: "Hello", end: end, final: false))
        precondition(microphone.accept(text: "你好", end: end, final: false))
        precondition(!microphone.accept(text: "", end: end, final: false))
        precondition(microphone.accept(text: "", end: end, final: true))
        precondition(computer.accept(text: "Hello.", end: end, final: true))
        precondition(!microphone.accept(text: "迟到的修订", end: end, final: false))
        precondition(microphone.accept(text: "下一句", end: end + end, final: false))

        let en = Locale(identifier: "en-US"), zh = Locale(identifier: "zh-CN")
        let pair = Direction(from: .en, to: .zh)
        let dual = try SpeechRoutes(channels: [.mic, .system], pair: pair)
        precondition(dual.channels.map(\.channel) == [.system, .system, .mic, .mic])
        precondition(dual.channels.map(\.direction) == [pair, pair.inverse, pair, pair.inverse])
        precondition(dual.languages == [en, zh])
        let same = try SpeechRoutes(channels: [.system, .mic], pair: .init(from: .en, to: .en))
        precondition(same.languages == [en] && same.channels.count == 2)
        for channel in Channel.allCases {
            let single = try SpeechRoutes(channels: [channel], pair: pair)
            precondition(single.channels.map(\.channel) == [channel,channel] && single.languages == [en,zh])
        }
        try await decisions(pair)
        let es = Locale(identifier: "es-ES")
        let reserved = [Locale(identifier: "zh-Hans-CN"), Locale(identifier: "en_US")]
        precondition(dual.idleReservation(in: reserved) == nil)
        precondition(dual.idleReservation(in: reserved + [es]) == es)
        precondition(dual.idleReservation(in: []) == nil)

        let completed = await ServiceDeadline.wait(upTo: .seconds(2)) {}
        precondition(completed)
        let rejected = await ServiceDeadline.wait(upTo: .seconds(2)) { throw CancellationError() }
        precondition(!rejected)
        // Simulate services that do not observe Swift cancellation.
        let start = ContinuousClock.now
        let stalled = await ServiceDeadline.wait(upTo: .milliseconds(20)) {
            await withCheckedContinuation { completion in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { completion.resume() }
            }
        }
        precondition(!stalled && ContinuousClock.now - start < .seconds(1))

        let pipeline = SpeechPipeline()
        do {
            try await pipeline.prepare(channels: [], pair: pair,
                                       onText: { _, _, _, _ in }, onError: { _ in })
            preconditionFailure("Unexpected empty pipeline")
        } catch { precondition(error.localizedDescription.contains("来源")) }
        let cancelled = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await pipeline.prepare(channels: [.mic, .system], pair: pair,
                                       onText: { _, _, _, _ in preconditionFailure("Cancelled text callback") },
                                       onError: { _ in preconditionFailure("Cancelled error callback") })
        }
        do {
            try await cancelled.value
            preconditionFailure("Cancelled setup accepted")
        } catch is CancellationError {}
        await pipeline.finish()
        await pipeline.cancel()
        print("PASS speech routes: bidirectional per source, shared assets, independent channels, cancellation, bounded shutdown")
        print("Recognition offline tests passed")
    }

    private static func decisions(_ forward: Direction) async throws {
        let reverse = forward.inverse
        func sample(_ direction: Direction, _ start: Double, _ end: Double,
                    _ text: String, _ score: Double?, _ final: Bool = true) -> SpeechChoice {
            SpeechChoice(model: direction, text: text, start: start, end: end, final: final, confidence: score)
        }
        var observed: [SpeechChoice] = []
        let computer = SpeechArbiter(pair: forward) { observed.append($0) }
        var micLines: [SpeechChoice] = []
        let mic = SpeechArbiter(pair: forward) { micLines.append($0) }
        // Compare ASR evidence instead of trusting which recognizer reported first.
        computer.accept(sample(forward, 0.1, 1.1, "Don't see", 0.23, false))
        computer.accept(sample(reverse, 0.1, 1.15, "东西", 0.98))
        mic.accept(sample(reverse, 0.0, 1.15, "嗨", 0.30))
        precondition(micLines.isEmpty, "First weak final flashed before its competitor")
        mic.accept(sample(forward, 0.0, 1.16, "Hello", 0.92))
        computer.accept(sample(forward, 0.1, 1.12, "Don't see.", 0.31))
        precondition(observed.filter(\.final).map(\.text) == ["东西"])
        precondition(micLines.filter(\.final).map(\.direction) == [forward])
        // Ignore late duplicate results and allow identical phrases at new audio times.
        computer.accept(sample(forward, 0.1, 1.23, "late", 1))
        computer.accept(sample(forward, 1.3, 2.3, "Hello!", 0.99))
        computer.accept(sample(reverse, 1.32, 2.29, "哈喽", 0.48))
        computer.accept(sample(reverse, 2.4, 3.2, "哈喽", 0.48))
        computer.accept(sample(forward, 2.4, 3.2, "Hello!", 0.99))
        // A monolingual model can return a sentence written in the other language.
        computer.accept(sample(forward, 3.5, 4.9, "下周三开会", nil))
        computer.flush()
        precondition(observed.filter(\.final).map(\.text) == ["东西","Hello!","Hello!","下周三开会"])
        precondition(observed.filter(\.final).map(\.direction) == [reverse, forward, forward, reverse])
        // A lone final should not wait forever, even if the competing model is silent.
        mic.accept(sample(reverse, 1.3, 2.0, "明天见。", 0.8, false))
        mic.accept(sample(reverse, 1.3, 2.0, "", nil))
        try await Task.sleep(for: .milliseconds(600))
        precondition(micLines.filter(\.final).map(\.text) == ["Hello","明天见。"])
        mic.accept(sample(forward, 2.1, 4.0, "Don't cut the end", 0.98, false))
        mic.flush()
        mic.flush()
        precondition(micLines.filter(\.final).map(\.text).last == "Don't cut the end")
        precondition(micLines.filter(\.final).count == 3)

        let one = Direction(from: .en, to: .en)
        var direct: [SpeechChoice] = []
        let transcribe = SpeechArbiter(pair: one) { direct.append($0) }
        transcribe.accept(sample(one, 1.0, 2.0, "Final", 0.9))
        precondition(direct.count == 1 && direct[0].final && direct[0].direction == one)

        var part = AttributedString("first")
        part.transcriptionConfidence = 0.9
        part.audioTimeRange = CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1))
        var rest = AttributedString(" second")
        rest.transcriptionConfidence = 0.5
        rest.audioTimeRange = CMTimeRange(start: CMTime(value: 1, timescale: 1), duration: CMTime(value: 3, timescale: 1))
        let weighted = SpeechChoice(model: forward, transcript: part + rest, range: .zero, final: true)
        precondition(weighted.start == 0 && weighted.end == 4 && abs((weighted.confidence ?? 0) - 0.6) < 0.001)
        let suffix = weighted.after(1)
        precondition(suffix?.text == "second" && suffix?.start == 1 && suffix?.end == 4)
        precondition(weighted.after(4) == nil)

        // The faster model can deliver the *next* phrase before its peer has
        // finalized the previous phrase. Neither speed nor source decides the winner.
        var turns: [SpeechChoice] = []
        let staggered = SpeechArbiter(pair: forward) { if $0.final { turns.append($0) } }
        for i in 0..<24 {
            let t = Double(i * 2)
            let fast = i.isMultiple(of: 2) ? forward : reverse
            let slow = fast.inverse
            let a = slow == forward ? "Good morning" : "大家早安"
            let b = fast == forward ? "See you" : "下午见"
            staggered.accept(sample(fast, t, t + 0.90, "wrong", 0.21))
            staggered.accept(sample(fast, t + 1.01, t + 1.95, b, 0.98))
            staggered.accept(sample(slow, t + 0.02, t + 0.88, a, 0.95, false))
            staggered.accept(sample(slow, t + 0.02, t + 0.96, a, 0.95))
            staggered.accept(sample(slow, t + 1, t + 1.97, "wrong", 0.32))
            precondition(turns.count == (i + 1) * 2)
            precondition(turns.suffix(2).map(\.text) == [a, b])
            precondition(turns.suffix(2).map(\.direction) == [slow, fast])
        }
        var segments: [SpeechChoice] = []
        let continuous = SpeechArbiter(pair: forward) { if $0.final { segments.append($0) } }
        continuous.accept(sample(reverse, 0, 0.5, "很", 0.66))
        continuous.accept(sample(reverse, 0.55, 1.5, "好", 0.56))
        continuous.accept(sample(forward, 0, 1.6, "Getting started", 0.9))
        continuous.accept(sample(forward, 1.65, 2.4, "Next", 0.85))
        continuous.accept(sample(reverse, 1.65, 2.4, "内", 0.3))
        continuous.flush()
        precondition(segments.map(\.text) == ["Getting started","Next"])
        let delayed = SpeechArbiter(pair: forward, grace: .milliseconds(25)) { if $0.final { segments.append($0) } }
        delayed.accept(sample(forward, 0.0, 1.2, "Today", 0.9))
        try await Task.sleep(for: .milliseconds(80))
        delayed.accept(sample(reverse, 0.0, 1.25, "too late", 0.8))
        delayed.accept(sample(reverse, 1.3, 1.8, "明天", 0.98))
        delayed.flush()
        precondition(segments.suffix(2).map(\.text) == ["Today", "明天"])
        // Actual speech models may return three consecutive turns in one result,
        // while the other recognizer splits each turn differently or omits a turn.
        func word(_ value: String, _ start: Int64, _ end: Int64, _ confidence: Double) -> AttributedString {
            var token = AttributedString(value)
            token.audioTimeRange = CMTimeRange(start: CMTime(value: start, timescale: 100),
                                               end: CMTime(value: end, timescale: 100))
            token.transcriptionConfidence = confidence
            return token
        }
        // The two models disagree about the first boundary by 180 ms.
        // The Chinese model can initially cover both of the next two turns
        // before splitting them, or arrive after both English finals.
        for order in ["aggregate", "late", "normal"] {
            var values = [SpeechChoice]()
            let crossing = SpeechArbiter(pair: forward) { if $0.final { values.append($0) } }
            let first = "Welcome to today's meeting."
            let third = "Please do not cancel the meeting."
            crossing.accept(sample(forward, 0, 1.98, first, 0.966))
            crossing.flush()
            crossing.accept(sample(forward, 5.70, 8.70, third, 0.960))
            if order == "late" { crossing.flush() }
            if order == "aggregate" {
                crossing.accept(sample(reverse, 1.80, 8.82, "欢迎参加今天的会议 Please", 0.80, false))
            }
            crossing.accept(sample(reverse, 0, 1.8, "Welcome to todays meeting", 0.905))
            let chinese = word("欢",180,196,0.953) + word("迎参加今天的会议。",196,498,0.953)
            crossing.accept(SpeechChoice(model: reverse, transcript: chinese, range: .zero, final: true))
            crossing.accept(sample(reverse, 5.88, 8.82, "Please do not cancel the meeting。", 0.868))
            crossing.flush()
            let chronological = values.sorted { $0.start < $1.start }
            precondition(chronological.map(\.text) == [first, "欢迎参加今天的会议。", third] &&
                         chronological.map(\.direction) == [forward, reverse, forward],
                         "Missing intervening sentence (\(order)): \(chronological.map(\.text))")
        }
        print("PASS overlapping bilingual boundaries: aggregate revision, delayed final and normal order")
        let block = word("Document ready.", 0, 195, 0.91)
            + word("稿件", 301, 361, 0.94) + word("写好了。", 362, 489, 0.95)
            + word(" No, reschedule.", 510, 829, 0.86)
        let split = SpeechChoice.fragments(model: reverse, transcript: block, range: .zero, final: true)
        precondition(split.map(\.text) == ["Document ready.", "稿件写好了。", "No, reschedule."])
        var ordered = [SpeechChoice]()
        let aggregate = SpeechArbiter(pair: forward) { if $0.final { ordered.append($0) } }
        aggregate.accept(sample(forward, 0, 1.98, "Document ready.", 0.985))
        aggregate.accept(sample(forward, 5.1, 8.4, "No, reschedule.", 0.988))
        let provisional = SpeechChoice.fragments(model: reverse, transcript: block, range: .zero, final: false)
        for fragment in provisional + split { aggregate.accept(fragment) }
        aggregate.accept(sample(forward, 9.1, 11, "Low confidence sound", 0.32))
        aggregate.accept(sample(forward, 11.7, 14, "More notes.", 0.99))
        let next = word("继续讨论。", 910, 1110, 0.97) + word(" More notes.", 1170, 1400, 0.71)
        for part in SpeechChoice.fragments(model: reverse, transcript: next, range: .zero, final: true) {
            aggregate.accept(part)
        }
        aggregate.flush()
        precondition(ordered.map(\.text) == ["Document ready.", "稿件写好了。", "No, reschedule.", "继续讨论。", "More notes."])
        precondition(ordered.map(\.direction) == [forward, reverse, forward, reverse, forward])
        // A second recognizer may finalize a whole block several seconds later.
        // Fill gaps that were never covered, but reject revisions of committed words.
        var recovered = [SpeechChoice]()
        let gaps = SpeechArbiter(pair: forward) { if $0.final { recovered.append($0) } }
        gaps.accept(sample(forward, 0, 2, "First.", 0.98))
        gaps.flush()
        gaps.accept(sample(forward, 5.7, 8.7, "Third.", 0.98))
        gaps.flush()
        gaps.accept(sample(forward, 12.3, 15.42, "Fifth.", 0.98))
        gaps.flush()
        gaps.accept(sample(forward, 16.2, 18, "Next", 0.60, false))
        gaps.accept(sample(reverse, 0, 1.95, "Duplicate", 0.99))
        gaps.accept(sample(reverse, 3.0, 5.3, "第二句。", 0.96))
        gaps.accept(sample(reverse, 5.73, 8.8, "Duplicate", 0.99))
        gaps.accept(sample(reverse, 10.08, 11.58, "第四句。", 1.0))
        gaps.accept(sample(reverse, 10.08, 11.58, "Duplicate", 1.0))
        gaps.accept(sample(reverse, 12.66, 15.78, "Duplicate", 0.88))
        gaps.accept(sample(forward, 16.2, 19, "Next sentence.", 0.97))
        gaps.flush()
        precondition(recovered.sorted { $0.start < $1.start }.map(\.text) ==
                     ["First.", "第二句。", "Third.", "第四句。", "Fifth.", "Next sentence."])
        // A word can straddle an earlier model's end, with no punctuation or
        // annotated pause. Preserve the first glyph of the following language.
        let joined = word("Start tomorrow", 0, 174, 0.84) + word("明", 174, 295, 0.96)
            + word("天开始。", 296, 437, 0.95)
        let bilingual = SpeechChoice.fragments(model: reverse, transcript: joined, range: .zero, final: true)
        precondition(bilingual.map(\.text) == ["Start tomorrow","明天开始。"])
        precondition(bilingual[1].after(1.98)?.text == "明天开始。")
        var deduplicated = [SpeechChoice]()
        let skewed = SpeechArbiter(pair: forward) { if $0.final { deduplicated.append($0) } }
        let original = "Please prepare 12 copies of the report."
        skewed.accept(sample(forward, 12.30, 15.42, original, 0.985))
        skewed.flush()
        let overlap = word("Please prepare2l cope of the",1266,1524,0.82) + word(" report。",1524,1578,0.81)
        skewed.accept(SpeechChoice(model: reverse, transcript: overlap, range: .zero, final: true))
        skewed.flush()
        precondition(deduplicated.map(\.text) == [original], "A late model duplicated the last word")
        let followUp = overlap + word(" Report again.",1580,1780,0.94)
        skewed.accept(SpeechChoice(model: forward, transcript: followUp, range: .zero, final: true))
        skewed.flush()
        precondition(deduplicated.map(\.text) == [original,"Report again."],
                     "A legitimate repetition after the boundary disappeared")
        print("PASS duplicate final token with 360 ms of clock skew and independent repeated speech")
        var updates = [SpeechChoice]()
        let reviser = SpeechArbiter(pair: forward) { if $0.final { updates.append($0) } }
        reviser.accept(sample(forward, 0, 3.05, "Weak phonetic rendering", 0.46))
        reviser.flush()
        reviser.accept(sample(forward, 3.5, 7, "Clear speech", 0.94))
        reviser.flush()
        reviser.accept(sample(reverse, 0.4, 2.8, "重叠的内容", 0.63))
        reviser.accept(sample(reverse, 3.6, 6.9, "不应该覆盖", 0.99))
        precondition(updates.count == 2)
        reviser.accept(sample(reverse, 0.4, 2.8, "下周五前安排好", 0.98))
        precondition(updates.count == 3 && updates.last?.replacing == 0...3.05 &&
                     updates.last?.direction == reverse && updates.last?.text == "下周五前安排好")
        var corrected = [SpeechChoice]()
        let alternate = SpeechArbiter(pair: forward) { if $0.final { corrected.append($0) } }
        let negation = "Please do not cancel the meeting."
        alternate.accept(sample(reverse, 5.8, 8.8, "Please cancel the meeting.", 0.826))
        alternate.flush()
        alternate.accept(sample(forward, 5.8, 8.8, "........", nil))
        alternate.accept(sample(forward, 7.8, 8.8, "Meeting", 1))
        alternate.accept(sample(forward, 5.82, 8.78, negation, 0.95))
        precondition(corrected.count == 2 && corrected.last?.text == negation &&
                     corrected.last?.replacing == 5.8...8.8)
        alternate.accept(sample(reverse, 5.82, 8.78, "请取消会议", 1))
        precondition(corrected.count == 2, "A late conflicting model overwrote a strong native final")
        var revisions = [SpeechChoice]()
        let projected = SpeechArbiter(pair: one) { if $0.final { revisions.append($0) } }
        let hypothesis = word("Please cancel the meeting.",0,300,0.94) + word(" Next",365,405,0.94)
        let parts = SpeechChoice.fragments(model: one, transcript: hypothesis, range: .zero, final: false)
        precondition(parts.count == 2 && parts[0].final && !parts[0].recognizerFinal)
        parts.forEach { projected.accept($0) }
        projected.accept(sample(one, 0, 3, negation, 0.94))
        projected.accept(sample(one, 0, 3, "Late duplicate", 1))
        projected.flush()
        precondition(revisions.map(\.text) == ["Please cancel the meeting.",negation,"Next"] &&
                     revisions[1].replacing == 0...3)
        print("PASS burst recovery, delayed native negation and same-model final correction")
        print("PASS overlapping speech: first glyph retained, reliable alternate corrects only weak results")
        print("PASS late words fill missing intervals without duplicating committed turns")
        print("PASS variable-length bilingual blocks: timed words, punctuation, missing turns, partial revisions")
        print("PASS staggered recognition: 48 alternating phrases, late finals, different segmentation, timed suffix")
        print("PASS speech decisions: timed confidence, language evidence, turn reversal, duplicate finals, missing model response and tail")
    }
}
#endif
