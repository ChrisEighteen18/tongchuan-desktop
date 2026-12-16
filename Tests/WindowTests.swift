#if WINDOW_TESTS
import AppKit
import AVFoundation
import SwiftUI

// Deterministic test fixtures only. No microphone, shared audio, downloads or real language models.
@MainActor private final class WindowFixture: AudioInput, Recognizer {
    private var text: (@MainActor (Channel,String,Bool) -> Void)?
    private var level: (@MainActor (Channel,Double) -> Void)?
    private var locales = [Channel:Locale]()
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
    func prepare(locales: [Channel:Locale],
                 onText: @escaping @MainActor (Channel,String,Bool)->Void,
                 onError: @escaping @MainActor (String)->Void) async throws {
        self.locales = locales
        text = onText
    }
    func start(channels: Set<Channel>,
               onBuffer: @escaping @Sendable (Channel,AVAudioPCMBuffer)->Void,
               onLevel: @escaping @MainActor (Channel,Double)->Void,
               onError: @escaping @MainActor (String)->Void) async throws {
        precondition(channels == Set(locales.keys))
        level = onLevel
    }
    func speak(_ turn:Int, via channel:Channel, language:Tongue) {
        precondition(locales[channel] == language.speechLocale && text != nil && level != nil)
        let pair = Self.turns[turn]
        for mic in locales.keys { level?(mic, mic == channel ? 0.62 : 0) }
        text?(channel,language == .en ? pair.0 : pair.1,true)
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
        let suite = "com.innaio.test." + UUID().uuidString
        let u = UserDefaults(suiteName:suite)!
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {u.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:path)}
        let fixture = WindowFixture()
        let m = LiveModel(prefs:u,guest:RecordStore(directory:path),input:fixture,
                          languages:WindowFixture.languages,makeRecognizer:{ fixture })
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
        func snapshot(_ name:String) throws {
            RunLoop.main.run(until:Date().addingTimeInterval(0.14))
            host.layoutSubtreeIfNeeded()
            precondition(host.bounds.width >= 880 && host.bounds.height >= 588)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {exit(1)}
            host.cacheDisplay(in:host.bounds,to:rep)
            let data = rep.representation(using:.png,properties:[:])!
            if let dir = ProcessInfo.processInfo.environment["PREVIEW_DIR"] {
                try data.write(to:URL(fileURLWithPath:dir).appendingPathComponent(name+".png"))
            }
            print("Window \(name): \(Int(host.bounds.width))x\(Int(host.bounds.height)), \(data.count) bytes")
        }
        try snapshot("home")
        m.source = .both
        m.from = .en
        m.to = .zh
        precondition(m.isTwoWay)
        try snapshot("home-both")
        m.bidirectional = false
        try snapshot("home-one-way")
        m.bidirectional = true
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
        m.swapDirections()
        waitFor("swap") {m.phase == .live && m.reversed}
        fixture.speak(2,via:.system,language:.zh)
        waitFor("after swap") {m.latestTranslation == WindowFixture.turns[2].0}
        fixture.speak(3,via:.mic,language:.en)
        waitFor("reply after swap") {m.latestTranslation == WindowFixture.turns[3].1}
        try snapshot("live-swapped")
        m.togglePause()
        waitFor("pause") {m.phase == .paused}
        precondition(m.levels.isEmpty)
        try snapshot("live-paused")
        m.end()
        waitFor("end") {m.idle && m.page == .detail}
        precondition(m.selected?.lines.count == 4 && m.selected?.lines.allSatisfy(\.ready) == true)
        try snapshot("details-both")
        w.setContentSize(NSSize(width:885,height:608))
        m.page = .home
        for ui in Tongue.interfaces {m.ui = ui; try snapshot("narrow-" + ui.short)}
        w.close()
        print("Window view smoke tests passed")
    }
}
#endif
