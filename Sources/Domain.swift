import Foundation

enum Channel: String, CaseIterable, Hashable, Codable, Sendable {
    case system, mic
    var label: String { self == .system ? "电脑声音" : "麦克风" }
    var icon: String { self == .system ? "desktopcomputer" : "mic.fill" }
}
enum Source: String, CaseIterable, Codable, Identifiable {
    case system, mic, both
    var id: Self { self }
    var channels: Set<Channel> {
        switch self { case .system: [.system]; case .mic: [.mic]; case .both: [.system,.mic] }
    }
    var label: String {
        switch self { case .system: "电脑声音"; case .mic: "麦克风"; case .both: "同时收音" }
    }
    var example: String {
        switch self { case .system: "看视频、听网课、旁听会议"; case .mic: "面对面交流、现场讲座"; case .both: "线上会议、远程交流" }
    }
    var explanation: String {
        switch self {
        case .system: "仅翻译电脑播放的声音，不开启麦克风。"
        case .mic: "仅翻译身边的对话和现场发言。"
        case .both: "同时翻译电脑和麦克风的声音。"
        }
    }
    var icon: String {
        switch self { case .system: "desktopcomputer"; case .mic: "mic.fill"; case .both: "waveform" }
    }
}
enum Tongue: String, CaseIterable, Codable, Identifiable, Sendable {
    case zh = "zh-CN", en = "en-US", de = "de-DE", fr = "fr-FR", ja = "ja-JP", es = "es-ES", it = "it-IT", ko = "ko-KR"
    var id: Self { self }
    var short: String { String(rawValue.prefix(2)) }
    var speechLocale: Locale { Locale(identifier: rawValue) }
    var translationLanguage: Locale.Language { Locale.Language(identifier: self == .zh ? "zh-Hans" : short) }
    var native: String {
        switch self {case .zh: "简体中文";case .en:"English";case .de:"Deutsch";case .fr:"Français";case .ja:"日本語";case .es:"Español";case .it:"Italiano";case .ko:"한국어"}
    }
    var label: String {
        switch self {case .zh:"简体中文";case .en:"英语";case .de:"德语";case .fr:"法语";case .ja:"日语";case .es:"西班牙语";case .it:"意大利语";case .ko:"韩语"}
    }
    static let interfaces: [Tongue] = [.zh,.en,.de,.fr,.ja,.es,.it]
}
struct Direction: Hashable, Codable, Sendable {
    let from: Tongue
    let to: Tongue
    var inverse: Direction { Direction(from: to, to: from) }
}
enum CaptionMode: String, CaseIterable, Codable, Identifiable {
    case bilingual, original, translated
    var id: Self { self }
    var label: String {
        switch self { case .bilingual: "双语"; case .original: "仅原文"; case .translated: "仅译文" }
    }
}
enum TimeFormat {
    static func clock(_ seconds: Int) -> String {
        let n = max(seconds,0)
        return (n >= 3600 ? String(format:"%02d:",n/3600) : "") + String(format:"%02d:%02d",n/60%60,n%60)
    }
}
struct Caption: Codable, Identifiable, Equatable {
    var id = UUID()
    var channel: Channel
    var start: Double
    var end: Double
    var original: String
    var translation = ""
    var isFinal = false
    var translatedFrom = ""
    var direction: Direction? = nil
    var marked: Bool? = nil
    var ready: Bool { !translation.isEmpty && translatedFrom == original }

    mutating func finalize() {
        isFinal = true
        if !ready {
            translation = ""
            translatedFrom = ""
        }
    }

    func matches(_ q: String) -> Bool {
        q.isEmpty || original.localizedCaseInsensitiveContains(q) || (ready && translation.localizedCaseInsensitiveContains(q))
    }
}
struct SessionRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var date = Date()
    var duration = 0.0
    var source: Source
    var from: Tongue
    var to: Tongue
    var lines: [Caption] = []
    var latestID: UUID?
    // Legacy records predate two-way translation, including sessions that used both inputs.
    var bidirectional: Bool? = nil
    var customTitle: Bool? = nil
    var isTwoWay: Bool { from != to && bidirectional == true }
    func direction(for line: Caption) -> Direction {
        line.direction ?? Direction(from: from, to: to)
    }
    var latest: Caption? { latestID.flatMap { id in lines.last(where: { $0.id == id }) } ?? lines.last }
    func matches(_ q: String) -> Bool {
        q.isEmpty || title.localizedCaseInsensitiveContains(q) || lines.contains { $0.matches(q) }
    }

    // Each channel has at most one unfinished segment. Interleaving does not change its identity.
    @discardableResult
    mutating func ingest(_ raw: String, channel: Channel, final: Bool, at time: Double,
                         direction: Direction? = nil, revising: Bool = false, until end: Double? = nil,
                         replacing: ClosedRange<Double>? = nil) -> Caption? {
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let route = direction ?? Direction(from: from, to: to)
        if let replacing {
            guard final, !text.isEmpty, let end, let index = lines.lastIndex(where: {
                $0.channel == channel && $0.isFinal && abs($0.start - replacing.lowerBound) < 0.05 &&
                    abs($0.end - replacing.upperBound) < 0.15
            }) else { return nil }
            lines[index] = Caption(id: lines[index].id, channel: channel, start: max(0, time),
                                   end: max(0, time, end), original: text, isFinal: true,
                                   direction: direction, marked: lines[index].marked)
            return lines[index]
        }
        let previous = lines.lastIndex { $0.channel == channel }
        // A delayed final can fill a gap before a newer sentence. It must not
        // replace the active preview, steal floating-caption focus or reorder history.
        if revising, final, !text.isEmpty, let end, let previous,
           time < lines[previous].start - 0.12, end <= lines[previous].start + 0.12 {
            let late = Caption(channel: channel, start: max(0, time), end: max(0, time, end),
                               original: text, isFinal: true, direction: direction)
            let index = lines.firstIndex { $0.start > time } ?? lines.endIndex
            lines.insert(late, at: index)
            return late
        }
        let active = previous.flatMap { lines[$0].isFinal ? nil : $0 }
        let sameDirection = active.map { self.direction(for: lines[$0]) == route } ?? false
        if text.isEmpty {
            guard final, sameDirection, let active else { return nil }
            lines[active].finalize()
            lines[active].end = max(end ?? time, lines[active].end)
            return lines[active]
        }
        let index: Int
        if let active, sameDirection || revising {
            // A more reliable hypothesis for the same time window can change language.
            // Preserve the row identity (including its bookmark), never a stale translation.
            index = active
            if !sameDirection {
                lines[index].direction = direction
                lines[index].translation = ""
                lines[index].translatedFrom = ""
            }
        } else {
            if let active { lines[active].finalize() }
            index = lines.count
            lines.append(Caption(channel: channel, start: max(0,time), end:max(0,time),
                                 original:text, direction:direction))
        }
        if !text.hasPrefix(lines[index].translatedFrom) {
            lines[index].translation = ""; lines[index].translatedFrom = ""
        }
        lines[index].original = text
        if final { lines[index].finalize() }
        if revising, let end {
            // The final recognizer may have more accurate word boundaries than
            // the first preview. Use its audio times, never callback latency.
            lines[index].start = max(0, time)
            lines[index].end = max(lines[index].start, end)
        } else {
            lines[index].end = max(end ?? time, lines[index].end)
        }
        latestID = lines[index].id
        return lines[index]
    }
    @discardableResult
    mutating func merge(_ text: String, for request: Caption) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let i = lines.lastIndex(where: { $0.id == request.id }),
              lines[i].channel == request.channel,
              direction(for: lines[i]) == direction(for: request),
              request.isFinal || !lines[i].isFinal || !lines[i].ready,
              request.original.hasPrefix(lines[i].translatedFrom),
              lines[i].original == request.original || (!lines[i].isFinal && lines[i].original.hasPrefix(request.original)) else { return false }
        lines[i].translation = text.trimmingCharacters(in:.whitespacesAndNewlines)
        lines[i].translatedFrom = request.original
        return true
    }
    mutating func finalize() {
        for i in lines.indices where !lines[i].isFinal || (!lines[i].ready && !lines[i].translation.isEmpty) {
            lines[i].finalize()
        }
    }
    enum Format: String, CaseIterable { case txt, srt }
    func exportName(_ format: Format) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let stem = title.components(separatedBy: invalid).filter { !$0.isEmpty }.joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var name = ""
        for character in stem {
            guard name.utf8.count + character.utf8.count <= 224 else { break }
            name.append(character)
        }
        return (name.isEmpty ? "LingoWave" : name) + "." + format.rawValue
    }
    func export(_ format: Format, mode: CaptionMode, label: (String)->String = { $0 }) -> String {
        let ordered = lines.sorted { $0.start < $1.start }
        func subtitle(_ line: Caption) -> String {
            guard line.ready, mode != .original else { return line.original }
            return mode == .translated ? line.translation : line.original + "\n" + line.translation
        }
        if format == .txt {
            let pair = from == to ? label(from.label) + " · " + label("仅转写") :
                label(from.label) + (isTwoWay ? " ↔ " : " → ") + label(to.label)
            var entries = [title + "\n" + pair]
            for line in ordered {
                var source = label(line.channel.label)
                if isTwoWay {
                    let route = direction(for: line)
                    source += " · " + label(route.from.label) + " → " + label(route.to.label)
                }
                let bookmark = line.marked == true ? "★ " : ""
                entries.append("[\(TimeFormat.clock(Int(line.start)))] [\(source)] " + bookmark + subtitle(line))
            }
            return entries.joined(separator: "\n\n") + "\n"
        }

        // Round once to the output resolution. Simultaneous input must never produce
        // zero-length or overlapping cues in players that only show one cue at a time.
        func ms(_ time: Double) -> Int { Int((max(0, time) * 1000).rounded()) }
        func stamp(_ m: Int) -> String {
            String(format: "%02d:%02d:%02d,%03d", m/3600000, m/60000%60, m/1000%60, m%1000)
        }
        let minDuration = 450
        var entries: [String] = []
        var index = 0
        while index < ordered.count {
            let start = ms(ordered[index].start)
            var end = start + 2200
            var parts: [String] = []
            repeat {
                let line = ordered[index]
                // Blank lines terminate an SRT block. Preserve only actual text lines.
                let content = subtitle(line).components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                parts.append(contentsOf: content)
                end = max(end, ms(line.end) + 300)
                index += 1
            } while index < ordered.count && ms(ordered[index].start) < start + minDuration
            let next = index < ordered.count ? ms(ordered[index].start) : ms(duration)
            end = max(start + minDuration, min(end, next))
            if !parts.isEmpty {
                let timeline = stamp(start) + " --> " + stamp(end)
                entries.append("\(entries.count + 1)\n" + timeline + "\n" + parts.joined(separator: "\n"))
            }
        }
        return entries.isEmpty ? "" : entries.joined(separator: "\n\n") + "\n"
    }
}

// Individual atomic files make a crash or malformed file local to one session.
struct RecordStore {
    let directory: URL
    private let seal: (Data) throws -> Data
    private let open: (Data) throws -> Data
    private let suffix: String
    init(directory: URL? = nil, suffix: String = "json",
         seal: @escaping (Data) throws -> Data = { $0 }, open: @escaping (Data) throws -> Data = { $0 }) {
        self.suffix = suffix
        self.seal = seal
        self.open = open
        self.directory = directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("InnAIO Live/Records",isDirectory:true)
    }
    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + "." + suffix) }
    func read() throws -> (items:[SessionRecord], skipped:Int) {
        let fm = FileManager.default
        guard fm.fileExists(atPath:directory.path) else {return ([],0)}
        let files = try fm.contentsOfDirectory(at: directory,includingPropertiesForKeys:nil, options:[.skipsHiddenFiles])
        var items:[SessionRecord] = [], skipped = 0
        for url in files where url.pathExtension == suffix {
            do {
                var item = try JSONDecoder().decode(SessionRecord.self,from:open(Data(contentsOf:url)))
                guard item.id.uuidString == url.deletingPathExtension().lastPathComponent, item.duration >= 0, item.duration < 1e9,
                      item.lines.allSatisfy({ $0.start >= 0 && $0.end >= $0.start && $0.end < 1e9 }) else {skipped += 1;continue}
                item.finalize()
                items.append(item)
            } catch { skipped += 1 }
        }
        return (items.sorted { $0.date > $1.date },skipped)
    }
    func write(_ record: SessionRecord) throws {
        let fm = FileManager.default
        try fm.createDirectory(at:directory, withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let path = file(record.id)
        try seal(JSONEncoder().encode(record)).write(to:path,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
    }
    func remove(_ id: UUID) throws {
        if FileManager.default.fileExists(atPath:file(id).path){try FileManager.default.removeItem(at:file(id))}
    }
}

struct Strings {
    private let table: [String:[String]]
    init(url:URL? = Bundle.main.url(forResource:"Locales",withExtension:"json")) {
        if let url, let data=try? Data(contentsOf:url), let value=try? JSONDecoder().decode([String:[String]].self,from:data){table=value}else{table=[:]}
    }
    func get(_ key: String, _ ui: Tongue) -> String {
        guard ui != .zh, let index=Tongue.interfaces.firstIndex(of:ui),let group=table[key],group.indices.contains(index-1) else{return key}
        return group[index-1]
    }
}

// Speech may omit the colon in a clock time. Require both a scheduling
// expression and a time-of-day marker so IDs, quantities and years stay intact.
enum TranscriptNormalizer {
    private static let clock = try! NSRegularExpression(
        pattern: #"(?i)\b((?:(?:starts?|begins?|ends?|meet|arrives?|leaves?|depart(?:s)?)\s+at|scheduled\s+for|moved\s+to)\s+)(1[0-2]|[1-9])([0-5][0-9])(?=\s+(?:(?:today|tomorrow|this|yesterday|in the)\s+(?:morning|afternoon|evening|night)|[ap]\.?m)\b)"#)
    private static let strayPunctuation = try! NSRegularExpression(
        pattern: #"^(?:[.,…。，、!?！？]+\s+|[。，、！？]+)+(?=\p{L})"#)
    static func normalize(_ raw: String, language: Tongue) -> String {
        let text = strayPunctuation.stringByReplacingMatches(in:raw, range:NSRange(raw.startIndex...,in:raw), withTemplate:"")
        guard language == .en, text.contains(where: \.isNumber) else { return text }
        return clock.stringByReplacingMatches(in:text, range:NSRange(text.startIndex...,in:text),
                                               withTemplate:"$1$2:$3")
    }
}
