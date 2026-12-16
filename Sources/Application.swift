import AppKit
import SwiftUI
import Translation
import Combine

#if !WINDOW_TESTS
@main
enum LingoWave {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--verify-resources") {
            let strings = Strings()
            let valid = Tongue.interfaces.allSatisfy { $0 == .zh || strings.get("个人同传",$0) != "个人同传" }
                && Bundle.main.url(forResource:"AppIcon",withExtension:"icns") != nil
            print(valid ? "LingoWave · bundle resources OK" : "Bundle resources missing")
            exit(valid ? 0 : 1)
        }
        let app = NSApplication.shared
        let delegate = Desktop()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

#endif
@MainActor
private final class Desktop: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = LiveModel()
    private var window: NSWindow!
    private var languageChange: AnyCancellable?
    private func buildMenu() {
        let menu = NSMenu()
        let name = model.t("译澜")
        let item = menu.addItem(withTitle:name,action:nil,keyEquivalent:"")
        let appMenu = NSMenu(title:name)
        item.submenu = appMenu
        appMenu.addItem(withTitle:model.t("设置") + "…",action:#selector(settings),keyEquivalent:",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:model.t("退出") + " " + name,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = NSMenu(title:model.t("编辑"))
        menu.addItem(withTitle:edit.title,action:nil,keyEquivalent:"").submenu = edit
        for (key,title,action) in [("z","撤销","undo:"),("x","剪切","cut:"),("c","复制","copy:"),("v","粘贴","paste:"),("a","全选","selectAll:")] {
            edit.addItem(withTitle:model.t(title),action:Selector(action),keyEquivalent:key)
        }
        let windows = NSMenu(title:model.t("窗口"))
        menu.addItem(withTitle:windows.title,action:nil,keyEquivalent:"").submenu = windows
        windows.addItem(withTitle:model.t("最小化"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:model.t("关闭窗口"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windows
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        languageChange = model.$ui.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self else {return}
            self.buildMenu()
            self.window.title = self.model.t("译澜")
            self.model.testResult = nil
        }
        let host = NSHostingController(rootView: ProductView().environmentObject(model))
        host.sizingOptions = []
        let w = NSWindow(contentViewController:host)
        w.styleMask = [.titled,.closable,.resizable,.miniaturizable]
        w.title = model.t("译澜")
        w.titlebarSeparatorStyle = .none
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.backgroundColor = NSColor(Color.page)
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width:885,height:636)
        w.setContentSize(NSSize(width:1060,height:735))
        w.center()
        w.setFrameAutosaveName("LingoWave.Main")
        w.delegate = self
        model.mainWindow = w
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    @objc private func settings() {
        if model.idle && !model.showAccount { model.page = .settings }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        return true
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if model.idle {return true}
        if model.floating {model.closeFloating()}
        if model.canEnd {model.requestEnd()}
        else {model.cancelPreparation()}
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        guard !model.idle else {return .terminateNow}
        if model.floating {model.closeFloating()}
        if model.canEnd {
            let ask = NSAlert()
            ask.messageText = model.t("结束同传并退出？")
            ask.informativeText = model.t(model.keep ? "已识别的文字将保存到本机。" : "未保存的字幕将丢失。")
            ask.addButton(withTitle:model.t("取消"))
            ask.addButton(withTitle:model.t("结束并退出"))
            guard ask.runModal() == .alertSecondButtonReturn else {return .terminateCancel}
            model.end()
        } else if [.pausing,.stopping].contains(model.phase) {return .terminateCancel}
        else {model.cancelPreparation()}
        Task {
            while !model.idle && model.phase != .paused { try? await Task.sleep(for:.milliseconds(100)) }
            if model.phase == .paused {model.end(); while !model.idle {try? await Task.sleep(for:.milliseconds(100))}}
            let failed = model.keep && model.selected.map { item in !model.records.contains(where:{$0.id == item.id}) } == true
            NSApp.reply(toApplicationShouldTerminate:!failed)
        }
        return .terminateLater
    }
}

struct ProductView: View {
    @EnvironmentObject var m: LiveModel
    var body: some View {
        HStack(spacing:0) {
            Sidebar().frame(width:198)
            Rectangle().fill(Color.line).frame(width:1)
            VStack(spacing:0) {
                if let problem = m.issue {
                    HStack(spacing:12) {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(problem).font(.callout).textSelection(.enabled)
                        Spacer()
                        CloseButton(title:m.t("关闭")) {m.issue = nil}
                    }.padding(14).background(.orange.opacity(0.09))
                }
                Group {
                    if let record = m.current {
                        LiveScreen(record:record)
                    } else {
                        switch m.page {
                        case .home: Home()
                        case .history: History()
                        case .detail:
                            if let record = m.selected { Details(record:record).id(record.id) }
                            else {History()}
                        case .settings: Preferences()
                        }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.background(Color.page)
        }
        .tint(.brand)
        .foregroundStyle(Color.ink)
        .environment(\.locale,m.ui.speechLocale)
        .sheet(isPresented:$m.showAccount) { AccountForm().environmentObject(m) }
        .alert(m.t("结束本次同传？"),isPresented:$m.showEnd) {
            Button(m.t("取消"),role:.cancel) {}
            Button(m.t("结束同传"),role:.destructive) {m.end()}
        } message:{
            Text(m.t(m.keep ? "已识别的文字将保存到本机。" : "本次未开启自动保存，结束后可手动保存或导出。"))
        }
        .translationTask(m.config) {session in await m.prepareTranslation(session)}
    }
}
