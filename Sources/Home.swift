import SwiftUI
import AppKit

extension Color {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let rgb = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat(rgb >> 16)/255,green:CGFloat((rgb >> 8) & 255)/255,
                           blue:CGFloat(rgb & 255)/255,alpha:1)
        })
    }
    static let brand = adaptive(0x5854E9,0xACA7FF)
    static let coral = adaptive(0xE7774E,0xFFA889)
    static let ink = adaptive(0x222440,0xF2F1FF)
    static let muted = adaptive(0x646680,0xB7B6CA)
    static let line = adaptive(0xE4E4F0,0x3F4054)
    static let rail = adaptive(0xF2F2FC,0x1C1C2A)
    static let page = adaptive(0xFBFBFE,0x161622)
    static let surface = adaptive(0xFFFFFF,0x212135)
    static let fog = ink.opacity(0.036)
}
extension View {
    func surface(_ radius:Double = 16) -> some View {
        self.background(Color.surface,in:RoundedRectangle(cornerRadius:radius))
            .overlay {RoundedRectangle(cornerRadius:radius).strokeBorder(Color.line)}
    }
}
struct AccentButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var big = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:big ? 16:14,weight:.semibold))
            .foregroundStyle(.white).padding(.horizontal,20)
            .frame(maxWidth:big ? .infinity:nil,minHeight:big ? 50:38)
            .background(LinearGradient(colors:[Color(red:0.41,green:0.35,blue:0.95),
                                               Color(red:0.30,green:0.27,blue:0.86)],
                                       startPoint:.topLeading,endPoint:.bottomTrailing),
                        in:RoundedRectangle(cornerRadius:big ? 15:11))
            .shadow(color:.brand.opacity(0.22),radius:9,y:4)
            .opacity(enabled ? (configuration.isPressed ? 0.76:1):0.48)
            .contentShape(Rectangle())
    }
}
struct CloseButton: View {
    let title:String
    let action:()->Void
    var body: some View {
        Button(action:action) {Image(systemName:"xmark").frame(width:24,height:24).contentShape(Rectangle())}
            .buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}
struct PageTitle: View {
    let text:String
    init(_ text:String){ self.text = text }
    var body: some View {
        Text(text).font(.system(size:25,weight:.bold)).foregroundStyle(Color.ink)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct Sidebar: View {
    @EnvironmentObject var m:LiveModel
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:48,height:48).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:1) {
                    Text(m.t("译澜")).font(.system(size:19,weight:.bold,design:.rounded)).foregroundStyle(Color.ink)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    if m.ui == .zh {
                        Text("LingoWave").font(.system(size:12,weight:.medium,design:.rounded)).foregroundStyle(Color.muted)
                    }
                }
            }.padding(.leading,4).padding(.bottom,24)
            nav(m.ui == .zh ? "个人同传":"同传","waveform",.home)
            nav("历史记录","clock.arrow.circlepath",.history)
            Spacer()
            Menu {
                Picker(m.t("界面语言"),selection:$m.ui) {
                    ForEach(Tongue.interfaces) { l in Text(l.native).tag(l) }
                }
            } label:{
                HStack(spacing:11) {
                    Image(systemName:"globe").font(.system(size:16)).frame(width:22)
                    Text(m.ui.native).font(.system(size:14))
                    Spacer()
                    Image(systemName:"chevron.up.chevron.down").font(.caption2)
                }.padding(.horizontal,13).frame(height:42).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .foregroundStyle(Color.muted).help(m.t("界面语言")).accessibilityLabel(m.t("界面语言"))
            nav("设置","gearshape",.settings)
            Divider().padding(.vertical,11)
            Button {
                if m.account == nil {m.showAccount = true} else {m.page = .settings}
            } label:{
                HStack(spacing:9) {
                    Image(systemName:m.account == nil ? "person.fill":"lock.fill")
                        .font(.system(size:16)).foregroundStyle(Color.brand)
                        .frame(width:35,height:35).background(Color.brand.opacity(0.11),in:Circle())
                    VStack(alignment:.leading,spacing:3) {
                        Text(m.account ?? m.t("访客")).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        Text(m.t(m.account == nil ? "登录本机账号":"已加密")).font(.caption).foregroundStyle(Color.muted)
                            .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.muted)
                }.padding(7).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.horizontal,14).padding(.top,21).padding(.bottom,16)
            .background(Color.rail).disabled(!m.idle)
    }
    func nav(_ title:String,_ icon:String,_ page:LiveModel.Page) -> some View {
        let active = page == m.page || (m.page == .detail && page == .history)
        return Button {
            m.page = page
            m.issue = nil
        } label:{
            HStack(spacing:11) {
                Image(systemName:icon).font(.system(size:16,weight:active ? .semibold:.regular)).frame(width:22)
                Text(m.t(title)).font(.system(size:14,weight:active ? .semibold:.regular)).lineLimit(1).minimumScaleFactor(0.82)
                Spacer(minLength:0)
            }.padding(.horizontal,13).frame(minHeight:45)
                .foregroundStyle(active ? Color.brand:Color.muted)
                .background(active ? Color.brand.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:12))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
    }
}

// A quiet ribbon around the start button. The live input meters only appear while capturing sound.
private struct WaveRibbon: View {
    var body: some View {
        Canvas { context, size in
            guard size.width > 0 else {return}
            for i in 0...13 {
                var path = Path()
                let u = Double(i)/13.0
                for px in stride(from:0,through:Int(size.width)+2,by:2) {
                    let x = Double(px)/size.width
                    let a = sin(11.4*x - 1.4 + u*1.25)
                    let b = cos(22.4*x + u*2.5)
                    let y = size.height/2 + (a*14 + b*5 + 10*(u-0.5))
                    if px == 0 {path.move(to:CGPoint(x:0,y:y))}
                    else {path.addLine(to:CGPoint(x:Double(px),y:y))}
                }
                let gradient = Gradient(colors:[.brand.opacity(0),.brand.opacity(0.20),.brand.opacity(0.07),
                                                 .coral.opacity(0.08),.coral.opacity(0.21),.coral.opacity(0)])
                context.stroke(path,with:.linearGradient(gradient,startPoint:.zero,
                                                          endPoint:CGPoint(x:size.width,y:0)),lineWidth:1)
            }
        }.frame(height:60).accessibilityHidden(true).allowsHitTesting(false)
    }
}

extension Source {
    func hint(translating:Bool) -> String {
        if translating {return explanation}
        switch self {
        case .mic: return "仅转写麦克风的声音。"
        case .system: return "仅转写电脑播放的声音，不开启麦克风。"
        case .both: return "同时转写电脑和麦克风的声音。"
        }
    }
}

struct Home: View {
    @EnvironmentObject var m:LiveModel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                HStack {
                    PageTitle(m.t("个人同传"))
                    Label(m.t("本机处理"),systemImage:"lock.shield").font(.callout).foregroundStyle(Color.muted)
                        .fixedSize().help(m.t("首次使用可能需要下载语言包。同传在本机处理，不保存音频。"))
                }
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text(m.t("声音来源")).font(.system(size:16,weight:.semibold))
                        Spacer()
                        Button {
                            if m.testing {m.stopTest()} else {m.testSound()}
                        } label:{
                            Label(m.t(m.testing ? "停止测试":"测试声音"),systemImage:m.testing ? "stop.circle":"slider.horizontal.3")
                                .font(.system(size:13,weight:.medium)).padding(.vertical,5)
                        }.buttonStyle(.borderless).disabled(!m.idle && !m.testing)
                    }
                    HStack(spacing:12) {
                        ForEach(Source.allCases) { item in
                            SourceTile(item:item).disabled(!m.idle)
                        }
                    }
                    if m.testing {
                        Meters()
                        Text(m.t("请播放音频或对着麦克风说话，测试将在 10 秒后结束。")).font(.callout).foregroundStyle(Color.muted)
                    } else {
                        Label(m.testResult ?? m.t(m.source.hint(translating:m.isTwoWay)),systemImage:m.testResult == nil ? "info.circle":"waveform")
                            .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                    }
                    Divider()
                    HStack {
                        Text(m.t("同传语言")).font(.system(size:16,weight:.semibold))
                        Spacer()
                        Text(m.t(m.from == m.to ? "语言相同，仅转写原文。":"自动识别，双向互译"))
                            .font(.callout).foregroundStyle(Color.muted)
                    }
                    HStack(spacing:16) {
                        language("第一种语言",$m.from)
                        Image(systemName:m.isTwoWay ? "arrow.left.arrow.right":"equal")
                            .font(.system(size:16,weight:.semibold)).foregroundStyle(Color.brand).accessibilityHidden(true)
                        language("第二种语言",$m.to)
                    }.disabled(!m.idle)
                    if [.languages,.preparing,.stopping].contains(m.phase) {
                        HStack(spacing:12) {
                            ProgressView().controlSize(.small)
                            Text(m.t(m.phase == .languages ? "正在准备翻译语言包…" : m.phase == .preparing ? "正在准备语音模型和声音权限…" : "正在停止…"))
                            Spacer()
                            if m.phase != .stopping { Button(m.t("取消")) {m.cancelPreparation()} }
                        }.frame(minHeight:60)
                    } else {
                        ZStack {
                            WaveRibbon()
                            Button {m.start()} label:{
                                Label(m.t(m.from == m.to ? "开始转写":"开始同传"),systemImage:"waveform")
                            }.buttonStyle(AccentButton(big:true)).frame(maxWidth:250)
                                .disabled(!m.idle).keyboardShortcut(.return,modifiers:[.command])
                        }.padding(.top,5)
                    }
                    Text(m.t("首次使用可能需要下载语言包。同传在本机处理，不保存音频。"))
                        .font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        .frame(maxWidth:.infinity).fixedSize(horizontal:false,vertical:true)
                }.padding(24).surface(20).shadow(color:.ink.opacity(0.035),radius:11,y:6)
                if m.records.isEmpty && m.idle {
                    HStack(spacing:14) {
                        Image(systemName:"pip").font(.system(size:23,weight:.medium)).foregroundStyle(Color.brand)
                        VStack(alignment:.leading,spacing:5) {
                            Text(m.t("悬浮字幕")).font(.headline)
                            Text(m.t("锁定后无法拖动悬浮窗。隐藏工具栏后，点击字幕即可恢复。"))
                                .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer()
                        Button {m.page = .settings} label:{
                            Label(m.t("字幕设置"),systemImage:"slider.horizontal.3")
                                .fontWeight(.medium).foregroundStyle(Color.brand)
                                .padding(.horizontal,11).padding(.vertical,8).surface(10)
                        }.buttonStyle(.plain).fixedSize()
                    }.padding(18).background(Color.rail,in:RoundedRectangle(cornerRadius:15))
                } else if !m.records.isEmpty {
                    VStack(spacing:10) {
                        HStack {
                            Text(m.t("最近记录")).font(.system(size:16,weight:.semibold))
                            Spacer()
                            Button(m.t("查看全部")) {m.page = .history}.buttonStyle(.borderless)
                        }
                        ForEach(m.records.prefix(3)){ item in RecordRow(record:item) }
                    }.disabled(!m.idle)
                }
            }.padding(.horizontal,32).padding(.top,24).padding(.bottom,32)
        }
    }
    func language(_ text:String,_ selection:Binding<Tongue>) -> some View {
        Menu {
            Picker(m.t(text),selection:selection) {
                ForEach(Tongue.allCases) { l in Text(m.t(l.label)).tag(l) }
            }
        } label:{
            HStack(spacing:11) {
                Text(selection.wrappedValue.short.uppercased()).font(.system(size:12,weight:.bold,design:.rounded))
                    .foregroundStyle(Color.brand).frame(width:33,height:32)
                    .background(Color.brand.opacity(0.10),in:RoundedRectangle(cornerRadius:9))
                Text(m.t(selection.wrappedValue.label)).font(.system(size:16,weight:.semibold)).lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength:0)
                Image(systemName:"chevron.down").foregroundStyle(Color.muted).font(.caption)
            }.padding(.horizontal,13).frame(maxWidth:.infinity,minHeight:56).surface(13).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel(m.t(text)).accessibilityValue(m.t(selection.wrappedValue.label))
    }
}

private struct SourceTile: View {
    @EnvironmentObject var m:LiveModel
    let item: Source
    @State private var hover = false
    private var selected:Bool {m.source == item}
    var body: some View {
        Button {m.source = item} label:{
            VStack(alignment:.leading,spacing:7) {
                HStack(alignment:.top) {
                    SourceGraphic(item:item)
                    Spacer()
                    Image(systemName:selected ? "checkmark.circle.fill":"circle").font(.system(size:17))
                        .foregroundStyle(selected ? Color.brand:Color.muted.opacity(0.35))
                }
                Text(m.t(item.label)).font(.system(size:15,weight:.semibold)).foregroundStyle(selected ? Color.brand:Color.ink)
                    .lineLimit(2).minimumScaleFactor(0.88)
                Text(m.t(item.example)).foregroundStyle(Color.muted).font(.system(size:12))
                    .fixedSize(horizontal:false,vertical:true)
            }.padding(15).frame(maxWidth:.infinity,minHeight:132,maxHeight:.infinity,alignment:.topLeading)
            .background(selected ? Color.brand.opacity(0.07) : hover ? Color.fog : Color.clear,in:RoundedRectangle(cornerRadius:15))
            .overlay{RoundedRectangle(cornerRadius:15).strokeBorder(selected ? Color.brand:Color.line,lineWidth:selected ? 1.6:1)}
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover = $0}.accessibilityAddTraits(selected ? .isSelected:[])
    }
}

private struct SourceGraphic:View {
    let item:Source
    var body:some View {
        ZStack {
            if item != .mic {
                Image(systemName:"desktopcomputer").font(.system(size:34,weight:.medium)).foregroundStyle(Color.brand.gradient)
                    .overlay {
                        if item == .system {
                            Image(systemName:"play.fill").font(.system(size:10,weight:.bold)).offset(y:-3)
                                .foregroundStyle(Color.brand)
                        }
                    }
            }
            if item != .system {
                Image(systemName:"mic.fill").font(.system(size:item == .both ? 22:35,weight:.medium))
                    .foregroundStyle(Color.coral.gradient)
                    .background {
                        if item == .both { Circle().fill(Color.surface).frame(width:29,height:29) }
                    }.offset(x:item == .both ? 16:0,y:item == .both ? 6:0)
            }
        }.frame(width:45,height:43).accessibilityHidden(true)
    }
}

struct Meters: View {
    @EnvironmentObject var m: LiveModel
    var body: some View {
        HStack(spacing:22) {
            ForEach(Channel.allCases.filter(m.source.channels.contains),id:\.self) { channel in
                HStack(spacing:8) {
                    Label(m.t(channel.label),systemImage:channel.icon).font(.caption).foregroundStyle(Color.muted)
                    ProgressView(value:min(1,max(0,m.levels[channel] ?? 0)),total:1)
                        .tint(channel == .mic ? Color.coral:Color.brand).frame(minWidth:45,maxWidth:135)
                }
            }
        }
    }
}
