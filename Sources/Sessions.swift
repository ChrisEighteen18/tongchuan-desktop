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
                    Text(record.title).lineLimit(1).font(.system(size:14,weight:.semibold))
                    Text(m.pair(record)).lineLimit(1).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(record.date,format:.dateTime.year().month().day()).foregroundStyle(.secondary).font(.callout)
                Text(TimeFormat.clock(Int(record.duration))).monospacedDigit().foregroundStyle(.secondary).font(.callout)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.padding(13).background(hover ? Color.brand.opacity(0.045) : Color.fog,in:RoundedRectangle(cornerRadius:12))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover = $0}
    }
}
struct History: View {
    @EnvironmentObject var m:LiveModel
    @State private var query = ""
    var body: some View {
        let items = m.records.filter { $0.matches(query.trimmingCharacters(in:.whitespacesAndNewlines)) }
        VStack(alignment:.leading,spacing:22) {
            PageTitle(m.t("历史记录"))
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(m.t("搜索标题、原文或译文"),text:$query).textFieldStyle(.plain)
                if !query.isEmpty {CloseButton(title:m.t("清除")) {query = ""}}
            }.padding(.horizontal,14).frame(height:44).surface(12)
            if items.isEmpty {
                ContentUnavailableView(m.t(query.isEmpty ? "暂无历史记录":"没有匹配的记录"),
                    systemImage:query.isEmpty ? "clock.arrow.circlepath":"magnifyingglass",
                    description:Text(m.t(query.isEmpty ? "结束同传后，保存的文字会出现在这里。" : "换个关键词试试。")))
            } else {
                ScrollView {LazyVStack(spacing:9){ForEach(items){item in RecordRow(record:item)}}}
            }
        }.padding(.horizontal,34).padding(.top,28).padding(.bottom,24)
    }
}

private struct ModePicker:View {
    @EnvironmentObject var m:LiveModel
    @Binding var mode: CaptionMode
    var body: some View {
        Picker(m.t("字幕显示"),selection:$mode) {
            ForEach(CaptionMode.allCases) { option in Text(m.t(option.label)).tag(option) }
        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:380)
    }
}
private struct Transcript: View {
    @EnvironmentObject var m:LiveModel
    let record: SessionRecord
    let mode:CaptionMode
    var follow = false
    var query = ""
    var body:some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(query.isEmpty ? record.lines:record.lines.filter{$0.matches(query)}) { line in
                        VStack(alignment:.leading,spacing:8) {
                            HStack(spacing:8) {
                                Text(TimeFormat.clock(Int(line.start))).monospacedDigit()
                                if record.source == .both {Label(m.t(line.channel.label),systemImage:line.channel.icon)}
                                if record.from != record.to {
                                    let direction = record.direction(for:line)
                                    Text(m.t(direction.from.label) + " → " + m.t(direction.to.label))
                                }
                                if !line.isFinal {Image(systemName:"waveform").foregroundStyle(Color.brand)}
                            }.font(.caption).foregroundStyle(.secondary)
                            if mode != .translated || line.translation.isEmpty || (!line.ready && line.isFinal) {
                                Text(line.original).font(.system(size:mode == .original ? 18:16)).lineSpacing(4)
                                    .foregroundStyle(mode == .original || line.translation.isEmpty || (!line.ready && line.isFinal) ? Color.primary:.secondary)
                            }
                            if mode != .original && (line.ready || (!line.isFinal && !line.translation.isEmpty)) {
                                Text(line.translation).font(.system(size:18,weight:.medium)).lineSpacing(4)
                            }
                        }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.vertical,17)
                        Divider()
                    }
                    Color.clear.frame(height:8).id("tail")
                }.padding(.horizontal,4)
            }
            .onChange(of:record.latest) {_,_ in if follow {proxy.scrollTo("tail",anchor:.bottom)}}
            .onChange(of:follow,initial:true) {_,on in if on {proxy.scrollTo("tail",anchor:.bottom)}}
        }
    }
}

struct Details: View {
    @EnvironmentObject var m:LiveModel
    let record:SessionRecord
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var title = ""
    @State private var query = ""
    @State private var mode:CaptionMode = .bilingual
    var saved:Bool {m.records.contains{$0.id == record.id}}
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Button {m.page = .history} label:{Label(m.t("历史记录"),systemImage:"chevron.left")}
                    .buttonStyle(.borderless)
                Spacer()
                if saved {
                    Button {title = record.title; editing = true} label:{Label(m.t("重命名"),systemImage:"pencil")}
                    Button(role:.destructive) {confirmDelete = true} label:{Image(systemName:"trash")}.help(m.t("删除记录"))
                } else {
                    Button(m.t("保存到历史")) {m.saveSelected(title:record.title)}
                }
                Menu {
                    Button("TXT") {m.export(record,.txt,mode:mode)}
                    Button("SRT") {m.export(record,.srt,mode:mode)}
                } label: {Label(m.t("导出"),systemImage:"square.and.arrow.up")}.fixedSize()
            }.controlSize(.large)
            PageTitle(record.title).lineLimit(2).textSelection(.enabled)
            if !saved {
                Label(m.t("此记录尚未保存，请在离开前保存或导出。"),systemImage:"info.circle").foregroundStyle(.orange)
            }
            HStack {
                Text(record.date,format:.dateTime.year().month().day().hour().minute())
                Text("·")
                Text(m.pair(record))
                Spacer()
                Label(TimeFormat.clock(Int(record.duration)),systemImage:"clock").monospacedDigit()
            }.foregroundStyle(.secondary)
            HStack {
                if record.from != record.to {ModePicker(mode:$mode)}
                Spacer()
                TextField(m.t("搜索字幕"),text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:210)
            }
            Divider()
            if !query.isEmpty && !record.lines.contains(where:{$0.matches(query)}) {
                ContentUnavailableView(m.t("没有匹配的记录"),systemImage:"magnifyingglass")
            } else {
                Transcript(record:record,mode:record.from == record.to ? .original:mode,query:query)
            }
        }.padding(.horizontal,32).padding(.vertical,24)
        .alert(m.t("重命名"),isPresented:$editing) {
            TextField(m.t("记录名称"),text:$title)
            Button(m.t("取消"),role:.cancel){}
            Button(m.t("保存")){m.saveSelected(title:title)}.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
        .alert(m.t("删除此记录？"),isPresented:$confirmDelete) {
            Button(m.t("取消"),role:.cancel){}
            Button(m.t("删除"),role:.destructive){m.deleteSelected()}
        } message:{Text(m.t("删除后无法恢复。"))}
    }
}

private struct ActiveDirections: View {
    @EnvironmentObject var m:LiveModel
    var body: some View {
        HStack(spacing:12) {
            if m.source == .both {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:18) {
                        route(.system)
                        route(.mic)
                    }
                    VStack(alignment:.leading,spacing:6) {
                        route(.system)
                        route(.mic)
                    }
                }
            } else {
                route(m.source == .mic ? .mic : .system)
            }
            Spacer(minLength:0)
            Button {m.swapDirections()} label:{
                Label(m.t("切换方向"),systemImage:"arrow.left.arrow.right")
            }.disabled(!m.canEnd)
                .keyboardShortcut("r",modifiers:[.command,.shift])
                .fixedSize()
        }.padding(.horizontal,13).padding(.vertical,9)
            .background(Color.brand.opacity(0.065),in:RoundedRectangle(cornerRadius:11))
    }
    private func route(_ channel:Channel) -> some View {
        let input = m.inputLanguage(channel)
        let output = input == m.from ? m.to : m.from
        return HStack(spacing:7) {
            Label(m.t(channel.label),systemImage:channel.icon).foregroundStyle(.secondary)
            Text(m.t(input.label) + " → " + m.t(output.label)).fontWeight(.medium)
        }.font(.callout).accessibilityElement(children:.combine)
    }
}

struct LiveScreen: View {
    @EnvironmentObject var m:LiveModel
    let record:SessionRecord
    @State private var follow = true
    var body: some View {
        VStack(spacing:0) {
            VStack(spacing:14) {
                HStack(spacing:10) {
                    Circle().fill(m.phase == .live ? Color.green : Color.orange).frame(width:10,height:10)
                    Text(m.sessionStatus).font(.headline)
                    Text(m.elapsed).font(.system(size:16,weight:.medium,design:.monospaced))
                    Spacer()
                    Text(m.pair(record)).fontWeight(.semibold)
                        .foregroundStyle(record.isTwoWay ? Color.brand : Color.secondary)
                }
                if record.isTwoWay {ActiveDirections()}
                HStack {
                    if record.from != record.to {ModePicker(mode:$m.mode)}
                    Spacer()
                    Toggle(m.t("跟随最新字幕"),isOn:$follow).toggleStyle(.switch).controlSize(.small)
                }
            }.padding(.vertical,22)
            Divider()
            if record.lines.isEmpty {
                ContentUnavailableView(m.t(m.isPaused ? "已暂停":"等待声音"),systemImage:m.isPaused ? "pause.circle":"waveform",
                    description:Text(m.t(record.source.explanation)))
            } else {
                Transcript(record:record,mode:record.from == record.to ? .original:m.mode,follow:follow)
            }
            Divider()
            HStack {
                Meters()
                Spacer()
                if !m.canEnd {
                    ProgressView().controlSize(.small)
                    if m.phase != .switching {
                        Text(m.t(m.phase == .preparing ? "正在准备语音模型和声音权限…":"正在处理最后一句…"))
                    }
                    if m.phase == .preparing {Button(m.t("取消")) {m.cancelPreparation()}}
                }
            }.padding(.top,12)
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
            }.disabled(!m.canEnd).controlSize(.large).padding(.vertical,20)
        }.padding(.horizontal,32)
    }
}
