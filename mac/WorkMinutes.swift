import Foundation

struct MeetingAction:Codable,Equatable {
    let title:String
    let owner:String
    let deadline:String
    let line:Int
}

// Preserve row boundaries before evaluating repeated labels. Do not zip
// independent arrays of owners, actions and dates when one cell is missing.
struct WorkMinutes {
    static let labels=["待办事项","负责人","截止日期"]
    typealias Group=[String:WorkReview.Entry]
    let groups:[Group]
    let ambiguous:Bool
    private static func cells(_ line:String)->[String]? {
        var content=line.trimmingCharacters(in:CharacterSet(charactersIn:" "))
        let delimiter:Character
        if content.first=="|" {
            content.removeFirst()
            if content.last=="|" {content.removeLast()}
            delimiter="|"
        }else if content.contains("\t") {delimiter="\t"}
        else if content.contains(",") && !content.contains("\""){delimiter=","}
        else{return nil}
        return content.split(separator:delimiter,omittingEmptySubsequences:false)
            .map{$0.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"*")))}
    }
    init(_ rows:[String],data:inout [String:[WorkReview.Entry]]) {
        var table=[Group](),columns=[String:Int](),width=0
        var bad=false
        for (i,row) in rows.enumerated() {
            guard let cells=Self.cells(row) else{columns=[:];continue}
            let names=cells.map(WorkReview.clean)
            if names.contains("待办事项") && (names.contains("负责人") || names.contains("截止日期")) {
                columns=[:];width=cells.count
                for (j,name) in names.enumerated() where Self.labels.contains(name) {
                    if columns[name] != nil {bad=true}
                    columns[name]=j
                }
                continue
            }
            guard !columns.isEmpty else{continue}
            if cells.allSatisfy({$0.allSatisfy{"-: ".contains($0)}}){continue}
            guard width==cells.count else{bad=true;continue}
            var group=Group()
            for (name,j) in columns {group[name]=WorkReview.Entry(line:i+1,value:cells[j])}
            table.append(group)
        }
        let entries=Self.labels.flatMap{label in
            (data[label] ?? []).map{(label,$0)}
        }.sorted{$0.1.line<$1.1.line}
        if width>0 {
            for name in Self.labels {data[name]=table.compactMap{$0[name]}}
            groups=table;ambiguous=bad;return
        }
        guard let titles=data["待办事项"],!titles.isEmpty else{groups=[];ambiguous=false;return}
        var blocks=[Group](),block=Group()
        let first=entries.first?.0
        var previous=0
        for (label,entry) in entries {
            let separator=previous>0 && entry.line>previous+1 &&
                rows[previous..<(entry.line-1)].contains(where:{$0.trimmingCharacters(in:.whitespaces).isEmpty})
            if block["待办事项"] != nil && (label==first || (separator && label=="待办事项")) {
                blocks.append(block);block=[:]
            }
            if block[label] != nil {bad=true}
            block[label]=entry;previous=entry.line
        }
        if !block.isEmpty {blocks.append(block)}
        // Blank lines within one item are normal prose, not grouping signals.
        if titles.count==1 {
            blocks=[[:]]
            for (label,entry) in entries {
                if blocks[0][label] != nil {bad=true}
                blocks[0][label]=entry
            }
        }
        groups=blocks
        ambiguous=bad || blocks.count != titles.count
    }

    func apply(to report:inout WorkReport,checks:[WorkCheck],rows:[String]){
        guard !groups.isEmpty,!report.partial else{return}
        let relevant=checks.filter{Self.labels.contains(WorkReview.clean($0.label))}
        guard relevant.contains(where:{WorkReview.clean($0.label)=="待办事项"}) else{return}
        if ambiguous {
            report.issues.append(WorkIssue(field:"待办事项",kind:.ambiguous,line:nil,
                message:"无法确认每项任务的负责人和日期，暂不生成待办",evidence:"请按任务分组或使用表格",
                source:report.scene,advice:"每组从「待办事项」开始，依次列出负责人、截止日期。"))
            return
        }
        let titles=groups.compactMap{$0["待办事项"]?.value}.map(WorkReview.clean)
        let repeated=Set(Dictionary(grouping:titles,by:{$0}).filter{$0.value.count>1}.keys)
        var actions=[MeetingAction]()
        for group in groups {
            guard let first=group["待办事项"] else{continue}
            var accepted=[String:String]()
            var seen=Set<String>()
            for rule in relevant {
                let key=WorkReview.clean(rule.label)
                guard seen.insert(key).inserted else{continue}
                report.checked+=1
                let entry=group[key]
                let line=entry?.line ?? first.line
                let value=entry?.value ?? ""
                func flag(_ kind:WorkIssue.Kind,_ message:String) {
                    report.issues.append(WorkIssue(field:rule.label,kind:kind,line:line,message:message,
                        evidence:"第 \(line) 行 · "+String(rows[line-1].prefix(180)),
                        source:rule.source,advice:rule.advice))
                }
                if WorkReview.isMissing(value) {
                    flag(entry==nil ? .absent:.empty,"请补充「"+rule.label+"」");continue
                }
                if value.count>180 {flag(.ambiguous,"内容超过 180 字，请手动记录");continue}
                if !rule.expected.isEmpty && WorkReview.valueKey(value) != WorkReview.valueKey(rule.expected) {
                    flag(.mismatch,"与项目要求「"+rule.expected+"」不一致");continue
                }
                if key=="待办事项" && repeated.contains(WorkReview.clean(value)) {
                    flag(.ambiguous,"同一文件内有重名任务，请补充区别后再跟进");continue
                }
                if key=="截止日期" && WorkLedger.parseDate(value)==nil {
                    flag(.weak,"日期不明确，未安排提醒。请填写年、月、日。")
                }
                accepted[key]=value
                if groups.count==1 {report.fields[key]=value;report.lines[key]=line}
            }
            if let title=accepted["待办事项"] {
                actions.append(MeetingAction(title:title,owner:accepted["负责人"] ?? "",deadline:accepted["截止日期"] ?? "",line:first.line))
            }
        }
        report.actions=actions
    }
}

// Lightweight suggestions for ordinary notes, independent of document checks.
// No relative dates here: "明天" in an old note is not tomorrow on this Mac.
extension WorkMinutes {
    static func suggestions(_ rows:[String])->[MeetingAction] {
        var inList=false,meeting=false
        var items=[MeetingAction]()
        let check=#"^(?:[-*•]\s*)?(?:\[\s*\]|☐|□)\s*"#
        let bullet=#"^(?:[-*•·]|[0-9]{1,3}[.、)])\s*"#
        let owner=#"^(@?[\p{Han}A-Za-z]{2,12})\s*(?:负责(?!人)|[：:])\s*"#
        let date=#"(?:[，,；;（(\s]+)(?:截止(?:日期|时间)?[：:]?\s*|于)?([0-9]{4}[-年/][0-9]{1,2}[-月/][0-9]{1,2}日?(?:\s+[0-9]{1,2}[:：][0-9]{2})?)(?:之?前(?:完成|提交)?)?[）)]?$"#
        func parts(_ pattern:String,_ text:String)->(String,String)? {
            guard let m=try? NSRegularExpression(pattern:pattern).firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
                  let r=Range(m.range(at:1),in:text),let all=Range(m.range,in:text) else{return nil}
            return (String(text[r]),text.replacingCharacters(in:all,with:"").trimmingCharacters(in:.whitespaces))
        }
        for (i,row) in rows.enumerated() {
            var text=row.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。")))
            guard !text.isEmpty,text.count<=240 else{continue}
            let heading=WorkReview.clean(text).trimmingCharacters(in:CharacterSet(charactersIn:":"))
            if ["待办","待办清单","待办事项","行动项","后续安排","后续行动","下一步"].contains(heading) {
                inList=true;continue
            }
            if text.count<=50 && (heading.hasSuffix("会议纪要") || heading.hasPrefix("会议纪要")) {meeting=true;inList=false;continue}
            if text.hasPrefix("#") || text.hasSuffix("：") || text.hasSuffix(":"){inList=false;continue}
            let checkbox=text.range(of:check,options:.regularExpression) != nil
            let listed=text.range(of:bullet,options:.regularExpression) != nil
            guard checkbox || inList || (meeting && (listed || text.contains("负责"))) else{continue}
            text=text.replacingOccurrences(of:checkbox ? check:bullet,with:"",options:.regularExpression)
            guard !text.hasPrefix("["),!text.hasPrefix("|"),!text.contains("\t"),
                  !["☑","✅","不负责","未负责","别提醒","不要","不需要","已完成","已取消","无需","不再","不用","取消跟进","已处理","已提交","~~"].contains(where:text.contains) else{continue}
            var name="",deadline=""
            if let (who,task)=parts(owner,text) {
                guard !["项目名称","项目编号","项目号","负责人","截止日期","待办事项","会议时间","会议议题","参会人员","备注","时间","日期","地点","结论"].contains(who) else{continue}
                name=who; text=task
            }
            guard checkbox || (listed && inList) || !name.isEmpty else{continue}
            if let (value,task)=parts(date,text),WorkLedger.parseDate(value) != nil {
                deadline=value;text=task
            }
            guard (2...180).contains(text.count),!WorkReview.isMissing(text) else{continue}
            items.append(MeetingAction(title:text,owner:name,deadline:deadline,line:i+1))
            if items.count==20 {break}
        }
        return items
    }
}
