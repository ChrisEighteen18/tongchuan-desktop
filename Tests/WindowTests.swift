#if WINDOW_TESTS
import AppKit
import AVFoundation
import SwiftUI

// Deterministic test fixtures only. No microphone, shared audio, downloads or real language models.
@MainActor private final class WindowFixture: AudioInput, Recognizer {
    private var text: (@MainActor (Channel,String,Bool,Direction) -> Void)?
    private var level: (@MainActor (Channel,Double) -> Void)?
    private var sources = Set<Channel>()
    private var selection = Direction(from:.en,to:.zh)
    static let turns = [
        ("Can we start the meeting now?", "我们现在可以开始会议了吗？"),
        ("Yes, everyone is here.", "可以，大家都到齐了。"),
        ("Let’s review the project timeline.", "我们先看一下项目时间表。"),
        ("I’ll share my screen.", "我来共享屏幕。")
    ]
    static var languages: LanguageService {
        let pairs = turns
        return LanguageService(status:{_,_ in .installed},installed:{ from,to in
            { value in
                precondition(from != to)
                for (english,chinese) in pairs {
                    if value == english && from == .en && to == .zh { return chinese }
                    if value == chinese && from == .zh && to == .en { return english }
                }
                preconditionFailure("Unexpected test direction or text")
            }
        })
    }
    func prepare(channels:Set<Channel>, pair:Direction,
                 onText: @escaping @MainActor (Channel,String,Bool,Direction)->Void,
                 onError: @escaping @MainActor (String)->Void) async throws {
        sources = channels
        selection = pair
        text = onText
    }
    func start(channels: Set<Channel>,
               onBuffer: @escaping @Sendable (Channel,AVAudioPCMBuffer)->Void,
               onLevel: @escaping @MainActor (Channel,Double)->Void,
               onError: @escaping @MainActor (String)->Void) async throws {
        if text != nil { precondition(channels == sources) }
        level = onLevel
    }
    func speak(_ turn:Int, via channel:Channel, language:Tongue) {
        precondition(sources.contains(channel) && text != nil && level != nil)
        let direction = language == selection.from ? selection : selection.inverse
        precondition(language == direction.from)
        let pair = Self.turns[turn]
        for mic in sources { level?(mic, mic == channel ? 0.62 : 0) }
        text?(channel,language == .en ? pair.0 : pair.1,true,direction)
    }
    nonisolated func append(_ channel:Channel,_ buffer:AVAudioPCMBuffer) {}
    func stop() async { level = nil }
    func finish() async { text = nil }
    func cancel() async { text = nil }
}

// Exercise the actual application view hierarchy without activating a window or a device.
@main enum WindowTests {
    @MainActor static func main() throws {
        let _ = NSApplication.shared
        NSApp.applicationIconImage = NSImage(contentsOfFile:"Resources/AppIcon.png")
        NSApp.appearance = NSAppearance(named:.aqua)
        let locales = try Data(contentsOf:URL(fileURLWithPath:"Resources/Locales.json"))
        let strings = try JSONDecoder().decode([String:[String]].self,from:locales)
        precondition(!strings.isEmpty && strings.values.allSatisfy { group in
            group.count == Tongue.interfaces.count - 1 && group.allSatisfy { !$0.isEmpty }
        })
        let suite = "io.lingowave.window." + UUID().uuidString
        let u = UserDefaults(suiteName:suite)!
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {u.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:path)}
        let fixture = WindowFixture()
        let m = LiveModel(prefs:u,guest:RecordStore(directory:path),input:fixture,
                          languages:WindowFixture.languages,refineTitle:{_,_ in "项目时间表讨论"},makeRecognizer:{ fixture })
        m.ui = .zh
        let host = NSHostingView(rootView:ProductView().environmentObject(m))
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:1060,height:735),styleMask:[.borderless],backing:.buffered,defer:false)
        w.contentView = host
        w.isReleasedWhenClosed = false
        func waitFor(_ name:String,_ condition:()->Bool) {
            let deadline = Date().addingTimeInterval(4)
            while !condition() && Date() < deadline {
                RunLoop.main.run(until:Date().addingTimeInterval(0.015))
            }
            precondition(condition(), "Timeout at " + name + ": " + (m.issue ?? String(describing:m.phase)))
        }
        func snapshot(_ name:String,view:NSView? = nil) throws {
            let surface = view ?? host
            RunLoop.main.run(until:Date().addingTimeInterval(0.14))
            surface.layoutSubtreeIfNeeded()
            if view == nil {precondition(surface.bounds.width >= 880 && surface.bounds.height >= 588)}
            else {precondition(surface.bounds.width >= 500 && surface.bounds.height > 48)}
            guard let rep = surface.bitmapImageRepForCachingDisplay(in: surface.bounds) else {exit(1)}
            surface.cacheDisplay(in:surface.bounds,to:rep)
            let data = rep.representation(using:.png,properties:[:])!
            if let dir = ProcessInfo.processInfo.environment["PREVIEW_DIR"] {
                try data.write(to:URL(fileURLWithPath:dir).appendingPathComponent(name+".png"))
            }
            print("Window \(name): \(Int(surface.bounds.width))x\(Int(surface.bounds.height)), \(data.count) bytes")
        }
        func overlay(_ name:String, width:CGFloat, locked:Bool, controls:Bool) throws {
            let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:180),
                                 styleMask:[.borderless],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            defer {panel.close()}
            var height:CGFloat = 0
            let caption = FloatingCaptions(model:m,resize:{height = $0},setLock:{_ in},
                                           locked:locked,controls:controls)
            let preview = NSHostingView(rootView:caption)
            preview.sizingOptions = []
            panel.contentView = preview
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
            preview.layoutSubtreeIfNeeded()
            waitFor("measure floating captions") {height > 0}
            panel.setContentSize(NSSize(width:width,height:height.rounded(.up)))
            try snapshot(name,view:preview)
        }
        try snapshot("home")
        m.source = .both
        m.from = .en
        m.to = .zh
        precondition(m.isTwoWay)
        try snapshot("home-both")
        m.testSound()
        waitFor("audio test") {m.phase == .testing}
        try snapshot("home-audio-test")
        m.stopTest()
        waitFor("stop test") {m.idle}
        m.source = .mic
        m.from = .zh
        precondition(!m.isTwoWay)
        try snapshot("home-transcribe")
        m.from = .en
        m.source = .both
        w.appearance = NSAppearance(named:.darkAqua)
        try snapshot("home-dark")
        w.appearance = NSAppearance(named:.aqua)
        m.page = .settings
        try snapshot("settings")
        m.page = .history
        try snapshot("history")
        var example = SessionRecord(title:"Test",source:.both,from:.en,to:.zh)
        let request = example.ingest("Good morning.",channel:.mic,final:true,at:1)!
        example.merge("早上好。",for:request)
        m.select(example)
        try snapshot("details")
        m.page = .home
        m.start()
        waitFor("start") {m.phase == .live}
        fixture.speak(0,via:.system,language:.en)
        waitFor("first translation") {m.latestTranslation == WindowFixture.turns[0].1}
        fixture.speak(1,via:.mic,language:.zh)
        waitFor("first reply") {m.latestTranslation == WindowFixture.turns[1].0}
        precondition(m.current?.isTwoWay == true)
        try snapshot("live-both")
        w.setContentSize(NSSize(width:885,height:608))
        try snapshot("live-both-narrow")
        m.ui = .de
        try snapshot("live-both-narrow-de")
        m.ui = .zh
        w.setContentSize(NSSize(width:1060,height:735))
        m.toggleMark(m.current!.lines[1].id)
        precondition(m.current?.lines[1].marked == true)
        fixture.speak(2,via:.system,language:.zh)
        waitFor("same system audio now Chinese") {m.latestTranslation == WindowFixture.turns[2].0}
        fixture.speak(3,via:.mic,language:.en)
        waitFor("same mic now English") {m.latestTranslation == WindowFixture.turns[3].1}
        precondition(m.current?.lines.map { $0.direction?.from } == [.en,.zh,.zh,.en])
        try snapshot("live-reversed-speech")
        try overlay("floating",width:920,locked:false,controls:true)
        try overlay("floating-locked",width:580,locked:true,controls:true)
        try overlay("floating-hidden",width:580,locked:true,controls:false)
        m.togglePause()
        waitFor("pause") {m.phase == .paused}
        precondition(m.levels.isEmpty)
        try snapshot("live-paused")
        m.end()
        waitFor("end") {m.idle && m.page == .detail}
        precondition(m.selected?.lines.count == 4 && m.selected?.lines.allSatisfy(\.ready) == true)
        waitFor("title") {m.selected?.title == "项目时间表讨论"}
        precondition(m.selected?.lines[1].marked == true)
        try snapshot("details-both")
        m.page = .history
        try snapshot("history-marked")
        m.select(m.records[0])
        let title = String(repeating:"项目名称与进度安排\n",count:20) + "项目风险复盘"
        m.saveSelected(title:title)
        precondition(m.selected?.customTitle == true && m.records[0].title == title)
        try snapshot("details-multiline")
        m.saveSelected(title:"项目时间表讨论")
        w.setContentSize(NSSize(width:885,height:608))
        m.ui = .fr
        try snapshot("details-narrow-fr")
        m.page = .history
        try snapshot("history-narrow-fr")
        m.page = .home
        for ui in Tongue.interfaces {
            m.ui = ui
            if ui != .zh {
                for key in ["译澜","声音来源","自动识别，双向互译","同传语言","只看标记","本机处理"] +
                    Source.allCases.flatMap({[$0.label,$0.example,$0.explanation]}) {
                    precondition(m.t(key) != key && !m.t(key).isEmpty, "Missing localization: " + key)
                }
            }
            try snapshot("narrow-" + ui.short)
        }
        w.close()
        print("Window view smoke tests passed")
    }
}
#endif
