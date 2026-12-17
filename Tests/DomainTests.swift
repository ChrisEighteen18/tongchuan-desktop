#if DOMAIN_TESTS
import Foundation

@main
enum DomainTests {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private static func check(_ ok: Bool, _ message: String, line: Int = #line) throws {
        if !ok { throw Failure(description: "DomainTests.swift:\(line) \(message)") }
    }

    private static func session() -> SessionRecord {
        SessionRecord(title: "Team Sync", date: Date(timeIntervalSinceReferenceDate: 1234),
                      source: .both, from: .en, to: .zh)
    }

    static func main() {
        do {
            try check(TranscriptNormalizer.normalize("The meeting starts at 330 tomorrow afternoon.",language:.en) == "The meeting starts at 3:30 tomorrow afternoon.", "clock after recognition")
            try check(TranscriptNormalizer.normalize("Meet at 1120 AM.",language:.en) == "Meet at 11:20 AM.", "two-digit clock")
            for plain in ["Price was 330 this morning", "Flight 1230", "The meeting starts at 396 tomorrow afternoon.", "See you at 330", "We begin at 2026 this evening.", "ID 330 tomorrow afternoon."] {
                try check(TranscriptNormalizer.normalize(plain,language:.en) == plain, "don't invent a time")
            }
            try check(TranscriptNormalizer.normalize(", . Please do not cancel it.",language:.en) == "Please do not cancel it.", "boundary punctuation")
            try check(TranscriptNormalizer.normalize(".NET",language:.en) == ".NET", "proper names")
            try check(TranscriptNormalizer.normalize(".50",language:.en) == ".50", "decimal")
            try channelsAndPause()
            try delayedTranslations()
            try switchingAndDirection()
            try languageCorrections()
            try legacyCompatibility()
            try simultaneousExport()
            try searchAndExport()
            try storage()
            print("PASS Domain: per-line directions, switching, old records, delayed translations, TXT/SRT overlap, local files")
        } catch {
            FileHandle.standardError.write(Data("FAIL \(error)\n".utf8))
            exit(1)
        }
    }

    private static func switchingAndDirection() throws {
        var item = session()
        item.bidirectional = true
        let forward = Direction(from: .en, to: .zh)
        let reverse = forward.inverse
        try check(item.isTwoWay && reverse.from == .zh && reverse.inverse == forward,
                  "A two-way session should preserve both directions")
        guard let a = item.ingest("Wait", channel: .system, final: false, at: 0, direction: forward),
              let b = item.ingest("等一下", channel: .mic, final: false, at: 0.1, direction: reverse)
        else { throw Failure(description: "Missing partial captions") }
        try check(item.ingest("", channel: .mic, final: true, at: 0.2, direction: forward) == nil
                  && !item.lines[1].isFinal, "A wrong-direction final closed the microphone caption")
        guard let c = item.ingest("Hello", channel: .mic, final: true, at: 0.3, direction: forward)
        else { throw Failure(description: "Dropped the switched input") }
        try check(c.id != b.id && !item.lines[0].isFinal && item.lines[1].isFinal &&
                  item.lines[1].original == b.original && item.lines[1].direction == reverse,
                  "Switching rewrote a partial or finalized the other input")
        try check(item.merge("你好", for: c) && item.merge("Wait a moment.", for: b)
                  && item.merge("稍等", for: a), "Delayed exact replies failed")
        var wrong = c
        wrong.direction = reverse
        try check(!item.merge("wrong", for: wrong), "Wrong language overwrote a translation")
        wrong = c
        wrong.channel = .system
        try check(!item.merge("wrong", for: wrong) && item.latest?.translation == "你好",
                  "Wrong channel overwrote a translation")
        item.ingest("Wait here", channel: .system, final: false, at: 1, direction: forward)
        try check(!item.lines[0].ready && !item.matches("稍等"), "Stale result marked current")
        item.ingest("", channel: .system, final: true, at: 1.5, direction: forward)
        try check(item.lines[0].translation.isEmpty && !item.merge("等", for: a),
                  "Empty final kept a stale prefix translation")
        try check(item.lines[1].translation == "Wait a moment." && item.lines[2].translation == "你好",
                  "Record does not reflect the directions actually spoken")
        let encoded = try JSONEncoder().encode(item)
        let restored = try JSONDecoder().decode(SessionRecord.self, from: encoded)
        try check(restored == item && restored.isTwoWay && restored.direction(for: b) == reverse,
                  "Direction missing after reopening history")
        item.to = item.from
        try check(!item.isTwoWay, "Transcription-only pair must not report two-way translation")
    }

    private static func languageCorrections() throws {
        var item = session()
        item.bidirectional = true
        let pair = Direction(from: .en, to: .zh)
        let provisional = item.ingest("Hey", channel: .system, final: false, at: 0.2, direction: pair, revising: true, until: 1.8)!
        item.lines[0].marked = true
        try check(item.merge("嗨", for: provisional), "Provisional translation missing")
        let corrected = item.ingest("会议", channel: .system, final: true, at: 0.4, direction: pair.inverse,
                                    revising: true, until: 1.5)!
        try check(item.lines.count == 1 && corrected.id == provisional.id && corrected.marked == true &&
                  corrected.direction == pair.inverse && corrected.start == 0.4 && corrected.end == 1.5,
                  "Corrected hypothesis must keep one caption, its bookmark and time range")
        try check(corrected.translation.isEmpty && !item.merge("late", for: provisional) &&
                  item.merge("Meeting", for: corrected), "Incorrect language persisted after correction")
        try check(item.export(.txt, mode: .bilingual).contains("★ 会议") &&
                  !item.export(.srt, mode: .bilingual).contains("★"), "Wrong bookmark format in export")
        let next = item.ingest("New", channel: .system, final: false, at: 7, direction: pair, revising: true, until: 8)!
        let late = item.ingest("迟到的句子", channel: .system, final: true, at: 3, direction: pair.inverse,
                               revising: true, until: 4.5)!
        try check(item.latest?.id == next.id && item.lines.map(\.id) == [corrected.id,late.id,next.id] &&
                  !item.lines[2].isFinal && item.merge("Late sentence", for: late),
                  "Late insertion overwrote the active row, stole focus or changed history order")
        let nextFinal = item.ingest("New line", channel: .system, final: true, at: 7, direction: pair,
                                    revising: true, until: 9)!
        try check(nextFinal.id == next.id && item.lines.count == 3 && item.lines[1].translation == "Late sentence",
                  "Final after a delayed insert lost its row")
        item.lines[1].marked = true
        try check(item.ingest("wrong channel", channel: .mic, final: true, at: 3.1, direction: pair,
                              revising: true, until: 4.4, replacingID: late.id) == nil &&
                  item.ingest("unknown", channel: .system, final: true, at: 3.1, direction: pair,
                              revising: true, until: 4.4, replacingID: UUID()) == nil,
                  "A stale or cross-channel correction rewrote a caption")
        let changed = item.ingest("Revised phrase", channel: .system, final: true, at: 3.1, direction: pair,
                                  revising: true, until: 4.4, replacingID: late.id)!
        try check(changed.id == late.id && changed.marked == true && changed.translation.isEmpty &&
                  item.lines.count == 3 && item.latest?.id == next.id &&
                  !item.merge("Old route", for: late) && item.merge("修正后的短语", for: changed),
                  "Revising a weak final lost identity or retained an invalid translation")
        item.customTitle = true
        item.title = "..\n../部分:章节\\分隔\n" + String(repeating: "界", count: 300) + "终"
        let filename = item.exportName(.txt)
        try check(filename.utf8.count <= 228 && filename.hasSuffix(".txt") && !filename.hasPrefix(".") &&
                  !filename.contains("\n") && !filename.contains("/") && !filename.contains(":") &&
                  !filename.contains("\\") && item.export(.txt, mode: .bilingual).hasPrefix(item.title),
                  "Export filename escaped its directory, or title text was truncated")
        let roundTrip = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(item))
        try check(roundTrip == item, "Title or bookmark did not round-trip")
    }

    private static func legacyCompatibility() throws {
        let legacy = """
        {"id":"3CFCE54B-9DB9-4EE0-A08C-E3AAC7533B57","title":"Legacy","date":0,
         "duration":4,"source":"both","from":"en-US","to":"zh-CN",
         "lines":[{"id":"ACC8AD49-67A2-417E-87A4-4A5E3A1669BB","channel":"mic","start":1,"end":2,
                   "original":"Welcome","translation":"欢迎","translatedFrom":"Welcome","isFinal":true}]}
        """
        let old = try JSONDecoder().decode(SessionRecord.self, from: Data(legacy.utf8))
        let previous = Direction(from: .en, to: .zh)
        try check(!old.isTwoWay && old.lines.first?.direction == nil &&
                  old.direction(for: old.lines[0]) == previous, "Old microphone recording was reversed")
        try check(old.export(.txt, mode: .bilingual) == "Legacy\n英语 → 简体中文\n\n[00:01] [麦克风] Welcome\n欢迎\n",
                  "Legacy single-direction TXT changed")
    }

    private static func simultaneousExport() throws {
        var item = session()
        item.bidirectional = true
        item.duration = 4
        let forward = Direction(from: .en, to: .zh)
        let a = item.ingest("Hello", channel: .system, final: true, at: 0, direction: forward)!
        let b = item.ingest("你好", channel: .mic, final: true, at: 0, direction: forward.inverse)!
        item.ingest("Next\r\n \n\nline", channel: .system, final: true, at: 0.449, direction: forward)
        item.ingest("Bye", channel: .mic, final: true, at: 0.45, direction: forward)
        item.merge("你好！", for: a)
        item.merge("Hi!", for: b)
        let txt = item.export(.txt, mode: .translated)
        try check(txt.hasPrefix("Team Sync\n英语 ↔ 简体中文\n\n") &&
                  txt.contains("[电脑声音 · 英语 → 简体中文] 你好！") &&
                  txt.contains("[麦克风 · 简体中文 → 英语] Hi!") &&
                  txt.contains("[麦克风 · 英语 → 简体中文] Bye"), "Wrong TXT direction or fallback")
        let expected = """
        1
        00:00:00,000 --> 00:00:00,450
        Hello
        你好！
        你好
        Hi!
        Next
        line

        2
        00:00:00,450 --> 00:00:02,650
        Bye

        """
        try check(item.export(.srt, mode: .bilingual) == expected, "Concurrent SRT cues overlap or lose text")
        item.lines.swapAt(0, 3)
        let original = item.export(.srt, mode: .original)
        try check(original.hasPrefix("1\n00:00:00,000 --> 00:00:00,450\n") &&
                  original.hasSuffix("00:00:00,450 --> 00:00:02,650\nBye\n") &&
                  !original.contains("Hi!"), "SRT ordering or original-only mode incorrect")
    }

    private static func channelsAndPause() throws {
        try check(Source.both.channels == [.system, .mic] && Source.mic.channels == [.mic]
                  && Source.system.channels == [.system], "Wrong capture sources")
        var item = session()
        item.ingest(" \n", channel: .mic, final: true, at: 0)
        try check(item.lines.isEmpty && item.latest == nil, "Blank input created a caption")
        guard let a = item.ingest(" All ", channel: .system, final: false, at: -0.5),
              let b = item.ingest("OK", channel: .mic, final: false, at: 0.25),
              let c = item.ingest("All set\n", channel: .system, final: false, at: 1) else {
            throw Failure(description: "Dropped interleaved input")
        }
        try check(a.id == c.id && a.id != b.id && item.lines == [c, b] && item.latest == c,
                  "An update to the first channel should keep its position and become latest")
        try check(a.original == "All" && c.original == "All set" && c.start == 0 && c.end == 1,
                  "Whitespace or timestamps invalid")
        item.ingest(" ", channel: .mic, final: true, at: 1.25)
        try check(item.lines.count == 2 && item.lines[1].isFinal && item.lines[1].original == "OK"
                  && !item.lines[0].isFinal, "Empty final should close just its own channel")
        item.ingest("Yes", channel: .mic, final: false, at: 2)
        item.finalize()
        let paused = item.lines
        item.finalize()
        try check(paused.count == 3 && paused.allSatisfy(\.isFinal) && paused == item.lines,
                  "Pause should finalize every active channel exactly once")
        item.ingest("Next", channel: .system, final: true, at: 3.5)
        item.ingest("Ready", channel: .mic, final: true, at: 4)
        try check(item.lines.count == 5 && item.lines.starts(with: paused)
                  && Set(item.lines.map(\.id)).count == 5, "Resuming overwrote earlier captions")
    }

    private static func delayedTranslations() throws {
        var item = session()
        guard let short = item.ingest("Go", channel: .system, final: false, at: 0),
              let long = item.ingest("Go north", channel: .system, final: false, at: 1),
              let mic = item.ingest("Hello", channel: .mic, final: false, at: 2) else {
            throw Failure(description: "Dropped translation request")
        }
        try check(item.merge("走", for: short) && !item.lines[0].ready,
                  "A partial translation must not be marked complete")
        try check(item.merge(" 往北走\n", for: long) && item.lines[0].ready,
                  "Full translation not applied")
        try check(!item.merge("走", for: short) && item.lines[0].translation == "往北走",
                  "A late prefix overwrote a newer translation")
        try check(!item.merge("  \n", for: long) && item.lines[0].ready,
                  "A blank response erased the last successful translation")
        try check(item.latest == mic, "A delayed translation stole focus from the other channel")
        guard let fixed = item.ingest("Go south", channel: .system, final: true, at: 3) else {
            throw Failure(description: "Final result missing")
        }
        try check(fixed.translation.isEmpty && !item.merge("往北走", for: long)
                  && !item.merge("走", for: short), "Stale translation survived a correction")
        item.finalize()
        try check(item.merge("你好", for: mic) && item.lines[1].ready && item.latest == fixed,
                  "Late exact matches after pause should update their original caption")
        try check(!item.merge("过期", for: mic) && item.lines[1].translation == "你好",
                  "A late provisional reply overwrote an already committed translation")
        var other = mic
        other.id = UUID()
        try check(!item.merge("wrong session", for: other), "Accepted an unrelated request")
    }

    private static func searchAndExport() throws {
        for (n, expected) in [(-9, "00:00"), (9, "00:09"), (60, "01:00"), (3599, "59:59"),
                              (3600, "01:00:00"), (3661, "01:01:01"), (360000, "100:00:00")] {
            try check(TimeFormat.clock(n) == expected, "Bad clock at \(n) seconds")
        }
        var item = session()
        item.duration = 3600.75
        item.lines = [
            Caption(channel: .system, start: 0.125, end: 1, original: "Welcome",
                    translation: "欢迎", isFinal: true, translatedFrom: "Welcome"),
            Caption(channel: .mic, start: 1.5, end: 2, original: "Thanks",
                    translation: "旧译", translatedFrom: "Thank"),
            Caption(channel: .system, start: 3600.25, end: 3600.5, original: "Goodbye", isFinal: true)
        ]
        try check(item.matches("") && item.matches("sYnc") && item.matches("WELCome")
                  && item.matches("欢迎") && !item.matches("xyz") && !item.matches("旧译"),
                  "Search missed current text or matched a stale translation")
        let txt = """
        Team Sync
        英语 → 简体中文

        [00:00] [电脑声音] Welcome
        欢迎

        [00:01] [麦克风] Thanks

        [01:00:00] [电脑声音] Goodbye

        """
        try check(item.export(.txt, mode: .bilingual) == txt, "TXT content or line breaks changed")
        let original = item.export(.txt, mode: .original) { "[\($0)]" }
        try check(original.contains("[英语] → [简体中文]") && original.contains("[[麦克风]] Thanks")
                  && !original.contains("欢迎"), "TXT localization or original-only mode failed")
        let srt = """
        1
        00:00:00,125 --> 00:00:01,500
        欢迎

        2
        00:00:01,500 --> 00:00:03,700
        Thanks

        3
        01:00:00,250 --> 01:00:00,750
        Goodbye

        """
        try check(item.export(.srt, mode: .translated) == srt,
                  "SRT numbering, millisecond timing or missing-translation fallback failed")
        try check(item.export(.srt, mode: .bilingual) == srt.replacingOccurrences(of: "欢迎", with: "Welcome\n欢迎"),
                  "Bilingual SRT text changed")
    }

    private static func storage() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/inn-domain-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let store = RecordStore(directory: root.appendingPathComponent("Records", isDirectory: true))
        func permissions(_ url: URL) throws -> Int? {
            try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
        let empty = try store.read()
        try check(empty.items.isEmpty && empty.skipped == 0, "First launch should have no records")
        var old = session()
        try store.write(old)
        old.title = "中文 / 修改后的标题"
        try store.write(old)
        var recent = session()
        recent.date = old.date.addingTimeInterval(1)
        recent.duration = 3
        recent.ingest("你好", channel: .mic, final: false, at: 1)
        try store.write(recent)
        try check(try permissions(store.directory) == 0o700, "Record directory is not private")
        try check(try permissions(store.file(old.id)) == 0o600, "Replaced record is not private")
        try check(try permissions(store.file(recent.id)) == 0o600, "New record is not private")
        recent.finalize()
        let loaded = try store.read()
        try check(loaded.skipped == 0 && loaded.items == [recent, old],
                  "Record ordering, overwrite, Unicode or recovery of interrupted sessions failed")

        // A failed encoding must leave the existing file readable.
        var invalid = old
        invalid.duration = .nan
        do {
            try store.write(invalid)
            throw Failure(description: "Non-finite duration was written")
        } catch is EncodingError {}
        try Data("{".utf8).write(to: store.file(UUID()))
        try JSONEncoder().encode(old).write(to: store.file(UUID())) // File name does not match the record ID.
        var impossible = session()
        impossible.duration = -1
        try JSONEncoder().encode(impossible).write(to: store.file(impossible.id))
        var reversed = session()
        reversed.lines = [Caption(channel: .mic, start: 4, end: 2, original: "bad")]
        try JSONEncoder().encode(reversed).write(to: store.file(reversed.id))
        for name in ["notes.txt", ".temporary.json"] {
            try Data().write(to: store.directory.appendingPathComponent(name))
        }
        let recovered = try store.read()
        try check(recovered.skipped == 4 && recovered.items == [recent, old],
                  "Corrupt files affected healthy records or were counted incorrectly")
        try store.remove(old.id)
        try store.remove(old.id)
        try check(try store.read().items == [recent], "Deleting a record changed another record")
        let blocked = RecordStore(directory: store.file(recent.id))
        do {
            try blocked.write(old)
            throw Failure(description: "Storage error was hidden")
        } catch is CocoaError {}
        try check(try store.read().items == [recent], "Storage error damaged valid records")
    }
}
#endif
