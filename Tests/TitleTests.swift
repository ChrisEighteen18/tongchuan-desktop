#if TITLE_TESTS
import Foundation

@main enum TitleTests {
    static func main() async {
        var record = SessionRecord(title:"2026",source:.both,from:.en,to:.zh)
        precondition(RecordTitle.suggest(record,ui:.zh) == nil)
        let first = record.ingest("Hello everyone!",channel:.mic,final:true,at:0)!
        record.merge("大家好！", for:first)
        precondition(RecordTitle.suggest(record,ui:.en) == nil)
        precondition(RecordTitle.suggest(record,ui:.zh) == nil)
        let line = record.ingest("Autumn product launch in Shanghai",channel:.system,final:true,at:2)!
        record.merge("上海秋季新品发布会。", for:line)
        precondition(RecordTitle.suggest(record,ui:.zh) == "上海秋季新品发布会")
        precondition(RecordTitle.suggest(record,ui:.en) == "Autumn product launch in Shanghai")
        record.lines = []
        let long = String(repeating:"上海秋季新品发布会",count:15)
        let zh = record.ingest(long,channel:.mic,final:true,at:3,direction:Direction(from:.zh,to:.en))!
        record.merge("A detailed discussion of the Shanghai autumn product launch and the budget",for:zh)
        precondition(RecordTitle.suggest(record,ui:.zh)?.count == 20)
        precondition(RecordTitle.suggest(record,ui:.en)!.count <= 54)
        record.title = long + "\n\n" + long
        record.customTitle = true
        precondition(RecordTitle.suggest(record,ui:.zh) == nil)
        let refinement = await RecordTitle.refine(record, ui:.zh)
        precondition(refinement == nil)
        precondition(record.export(.txt,mode:.bilingual).hasPrefix(record.title + "\n"))
        print("PASS short titles, language direction, greeting filter, long multiline custom title protection")
    }
}
#endif
