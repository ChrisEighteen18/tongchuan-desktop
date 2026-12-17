#if QUALITY_APP
import SwiftUI
import Speech
import Translation

// Regular macOS app lifecycle, with the same provider and language settings
// as the desktop client. Nothing is captured from the user's devices.
@MainActor final class QualityReport: ObservableObject {
    static let shared = QualityReport()
    @Published var result = "中英双向语音验收"
    @Published var lines = ["只用固定测试句和合成语音，不访问麦克风或电脑声音。"]
    @Published var busy = false
    @Published var config: TranslationSession.Configuration?
    private var pending: [Direction] = []
    func append(_ text: String) { lines.append(text) }

    @discardableResult func run(realtime: Bool) async -> Bool {
        guard !busy else { return false }
        busy = true
        lines = []
        result = realtime ? "正在实时检查本机中英互译" : "正在加速检查本机中英互译"
        let success = await DeviceProbe.run(realtime:realtime)
        result = success ? "8 项中英合成语音检查通过" : "检查未通过，请查看下方结果"
        busy = false
        return success
    }

    #if QUALITY_BATCH
    private var started = false
    func batch() async {
        guard !started else { return }
        started = true
        let output = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("stream-check.log")
        var log = ""
        func save(_ entry: String) throws {
            log += entry + "\n"
            try log.write(to:output,atomically:true,encoding:.utf8)
        }
        do {
            try save("Synthetic speech test. No audio capture. " + Date().ISO8601Format())
            await prepare()
            while busy { try await Task.sleep(for:.milliseconds(100)) }
            try save(lines.joined(separator:"\n"))
            var passed = 0
            for realtime in [false, true, false, true] {
                try save(realtime ? "REALTIME" : "ACCELERATED")
                if await run(realtime:realtime) { passed += 1 }
                await Task.yield()
                try save(result + "\n" + lines.joined(separator:"\n"))
            }
            try save("Completed: \(passed)/4 rounds passed")
            NSApplication.shared.terminate(nil)
        } catch {
            result = error.localizedDescription
        }
    }
    #endif

    func prepare() async {
        guard !busy else { return }
        busy = true
        result = "正在准备中英系统语言包"
        lines = ["按系统提示授权下载。结束后可重新检查。"]
        let pair = Direction(from:.en,to:.zh)
        pending = [pair,pair.inverse]
        for lang in [Tongue.en, .zh] {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo:lang.speechLocale) else {
                append("不支持语音识别 " + lang.rawValue)
                continue
            }
            var preset = SpeechTranscriber.Preset.progressiveTranscription
            preset.attributeOptions.formUnion([.transcriptionConfidence, .audioTimeRange])
            let module = SpeechTranscriber(locale:locale, preset:preset)
            append("语音 \(locale.identifier) · \(await AssetInventory.status(forModules:[module]))")
            do {
                if await AssetInventory.status(forModules:[module]) != .installed {
                    let request = try await AssetInventory.assetInstallationRequest(supporting:[module])
                    try await request?.downloadAndInstall()
                }
                append("语音 \(locale.identifier) · \(await AssetInventory.status(forModules:[module]))")
            } catch { append(error.localizedDescription) }
        }
        await next()
    }

    func next() async {
        while !pending.isEmpty {
            let pair = pending.removeFirst()
            let status = await TranslationProvider.status(from:pair.from,to:pair.to)
            append("翻译 \(pair.from.short) → \(pair.to.short) · \(status)")
            if status == .supported {
                config = TranslationProvider.configuration(for:pair)
                return
            }
        }
        result = "准备流程已结束，请运行检查"
        busy = false
    }

    func prepareTranslation(_ session: TranslationSession) async {
        guard config != nil else { return }
        do {
            try await session.prepareTranslation()
            append("系统翻译资源已就绪")
            config = nil
            Task { await self.next() }
        } catch {
            append(error.localizedDescription)
            result = "语言包未就绪"
            config = nil
            busy = false
        }
    }
}

@main struct QualityApp: App {
    @StateObject private var report = QualityReport.shared
    var body: some Scene {
        Window("LingoWave · 语音和翻译验收", id:"quality") {
            VStack(alignment: .leading, spacing: 14) {
                Text(report.result).font(.title2.bold())
                ScrollView {
                    Text(report.lines.joined(separator: "\n"))
                        .textSelection(.enabled).font(.system(.callout, design: .monospaced))
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                HStack {
                    #if !QUALITY_BATCH
                    Button("准备系统语言包…") { Task { await report.prepare() } }.disabled(report.busy)
                    Button("加速检查") { Task { await report.run(realtime:false) } }.disabled(report.busy)
                    Button("实时检查") { Task { await report.run(realtime:true) } }.disabled(report.busy)
                    #endif
                    Spacer()
                    Button("关闭") { NSApplication.shared.terminate(nil) }
                }
            }
            .padding(22).frame(minWidth:680,minHeight:450)
            #if QUALITY_BATCH
            .task { await report.batch() }
            #endif
            .translationTask(report.config) { session in await report.prepareTranslation(session) }
        }.defaultSize(width:780,height:620)
    }
}
#endif
