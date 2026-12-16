import SwiftUI
import AppKit

extension Color {
    static let brand = Color(red:0.19,green:0.40,blue:0.97)
    static let line = Color.primary.opacity(0.105)
    static let fog = Color.primary.opacity(0.036)
}
extension View {
    func surface(_ radius:Double = 16) -> some View {
        self.background(.background,in:RoundedRectangle(cornerRadius:radius))
            .overlay {RoundedRectangle(cornerRadius:radius).stroke(Color.line,lineWidth:1)}
    }
}
struct AccentButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var big = false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:big ? 16:14,weight:.semibold))
            .foregroundStyle(.white).padding(.horizontal,20)
            .frame(maxWidth:big ? .infinity:nil,minHeight:big ? 54:38)
            .background(LinearGradient(colors:[Color(red:0.16,green:0.47,blue:1),Color(red:0.29,green:0.32,blue:0.94)],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:big ? 14:10))
            .shadow(color:.brand.opacity(0.15),radius:8,y:3)
            .opacity(enabled ? (configuration.isPressed ? 0.75:1):0.45)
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
        Text(text).font(.system(size:26,weight:.bold)).frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct Sidebar: View {
    @EnvironmentObject var m:LiveModel
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:8) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                Text(m.t("音诺同传")).font(.system(size:18,weight:.bold))
                    .lineLimit(1).minimumScaleFactor(0.78)
            }.padding(.leading,4).padding(.bottom,26)
            nav("个人同传","waveform",.home)
            nav("历史记录","clock.arrow.circlepath",.history)
            Link(destination:URL(string:"https://aimeeting.innaio.com/")!) {
                row("多人会议","person.2",false,true)
            }.buttonStyle(.plain).help(m.t("在浏览器中打开"))
            Spacer()
            nav("设置","gearshape",.settings)
            Divider().padding(.vertical,10)
            Button {
                if m.account == nil {m.showAccount = true} else {m.page = .settings}
            } label:{
                HStack(spacing:10) {
                    Image(systemName:m.account == nil ? "person.crop.circle" : "lock.circle.fill")
                        .font(.system(size:28)).foregroundStyle(m.account == nil ? Color.secondary : Color.brand)
                    VStack(alignment:.leading,spacing:3) {
                        Text(m.account ?? m.t("访客")).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(m.t(m.account == nil ? "登录本机账号":"已加密")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
                }.padding(8).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.horizontal,13).padding(.top,25).padding(.bottom,16)
        .disabled(!m.idle)
    }
    func nav(_ text:String,_ icon:String,_ page:LiveModel.Page) -> some View {
        let active = page == m.page || (m.page == .detail && page == .history)
        return Button {
            m.page = page
            m.issue = nil
        } label:{row(text,active && icon == "gearshape" ? "gearshape.fill":icon,active,false)}
            .buttonStyle(.plain)
    }
    func row(_ title:String,_ icon:String,_ active:Bool,_ link:Bool) -> some View {
        HStack(spacing:11) {
            Image(systemName:icon).font(.system(size:16)).frame(width:22)
            Text(m.t(title)).font(.system(size:14,weight:active ? .semibold:.regular)).lineLimit(2)
            Spacer(minLength:0)
            if link {Image(systemName:"arrow.up.right").foregroundStyle(.secondary).font(.caption)}
        }.padding(.horizontal,13).frame(minHeight:45)
        .foregroundStyle(active ? Color.brand:Color.primary)
        .background(active ? Color.brand.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:11))
        .contentShape(Rectangle())
    }
}

private struct Signal: View {
    var body: some View {
        Canvas {context,size in
            for i in 0..<9 {
                var path = Path()
                for px in 0...Int(size.width) {
                    let x = Double(px)/size.width
                    let y = 19 + sin(x * 8.25 + Double(i)*0.21) * sin(x * .pi) * (8 + 10*x)
                    if px == 0 {path.move(to:CGPoint(x:0,y:y))}
                    else {path.addLine(to:CGPoint(x:Double(px),y:y))}
                }
                context.stroke(path,with:.color(.brand.opacity(0.17)),lineWidth:1)
            }
        }.frame(width:136,height:38).accessibilityHidden(true)
    }
}

struct Home: View {
    @EnvironmentObject var m:LiveModel
    private var splitInputs: Bool { m.isTwoWay && m.source == .both }
    private var directionHint: String {
        if m.from == m.to { return "语言相同，仅转写原文。" }
        if !m.isTwoWay { return "所有声音按同一方向翻译。" }
        if splitInputs { return "分别选择两路的发言语言，每路都会翻译成另一种语言。" }
        return "换人发言时，点击「切换方向」即可反向翻译。"
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                HStack {
                    PageTitle(m.t("个人同传"))
                    Signal()
                }
                VStack(alignment:.leading,spacing:13) {
                    HStack {
                        Text(m.t("声音来源")).font(.headline)
                        Spacer()
                        if let result = m.testResult {Text(result).foregroundStyle(.secondary).font(.callout)}
                        Button {
                            if m.testing {m.stopTest()} else {m.testSound()}
                        } label:{
                            Label(m.t(m.testing ? "停止测试":"测试声音"),systemImage:m.testing ? "stop.circle":"waveform.circle")
                        }.buttonStyle(.borderless).disabled(!m.idle && !m.testing)
                    }
                    HStack(alignment:.top,spacing:12) {
                        ForEach(Source.allCases) { item in
                            SourceTile(item:item).disabled(!m.idle)
                        }
                    }
                    if m.testing {
                        Meters()
                        Text(m.t("请播放音频或对着麦克风说话，测试将在 10 秒后结束。")).font(.callout).foregroundStyle(.secondary)
                    } else {
                        Label(m.t(m.source.explanation),systemImage:"info.circle").font(.callout).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment:.leading,spacing:12) {
                    HStack(spacing:16) {
                        language(splitInputs ? Channel.system.label : "原文语言", $m.from,
                                 icon: splitInputs ? Channel.system.icon : nil)
                        Button {
                            let old = m.from
                            m.from = m.to
                            m.to = old
                        } label:{
                            Image(systemName:"arrow.left.arrow.right").font(.system(size:15,weight:.semibold))
                                .frame(width:38,height:38).background(Color.brand.opacity(0.09),in:Circle()).foregroundStyle(Color.brand)
                        }.buttonStyle(.plain).help(m.t("交换语言")).accessibilityLabel(m.t("交换语言"))
                            .disabled(m.from == m.to)
                        language(splitInputs ? Channel.mic.label : "译文语言", $m.to,
                                 icon: splitInputs ? Channel.mic.icon : nil)
                    }
                    Divider()
                    HStack(spacing:14) {
                        Toggle(m.t("双向互译"),isOn:Binding(get:{ m.isTwoWay }, set:{ m.bidirectional = $0 }))
                            .toggleStyle(.switch).controlSize(.small).font(.headline)
                            .fixedSize().disabled(m.from == m.to)
                        Text(m.t(directionHint)).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }.padding(.horizontal,9)
                }.padding(14).surface().disabled(!m.idle)
                if [.languages,.preparing,.stopping].contains(m.phase) {
                    HStack(spacing:12) {
                        ProgressView().controlSize(.small)
                        Text(m.t(m.phase == .languages ? "正在准备翻译语言包…" : m.phase == .preparing ? "正在准备语音模型和声音权限…" : "正在停止…"))
                        Spacer()
                        if m.phase != .stopping { Button(m.t("取消")) {m.cancelPreparation()} }
                    }.frame(minHeight:54)
                } else {
                    VStack(spacing:11) {
                        Button {m.start()} label:{
                            Label(m.t(m.from == m.to ? "开始转写":"开始同传"),systemImage:"waveform")
                        }.buttonStyle(AccentButton(big:true)).disabled(!m.idle).keyboardShortcut(.return,modifiers:[.command])
                        Text(m.t("首次使用可能需要下载语言包。同传在本机处理，不保存音频。"))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                if m.records.isEmpty && m.idle {
                    HStack(spacing:16) {
                        Image(systemName:"pip").font(.system(size:24,weight:.medium)).foregroundStyle(Color.brand)
                        VStack(alignment:.leading,spacing:5) {
                            Text(m.t("悬浮字幕")).font(.headline)
                            Text(m.t("锁定后无法拖动悬浮窗。隐藏工具栏后，点击字幕即可恢复。"))
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer()
                        Button(m.t("字幕设置")) {m.page = .settings}.controlSize(.large)
                    }.padding(18).background(Color.fog,in:RoundedRectangle(cornerRadius:14))
                } else if !m.records.isEmpty {
                    Divider()
                    VStack(spacing:10) {
                        HStack {
                            Text(m.t("最近记录")).font(.headline)
                            Spacer()
                            Button(m.t("查看全部")) {m.page = .history}.buttonStyle(.borderless)
                        }
                        ForEach(m.records.prefix(3)){ item in RecordRow(record:item) }
                    }.disabled(!m.idle)
                }
            }.padding(.horizontal,35).padding(.top,28).padding(.bottom,32)
        }
    }
    func language(_ text:String,_ selection:Binding<Tongue>,icon:String? = nil) -> some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:5) {
                if let icon { Image(systemName:icon) }
                Text(m.t(text))
            }.foregroundStyle(.secondary).font(.callout)
            Menu {
                Picker(m.t(text),selection:selection) {
                    ForEach(Tongue.allCases) { l in Text(m.t(l.label)).tag(l) }
                }
            } label:{
                HStack {
                    Text(m.t(selection.wrappedValue.label)).font(.system(size:17,weight:.semibold))
                    Spacer()
                    Image(systemName:"chevron.down").foregroundStyle(.secondary).font(.caption)
                }.frame(maxWidth:.infinity,minHeight:26).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        }.padding(.horizontal,9).frame(maxWidth:.infinity,alignment:.leading)
    }
}
private struct SourceTile: View {
    @EnvironmentObject var m:LiveModel
    let item: Source
    @State private var hover = false
    private var selected:Bool {m.source == item}
    var body: some View {
        Button {m.source = item} label:{
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Image(systemName:item.icon).font(.system(size:22,weight:.medium))
                        .frame(width:40,height:38)
                        .foregroundStyle(selected ? Color.brand:Color.secondary)
                        .background(selected ? Color.brand.opacity(0.1):Color.fog,in:RoundedRectangle(cornerRadius:10))
                    Spacer()
                    Image(systemName:selected ? "checkmark.circle.fill":"circle").font(.system(size:17))
                        .foregroundStyle(selected ? Color.brand:Color.secondary.opacity(0.45))
                }
                Text(m.t(item.label)).font(.system(size:15,weight:.semibold)).lineLimit(2,reservesSpace:false)
                    .minimumScaleFactor(0.88)
                Text(m.t(item.example)).foregroundStyle(.secondary).font(.system(size:12)).lineLimit(3)
            }.padding(16).frame(maxWidth:.infinity,minHeight:142,alignment:.topLeading)
            .background(selected ? Color.brand.opacity(0.068) : hover ? Color.fog : Color.clear,in:RoundedRectangle(cornerRadius:16))
            .overlay{RoundedRectangle(cornerRadius:16).stroke(selected ? Color.brand:Color.line,lineWidth:selected ? 1.6:1)}
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover = $0}.accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct Meters: View {
    @EnvironmentObject var m: LiveModel
    var body: some View {
        HStack(spacing:22) {
            ForEach(Channel.allCases.filter(m.source.channels.contains),id:\.self) { channel in
                HStack(spacing:8) {
                    Label(m.t(channel.label),systemImage:channel.icon).font(.caption).foregroundStyle(.secondary)
                    ProgressView(value:min(1,max(0,m.levels[channel] ?? 0)),total:1)
                        .tint(.green).frame(minWidth:45,maxWidth:135)
                }
            }
        }
    }
}
