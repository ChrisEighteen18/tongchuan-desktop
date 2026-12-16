import AppKit
import SwiftUI

extension LiveModel {
    var sessionStatus: String {
        switch phase {
        case .switching: return t("正在切换方向…")
        case .preparing: return t("正在连接…")
        case .stopping: return t("正在停止…")
        case .pausing, .paused: return t("已暂停")
        default: return t("同传中")
        }
    }
}

/// Keep the bottom edge stable when the original/translation gains an extra line.
enum CaptionPlacement {
    static func frame(in area: CGRect, around old: CGRect?, height: CGFloat) -> CGRect {
        let width = min(area.width, min(920, max(580, area.width * 0.77)))
        let height = min(area.height, max(48, height.rounded(.up)))
        let midX = old?.midX ?? area.midX
        let bottom = old?.minY ?? (area.minY + min(72, area.height * 0.08))
        let x = max(area.minX, min(midX - width / 2, area.maxX - width))
        let y = max(area.minY, min(bottom, area.maxY - height))
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

@MainActor
final class FloatingPanel: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var previous: CGRect?
    private var settleTask: Task<Void, Never>?
    private var desiredHeight: CGFloat = 160

    func show(model: LiveModel) {
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        guard let screen = NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let screenArea = screen.visibleFrame
        let origin = previous.flatMap { $0.intersects(screenArea) ? $0 : nil }
        let frame = CaptionPlacement.frame(in: screenArea, around: origin, height: desiredHeight)
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.title = model.t("悬浮字幕")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.isExcludedFromWindowsMenu = true
        window.isMovableByWindowBackground = false
        window.becomesKeyOnlyIfNeeded = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.animationBehavior = .none
        panel = window

        let view = FloatingCaptions(model: model) { [weak self] height in
            guard let self, height.isFinite, height > 0 else { return }
            self.desiredHeight = height
            self.fit()
        } setLock: { [weak window] locked in
            window?.isMovable = !locked
        }
        let host = CaptionHost(rootView: view)
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        window.contentView = host
        window.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        window.orderFrontRegardless()
    }

    func hide() {
        settleTask?.cancel()
        settleTask = nil
        guard let window = panel else { return }
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification,
                                                  object: nil)
        previous = window.frame
        panel = nil
        window.delegate = nil
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    @objc private func screensChanged() {
        fit(force: true)
    }

    func windowDidMove(_ notification: Notification) {
        // Native window dragging can continue after performDrag returns.
        // Only clamp once the mouse is released, so crossing displays stays possible.
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            repeat {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            } while NSEvent.pressedMouseButtons & 1 != 0
            self?.settleTask = nil
            self?.fit()
        }
    }

    private func fit(force: Bool = false) {
        guard let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if !force, NSEvent.pressedMouseButtons & 1 != 0, settleTask != nil { return }
        let target = CaptionPlacement.frame(in: screen.visibleFrame, around: panel.frame, height: desiredHeight)
        guard abs(target.minX - panel.frame.minX) > 0.5 || abs(target.minY - panel.frame.minY) > 0.5 ||
              abs(target.width - panel.frame.width) > 0.5 || abs(target.height - panel.frame.height) > 0.5 else { return }
        panel.setFrame(target, display: true, animate: false)
    }
}

private final class CaptionHost: NSHostingView<FloatingCaptions> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct CaptionHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            guard let window, window.isMovable else { return }
            window.performDrag(with: event)
        }
    }
    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ nsView: HandleView, context: Context) {}
}

private struct FloatingCaptions: View {
    @ObservedObject var model: LiveModel
    let resize: (CGFloat) -> Void
    let setLock: (Bool) -> Void
    @State private var locked = false
    @State private var controls = true
    @Environment(\.accessibilityReduceTransparency) private var solidBackground

    private var modeTitle: String {
        switch effectiveMode {
        case .bilingual: return model.t("双语")
        case .original: return model.t("仅原文")
        case .translated: return model.t("仅译文")
        }
    }
    private var effectiveMode: CaptionMode {
        model.from == model.to ? .original : model.mode
    }

    var body: some View {
        VStack(spacing: 0) {
            if controls {
                toolbar
                Rectangle().fill(.white.opacity(0.11)).frame(height: 1)
            }
            if controls {
                captions
            } else {
                Button { controls = true } label: { captions.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help(model.t("点击字幕显示工具栏"))
                    .accessibilityHint(model.t("点击字幕显示工具栏"))
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resize($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Color(red: 0.039, green: 0.063, blue: 0.122).opacity(solidBackground ? 1 : model.opacity))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(controls ? 0.16 : 0.08))
                .allowsHitTesting(false)
        }
    }

    private var captions: some View {
        let original = model.latestOriginal.trimmingCharacters(in: .whitespacesAndNewlines)
        let translated = model.latestTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
        let size = min(32, max(16, model.fontSize))
        return VStack(spacing: 6) {
            if original.isEmpty && (translated.isEmpty || effectiveMode == .original) {
                Text(model.t(model.isPaused ? "已暂停" : "等待声音"))
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                if effectiveMode != .translated, !original.isEmpty {
                    Text(verbatim: original)
                        .font(.system(size: effectiveMode == .original ? size : size * 0.78,
                                      weight: effectiveMode == .original ? .semibold : .regular))
                        .foregroundStyle(effectiveMode == .original ? Color.white : Color(red: 0.85, green: 0.90, blue: 1))
                        .lineLimit(effectiveMode == .original ? 3 : 2)
                }
                if effectiveMode != .original, !translated.isEmpty {
                    Text(verbatim: translated)
                        .font(.system(size: size, weight: .semibold))
                        .lineLimit(3)
                } else if effectiveMode == .translated && translated.isEmpty {
                    Text(model.t(model.isPaused ? "已暂停" : "正在翻译"))
                        .font(.system(size: size, weight: .medium))
                }
            }
        }
        .multilineTextAlignment(.center)
        .truncationMode(.head)
        .lineSpacing(3)
        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        .padding(.horizontal, 22)
        .padding(.vertical, controls ? 18 : 14)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                handle
                displayButtons(expanded: true)
                divider
                sessionButtons(expanded: true)
            }
            HStack(spacing: 6) {
                handle
                displayButtons(expanded: false)
                divider
                sessionButtons(expanded: false)
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) { handle; sessionButtons(expanded: false) }
                displayButtons(expanded: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.white.opacity(0.035))
    }

    private var handle: some View {
        HStack(spacing: 8) {
            Image(systemName: locked ? "lock.fill" : "circle.grid.2x3.fill")
                .foregroundStyle(locked ? Color(red: 0.61, green: 0.78, blue: 1) : .white.opacity(0.65))
            Text(model.phase == .live ? model.elapsed : model.sessionStatus)
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.88))
                .fixedSize()
            Spacer(minLength: 8)
        }
        .frame(height: 32)
        .overlay { if !locked { CaptionHandle().help(model.t("拖动悬浮窗")) } }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 20)
    }

    private func displayButtons(expanded: Bool) -> some View {
        HStack(spacing: 4) {
            if model.isTwoWay {
                let first = model.reversed ? model.to : model.from
                let second = model.reversed ? model.from : model.to
                let arrow = model.source == .both ? " ↔ " : " → "
                let pair = first.short.uppercased() + arrow + second.short.uppercased()
                let help = model.t("切换方向") + " · " + model.t(first.label) + arrow + model.t(second.label)
                button(help, icon: "arrow.left.arrow.right", text: expanded ? pair : nil,
                       selected: model.reversed) { model.swapDirections() }
                    .disabled(!model.canEnd)
            }
            if model.from != model.to {
              button(modeTitle, icon: expanded ? nil : "captions.bubble", text: expanded ? modeTitle : nil) {
                switch model.mode {
                case .bilingual: model.mode = .translated
                case .translated: model.mode = .original
                case .original: model.mode = .bilingual
                }
              }
            }
            button(model.t("减小字号"), text: "A−") { model.fontSize = max(16, model.fontSize - 2) }
                .disabled(model.fontSize <= 16)
            button(model.t("增大字号"), text: "A+") { model.fontSize = min(32, model.fontSize + 2) }
                .disabled(model.fontSize >= 32)
            let value = "\(Int((model.opacity * 100).rounded()))%"
            let bg = model.t("背景") + " " + value
            button(bg, text: expanded ? bg : value) {
                let steps: [Double] = [0.45, 0.65, 0.8, 0.9, 1]
                model.opacity = steps.last(where: { $0 < model.opacity - 0.01 }) ?? 1
            }.disabled(solidBackground)
        }.fixedSize()
    }

    private func sessionButtons(expanded: Bool) -> some View {
        HStack(spacing: 4) {
            button(model.t(locked ? "解锁位置" : "锁定位置"), icon: locked ? "lock.fill" : "lock.open",
                   text: expanded ? model.t(locked ? "解锁" : "锁定") : nil, selected: locked) {
                locked.toggle()
                setLock(locked)
            }
            button(model.t("隐藏工具栏"), icon: "eye.slash", text: expanded ? model.t("隐藏工具栏") : nil) {
                controls = false
            }
            divider.padding(.horizontal, 4)
            button(model.t(model.isPaused ? "继续同传" : "暂停同传"),
                   icon: model.isPaused ? "play.fill" : "pause.fill") { model.togglePause() }
                .disabled(!model.canEnd)
            button(model.t("结束同传"), icon: "stop.fill", destructive: true) {
                restoreMain()
                model.requestEnd()
            }.disabled(!model.canEnd)
            button(model.t("返回主窗口"), icon: "arrow.up.left.and.arrow.down.right") { restoreMain() }
        }.fixedSize()
    }

    private func restoreMain() {
        NSApp.activate()
        model.closeFloating()
    }

    private func button(_ help: String, icon: String? = nil, text: String? = nil,
                        selected: Bool = false, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }
                if let text { Text(verbatim: text).font(.system(size: 12, weight: .medium)) }
            }
            .padding(.horizontal, text == nil ? 7 : 10)
            .frame(minWidth: 32, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(CaptionToolStyle(selected: selected, destructive: destructive))
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct CaptionToolStyle: ButtonStyle {
    let selected: Bool
    let destructive: Bool
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let accent = Color(red: 0.52, green: 0.74, blue: 1)
        let tint = destructive ? Color(red: 1, green: 0.63, blue: 0.65) : (selected ? accent : Color.white)
        configuration.label
            .foregroundStyle(tint)
            .background(tint.opacity(configuration.isPressed ? 0.33 : (hovered ? 0.19 : (selected ? 0.18 : 0.07))),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(tint.opacity(selected ? 0.34 : 0.04))
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? 1 : 0.38)
            .onHover { hovered = $0 }
    }
}
