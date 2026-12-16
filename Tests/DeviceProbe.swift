#if DEVICE_PROBE
import AVFoundation
import CoreMedia
import Foundation
import Speech
import Translation

// No capture, downloads, files, or authorization requests. Only system voices and fixed test strings.
private protocol ProbeText: SpeechModuleResult { var text: AttributedString { get } }
extension SpeechTranscriber.Result: ProbeText {}
extension DictationTranscriber.Result: ProbeText {}

@main
enum DeviceProbe {
    static func main() async {
        setbuf(stdout, nil)
        alarm(60)
        let speech = await SpeechTranscriber.installedLocales.filter(relevant)
        let dictation = await DictationTranscriber.installedLocales.filter(relevant)
        print("SpeechTranscriber available:", SpeechTranscriber.isAvailable)
        print("SpeechTranscriber installed (en, zh):", speech.map(\.identifier))
        print("DictationTranscriber installed (en, zh):", dictation.map(\.identifier))
        async let english:Void = translation(from:.en,to:.zh,text:"Good morning. Welcome to the meeting.")
        async let chinese:Void = translation(from:.zh,to:.en,text:"大家早上好，欢迎参加今天的会议。")
        _ = await (english,chinese)
        for (language, locale, sentence) in [("en", "en-US", "Good morning. Welcome to the meeting."),
                                             ("zh", "zh-CN", "大家早上好，欢迎参加今天的会议。")] {
            let matches: (Locale) -> Bool = { $0.language.languageCode?.identifier == language &&
                $0.region == Locale(identifier: locale).region }
            if SpeechTranscriber.isAvailable, let installed = speech.first(where: matches) {
                await transcribe(SpeechTranscriber(locale: installed, preset: .progressiveTranscription),
                                 voiceLocale: locale, sentence: sentence)
            } else if let installed = dictation.first(where: matches) {
                await transcribe(DictationTranscriber(locale: installed, preset: .progressiveLongDictation),
                                 voiceLocale: locale, sentence: sentence)
            } else {
                print("SKIP \(locale) ASR: no installed model for this locale")
            }
        }
        alarm(0)
    }

    // System translation services may not answer a sandboxed command-line process.
    // Independent tasks allow the ASR probes to continue even if XPC ignores cancellation.
    private static func withTimeout<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T? {
        let (stream, completion) = AsyncStream<T>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let request = Task { completion.yield(await operation()); completion.finish() }
        let deadline = Task {
            try? await Task.sleep(for: .seconds(12))
            completion.finish()
        }
        defer { request.cancel(); deadline.cancel() }
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }

    static func relevant(_ locale: Locale) -> Bool {
        ["en", "zh"].contains(locale.language.languageCode?.identifier)
    }

    static func translation(from:Tongue,to:Tongue,text:String) async {
        let source = from.translationLanguage, target = to.translationLanguage
        let name = from.short + " → " + to.short
        guard let status = await withTimeout({ await LanguageAvailability().status(from:source,to:target) }) else {
            print("SKIP translation: \(name) status timed out after 12 s")
            return
        }
        print("Translation \(name):", status)
        guard status == .installed else { print("SKIP translation: \(name) pair not installed"); return }
        let result = await withTimeout {
            let session = TranslationSession(installedSource:source,target:target)
            defer {session.cancel()}
            guard !session.canRequestDownloads, await session.isReady else {
                return "SKIP translation: \(name) not ready"
            }
            do {return "Translation \(name): " + (try await session.translate(text)).targetText}
            catch {return "Translation \(name) error: \((error as NSError).domain) \((error as NSError).code)"}
        }
        print(result ?? "SKIP translation: \(name) service timed out")
    }

    private static func transcribe<M: SpeechModule>(_ module: M, voiceLocale: String, sentence: String) async
    where M.Result: ProbeText {
        guard await AssetInventory.status(forModules: [module]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            print("SKIP \(voiceLocale) ASR: model unavailable")
            return
        }
        guard let voice = AVSpeechSynthesisVoice.speechVoices().first(where: {
            $0.identifier.hasPrefix("com.apple.voice.compact.") && $0.language == voiceLocale
        }) else {
            print("SKIP \(voiceLocale) ASR: no resident compact system voice")
            return
        }
        let utterance = AVSpeechUtterance(string: sentence)
        utterance.voice = voice
        let synth = AVSpeechSynthesizer()
        defer { withExtendedLifetime(synth) {} }
        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(256))
        let analyzer = SpeechAnalyzer(modules: [module])
        let converter = SpeechPCMConverter(target: format)
        let results = module.results
        let collector = Task {
            var final = "", updates = 0
            for try await result in results {
                if result.isFinal { final += String(result.text.characters) } else { updates += 1 }
            }
            return (final, updates)
        }
        do {
            try await analyzer.prepareToAnalyze(in: format)
            synth.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    if let tail = try? converter.flush() { feed.yield(AnalyzerInput(buffer: tail)) }
                    feed.finish()
                    return
                }
                if let sample = try? converter.convert(pcm) { feed.yield(AnalyzerInput(buffer: sample)) }
            }
            guard let end = try await analyzer.analyzeSequence(input) else {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                print("SKIP \(voiceLocale) ASR: TTS returned no audio")
                return
            }
            try await analyzer.finalizeAndFinish(through: end)
            let (text, updates) = try await collector.value
            print("\(voiceLocale) \(M.self) volatile updates \(updates), final transcript:", text)
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            print("\(voiceLocale) ASR error:", (error as NSError).domain, (error as NSError).code)
        }
    }
}
#endif
