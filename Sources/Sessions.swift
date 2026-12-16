import SwiftUI

struct RecordRow: View {
    @EnvironmentObject var m:LiveModel
    let record: SessionRecord
    @State private var hover = false
    var body: some View {
        Button {m.select(record)} label:{
            HStack(spacing:13) {
                Image(systemName:record.source.icon).foregroundStyle(Color.brand).font(.system(size:15))
                    .frame(width:38,height:38).background(Color.brand.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                VStack(alignment:.leading,spacing:5) {
                    Text(record.title).lineLimit(record.customTitle == true ? nil : 1)
                        .font(.system(size:14,weight:.semibold)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:6) {
                        if record.lines.contains(where:{$0.marked == true}) {
                            Image(systemName:"star.fill").foregroundStyle(Color.coral).accessibilityLabel(m.t("已标记"))
                        }
                        Text(m.t(record.source.label))
                        Text("·")
                        Text(m.pair(record))
                    }.lineLimit(1).font(.callout).foregroundStyle(Color.muted)
                }
                Spacer(minLength:0)
                Text(record.date,format:.dateTime.year().month().day().hour().minute())
                    .foregroundStyle(Color.muted).font(.callout).fixedSize()
                Text(TimeFormat.clock(Int(record.duration))).monospacedDigit().foregroundStyle(Color.muted).font(.callout)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.muted)
            }.padding(13).surface(13)
                .overlay { RoundedRectangle(cornerRadius:13).fill(hover ? Color.brand.opacity(0.045):Color.clear).allowsHitTesting(false) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover = $0}.help(record.title)
    }
}

private struct StarFilter: View {
    @EnvironmentObject var m:LiveModel
    @Binding var on:Bool
    var body:some View {
        Button {on.toggle()} label:{
            Label(m.t("只看标记"),systemImage:on ? "star.fill":"star")
                .foregroundStyle(on ? Color.brand:Color.muted).fontWeight(.medium)
                .padding(.horizontal,11).frame(minHeight:32)
                .background(on ? Color.brand.opacity(0.10):Color.fog,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).fixedSize().accessibilityAddTraits(on ? .isSelected:[])
    }
}

struct History: View {
    @EnvironmentObject var m:LiveModel
    @State private var query = ""
    @State private var source:Source?
    @State private var markedOnly = false
    var body: some View {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let items = m.records.filter { record in
            (source == nil || record.source == source) &&
            (!markedOnly || record.lines.contains(where:{$0.marked == true})) && record.matches(term)
        }
        VStack(alignment:.leading,spacing:20) {
            PageTitle(m.t("历史记录"))
            HStack(spacing:12) {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                    TextField(m.t("搜索标题、原文或译文"),text:$query).textFieldStyle(.plain)
                    if !query.isEmpty {CloseButton(title:m.t("清除")) {query = ""}}
                }.padding(.horizontal,14).frame(height:42).surface(12)
                Picker(m.t("声音来源"),selection:$source) {
                    Text(m.t("全部来源")).tag(nil as Source?)
                    ForEach(Source.allCases) { item in Text(m.t(item.label)).tag(Optional(item)) }
                }.labelsHidden().controlSize(.large).fixedSize()
                StarFilter(on:$markedOnly)
            }
            if m.records.isEmpty {
                ContentUnavailableView(m.t("暂无历史记录"),systemImage:"clock.arrow.circlepath",
                    description:Text(m.t("结束同传后，保存的文字会出现在这里。")))
            } else if items.isEmpty {
                ContentUnavailableView {
                    Label(m.t("没有匹配的记录"),systemImage:"magnifyingglass")
                } actions:{
                    Button(m.t("清除筛选")) {source = nil; markedOnly = false; query = ""}
                }
            } else {
                ScrollView {LazyVStack(spacing:9){ForEach(items){item in RecordRow(record:item)}}}
            }
        }.padding(.horizontal,32).padding(.top,24).padding(.bottom,24)
    }
}

private struct ModePicker:View {
    @EnvironmentObject var m:LiveModel
    @Binding var mode: CaptionMode
    var body: some View {
        HStack(spacing:2) {
            ForEach(CaptionMode.allCases) { option in
                Button {mode = option} label:{
                    Text(m.t(option.label)).font(.system(size:13,weight:mode == option ? .semibold:.regular))
                        .lineLimit(1).minimumScaleFactor(0.84)
                        .foregroundStyle(mode == option ? Color.brand:Color.muted)
                        .padding(.horizontal,11).frame(minWidth:60,minHeight:27)
                        .background(mode == option ? Color.surface:Color.clear,in:RoundedRectangle(cornerRadius:8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(mode == option ? .isSelected:[])
            }
        }.padding(3).background(Color.rail,in:RoundedRectangle(cornerRadius:11))
            .accessibilityElement(children:.contain).accessibilityLabel(m.t("字幕显示"))
    }
}

private struct CaptionRow:View {
    @EnvironmentObject var m:LiveModel
    let line:Caption
    let direction:Direction
    let mode:CaptionMode
    let showChannel:Bool
    var marked:Bool {line.marked == true}
    var translated:Bool {line.ready || (!line.isFinal && !line.translation.isEmpty)}
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:9) {
                Text(TimeFormat.clock(Int(line.start))).monospacedDigit()
                if showChannel {Label(m.t(line.channel.label),systemImage:line.channel.icon)}
                if direction.from != direction.to {
                    Text(m.t(direction.from.label) + " → " + m.t(direction.to.label))
                }
                if !line.isFinal {Image(systemName:"waveform").foregroundStyle(Color.brand)}
                Spacer()
                let action = m.t(marked ? "取消标记":"标记这句话")
                Button {m.toggleMark(line.id)} label:{
                    Image(systemName:marked ? "star.fill":"star")
                        .font(.system(size:14)).foregroundStyle(marked ? Color.coral:Color.muted)
                        .frame(width:28,height:25).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(action).help(action)
            }.font(.callout).foregroundStyle(Color.muted)
            if mode != .translated || !translated {
                Text(line.original).font(.system(size:mode == .original ? 18:16)).lineSpacing(4)
                    .foregroundStyle(mode == .original || !translated ? Color.ink:Color.muted)
                    .textSelection(.enabled)
            }
            if mode != .original && translated {
                Text(line.translation).font(.system(size:18,weight:.medium)).lineSpacing(4).textSelection(.enabled)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,18).padding(.top,10).padding(.bottom,17)
            .background(marked ? Color.coral.opacity(0.06):Color.clear)
    }
}

private struct Transcript: View {
    @EnvironmentObject var m:LiveModel
    let record: SessionRecord
    let mode:CaptionMode
    var follow = false
    var onScroll:((Bool) -> Void)? = nil
    var query = ""
    var markedOnly = false
    var body:some View {
        let visible = query.isEmpty && !markedOnly ? record.lines :
            record.lines.filter { (!markedOnly || $0.marked == true) && $0.matches(query) }
        if visible.isEmpty {
            ContentUnavailableView(m.t("没有匹配的字幕"),systemImage:markedOnly ? "star":"magnifyingglass")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(visible) { line in
                            CaptionRow(line:line,direction:record.direction(for:line),mode:mode,showChannel:record.source == .both)
                            Divider().padding(.horizontal,18)
                        }
                        Color.clear.frame(height:6).id("tail")
                    }
                }.clipShape(RoundedRectangle(cornerRadius:15)).surface(15)
                .onScrollPhaseChange { old, next, context in
                    if next == .interacting {
                        onScroll?(false)
                    } else if next == .idle && (old == .interacting || old == .decelerating) {
                        let geometry = context.geometry
                        onScroll?(geometry.contentSize.height - geometry.visibleRect.maxY <= 20)
                    }
                }
                .onChange(of:record.latest) {_,_ in if follow {proxy.scrollTo("tail",anchor:.bottom)}}
                .onChange(of:mode) {_,_ in if follow {proxy.scrollTo("tail",anchor:.bottom)}}
                .onChange(of:follow,initial:true) {_,on in if on {proxy.scrollTo("tail",anchor:.bottom)}}
            }
        }
    }
}

struct Details: View {
    @EnvironmentObject var m:LiveModel
    let record:SessionRecord
    @State private var editing = false
    @State private var copied = false
    @State private var confirmDelete = false
    @State private var title = ""
    @State private var query = ""
    @State private var markedOnly = false
    @State private var mode:CaptionMode = .bilingual
    var saved:Bool {m.records.contains{$0.id == record.id}}
    var displayMode:CaptionMode {record.from == record.to ? .original:mode}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Button {m.page = .history} label:{Label(m.t("历史记录"),systemImage:"chevron.left")}
                    .buttonStyle(.borderless)
                Spacer()
                if copied {
                    Label(m.t("已复制全文"),systemImage:"checkmark").foregroundStyle(Color.brand)
                        .task {
                            do { try await Task.sleep(for:.seconds(2)); copied = false } catch {}
                        }
                }
                if saved {
                    Button {title = record.title; editing = true} label:{Label(m.t("重命名"),systemImage:"pencil")}
                    Button(role:.destructive) {confirmDelete = true} label:{Image(systemName:"trash")}
                        .help(m.t("删除记录")).accessibilityLabel(m.t("删除记录"))
                } else {
                    Button(m.t("保存到历史")) {m.saveSelected(title:record.title)}
                }
                Menu {
                    Button(m.t("复制全文")) {
                        let clipboard = NSPasteboard.general
                        clipboard.clearContents()
                        copied = clipboard.setString(record.export(.txt,mode:displayMode,label:m.t),forType:.string)
                    }
                    Divider()
                    Button("TXT") {m.export(record,.txt,mode:displayMode)}
                    Button("SRT") {m.export(record,.srt,mode:displayMode)}
                } label: {Label(m.t("导出全部"),systemImage:"square.and.arrow.up")}.fixedSize()
            }.controlSize(.large)
            ViewThatFits(in:.vertical) {
                PageTitle(record.title).fixedSize(horizontal:false,vertical:true)
                ScrollView { PageTitle(record.title) }
            }.frame(maxHeight:89,alignment:.top).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            if !saved {
                Label(m.t("此记录尚未保存，请在离开前保存或导出。"),systemImage:"info.circle").foregroundStyle(.orange)
            }
            HStack {
                Text(record.date,format:.dateTime.year().month().day().hour().minute())
                Text("·")
                Text(m.pair(record))
                Spacer()
                Label(TimeFormat.clock(Int(record.duration)),systemImage:"clock").monospacedDigit()
            }.foregroundStyle(Color.muted)
            HStack(spacing:12) {
                if record.from != record.to {ModePicker(mode:$mode)}
                Spacer(minLength:0)
                StarFilter(on:$markedOnly)
                TextField(m.t("搜索字幕"),text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:176)
            }
            Transcript(record:record,mode:displayMode,query:query.trimmingCharacters(in:.whitespacesAndNewlines),markedOnly:markedOnly)
        }.padding(.horizontal,32).padding(.vertical,24)
        .sheet(isPresented:$editing) {
            VStack(alignment:.leading,spacing:15) {
                Text(m.t("重命名")).font(.title2.bold())
                TextEditor(text:$title).font(.body).scrollContentBackground(.hidden)
                    .padding(10).frame(height:120).surface(10).accessibilityLabel(m.t("记录名称"))
                HStack {
                    Spacer()
                    Button(m.t("取消"),role:.cancel){editing = false}.keyboardShortcut(.cancelAction)
                    Button(m.t("保存")){m.saveSelected(title:title); editing = false}
                        .disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.return,modifiers:.command).buttonStyle(.borderedProminent)
                }
            }.padding(22).frame(width:460).controlSize(.large).tint(.brand)
        }
        .alert(m.t("删除此记录？"),isPresented:$confirmDelete) {
            Button(m.t("取消"),role:.cancel){}
            Button(m.t("删除"),role:.destructive){m.deleteSelected()}
        } message:{Text(m.t("删除后无法恢复。"))}
    }
}

struct LiveScreen: View {
    @EnvironmentObject var m:LiveModel
    let record:SessionRecord
    @State private var follow = true
    var body: some View {
        VStack(spacing:0) {
            VStack(spacing:17) {
                HStack(spacing:10) {
                    Circle().fill(m.phase == .live ? Color.brand : Color.coral).frame(width:10,height:10)
                    Text(m.sessionStatus).font(.system(size:17,weight:.semibold))
                    Text(m.elapsed).font(.system(size:16,weight:.medium,design:.rounded)).monospacedDigit()
                    Spacer()
                    Text(m.pair(record)).fontWeight(.semibold).foregroundStyle(Color.brand)
                }
                HStack {
                    if record.from != record.to {ModePicker(mode:$m.mode)}
                    Spacer()
                    Toggle(m.t("跟随最新字幕"),isOn:$follow).toggleStyle(.switch).controlSize(.small)
                }
            }.padding(.vertical,22)
            if record.lines.isEmpty {
                ContentUnavailableView(m.t(m.isPaused ? "已暂停":"等待声音"),systemImage:m.isPaused ? "pause.circle":"waveform",
                    description:Text(m.t(record.source.hint(translating:record.from != record.to))))
            } else {
                Transcript(record:record,mode:record.from == record.to ? .original:m.mode,
                           follow:follow,onScroll:{follow = $0})
            }
            HStack {
                if m.canEnd {
                    Meters()
                } else {
                    ProgressView().controlSize(.small)
                    Text(m.t(m.phase == .preparing ? "正在准备语音模型和声音权限…":"正在处理最后一句…"))
                    if m.phase == .preparing {Button(m.t("取消")) {m.cancelPreparation()}}
                }
                Spacer()
            }.padding(.top,14)
            HStack(spacing:14) {
                Button {m.floating ? m.closeFloating():m.showFloating()} label:{
                    Label(m.t(m.floating ? "收起悬浮窗":"悬浮字幕"),systemImage:"pip")
                }.buttonStyle(AccentButton())
                Spacer()
                Button {m.togglePause()} label:{
                    Label(m.t(m.isPaused ? "继续同传":"暂停同传"),systemImage:m.isPaused ? "play.fill":"pause.fill")
                }.keyboardShortcut("p",modifiers:[.command,.shift])
                Button(role:.destructive) {m.requestEnd()} label:{
                    Label(m.t("结束同传"),systemImage:"stop.fill").foregroundStyle(.red)
                }
            }.disabled(!m.canEnd).controlSize(.large).padding(.vertical,18)
        }.padding(.horizontal,32)
    }
}
