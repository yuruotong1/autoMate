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
