#if RECOGNITION_TESTS
import AVFoundation
import CoreMedia
import Foundation

@main
enum RecognitionTests {
    static func main() async throws {
        let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false)!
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
        let dual = try SpeechRoutes([.mic: zh, .system: en])
        precondition(dual.channels.map(\.channel) == [.system, .mic])
        precondition(dual.channels.map(\.locale) == [en, zh])
        precondition(dual.languages == [en, zh])
        let swapped = try SpeechRoutes([.system: zh, .mic: en])
        precondition(swapped.channels.map(\.locale) == [zh, en])
        let same = try SpeechRoutes([.system: en, .mic: en])
        precondition(same.languages == [en] && same.channels.count == 2)
        let single = try SpeechRoutes([.mic: zh])
        precondition(single.channels.map(\.channel) == [.mic] && single.languages == [zh])
        let es = Locale(identifier: "es-ES")
        let reserved = [Locale(identifier: "zh-Hans-CN"), Locale(identifier: "en_US")]
        precondition(dual.idleReservation(in: reserved) == nil)
        precondition(dual.idleReservation(in: reserved + [es]) == es)
        precondition(dual.idleReservation(in: []) == nil)

        let completed = await SpeechShutdown.wait(upTo: .seconds(2)) {}
        precondition(completed)
        let rejected = await SpeechShutdown.wait(upTo: .seconds(2)) { throw CancellationError() }
        precondition(!rejected)
        // Simulate services that do not observe Swift cancellation.
        let start = ContinuousClock.now
        let stalled = await SpeechShutdown.wait(upTo: .milliseconds(20)) {
            await withCheckedContinuation { completion in
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { completion.resume() }
            }
        }
        precondition(!stalled && ContinuousClock.now - start < .seconds(1))

        let pipeline = SpeechPipeline()
        do {
            try await pipeline.prepare(locales: [:], onText: { _, _, _ in }, onError: { _ in })
            preconditionFailure("Empty locale map accepted")
        } catch { precondition(error.localizedDescription.contains("来源")) }
        do {
            try await pipeline.prepare(locale: Locale(identifier: "en_US"), channels: [],
                                       onText: { _, _, _ in }, onError: { _ in })
            preconditionFailure("Unexpected empty pipeline")
        } catch { precondition(error.localizedDescription.contains("来源")) }
        let cancelled = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await pipeline.prepare(locales: [.mic: zh, .system: en],
                                       onText: { _, _, _ in preconditionFailure("Cancelled text callback") },
                                       onError: { _ in preconditionFailure("Cancelled error callback") })
        }
        do {
            try await cancelled.value
            preconditionFailure("Cancelled setup accepted")
        } catch is CancellationError {}
        await pipeline.finish()
        await pipeline.cancel()
        print("PASS speech routes: two languages, swap, shared assets, independent channels, cancellation, bounded shutdown")
        print("Recognition offline tests passed")
    }
}
#endif
