import Foundation

// A scene describes repeatable checks. Projects own the evidence, never the scene.
struct WorkCheck: Codable, Equatable {
    var label: String
    var source: String
    var advice: String
    var expected: String = ""
}

struct WorkScene: Equatable, Identifiable {
    var id: String
    var name: String
    var keywords: [String]
    var checks: [WorkCheck]

    static let plan = WorkScene(id: "plan", name: "扩项 · 方法开发计划书",
        keywords: ["方法开发计划书","扩项材料","非标扩项"], checks: [
            ("方法名称","写明测试对象和检测特性。"),("需求与缺口","说明现有方法缺少哪项能力，注明需求来源。"),
            ("适用范围","界定适用对象、条件和边界。"),("技术依据","标明依据的名称和版本。"),
            ("检测参数","列出参数及单位。"),("判定与记录","列出判定方式和留存的记录。"),
            ("样品与环境","说明样品及环境条件。"),("验证设计","说明如何验证、如何重复。"),
            ("证据与交付","列明拟留存的证据和交付件。")
        ].map { WorkCheck(label:$0.0,source:"写作示例 · "+$0.0,advice:$0.1) })
}

struct WorkProject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var code: String
    var rules: [WorkCheck] = []
    var aliases: [String] = []
    // A method is not a project identifier. The initial title alone must
    // not silently attach another customer's document to this project.
    var suggestedMethod:String?
}

struct WorkInput {
    // A stable key identifies a particular document, not an app or a scene.
    var key: String
    var title: String
    var text: String
    var partial = false
    var historical = false
    var lines: [String] { text.components(separatedBy:"\n") }
}

struct WorkIssue: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case absent, empty, weak, mismatch, conflict, ambiguous }
    var field: String
    var kind: Kind
    var line: Int?
    var message: String
    var evidence: String
    var source: String
    var advice: String
    var id: String { WorkReview.clean(field)+"."+kind.rawValue+"."+String(line ?? 0) }
}

struct WorkReport: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var scene: String
    var sceneID: String
    var project: UUID?
    var reason: String
    var partial: Bool
    var reference: Bool
    var issues: [WorkIssue]
    var checked: Int
    var fields: [String:String]
    var lines: [String:Int]
    var date = Date()
    var actions:[MeetingAction]?
    var canRecord: Bool { !reference && project != nil && !sceneID.isEmpty && checked > 0 }
    var shareSummary:String {
        let items=issues.map{issue in
            let location=issue.line.map{"（第 \($0) 行）"} ?? ""
            return "• "+issue.field+location+"："+issue.message
        }
        return ([scene+" · "+summary]+items).joined(separator:"\n")
    }
    var summary: String {
        if checked == 0 { return "没有可核对的字段" }
        return (partial ? "可见范围" : "已核对") + " \(checked) 项 · " +
            (issues.isEmpty ? "未发现规则内问题" : "\(issues.count) 项待核对")
    }
}

struct WorkBinding: Codable, Equatable {
    var project: UUID?
    var scene: String?
}

enum WorkReview {
    static func clean(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { !$0.isWhitespace && !"#*_‘’`".contains($0) }
    }
    static func valueKey(_ value:String) -> String {
        value.precomposedStringWithCompatibilityMapping.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    // Project identifiers retain separators, including underscores.
    static func codeKey(_ value:String)->String {valueKey(value).lowercased()}
    static func isMissing(_ value:String)->Bool {
        let v=clean(value).trimmingCharacters(in:CharacterSet(charactersIn:"【】[]（）()。！!….,，：:"))
        return !v.contains(where:{$0.isLetter || $0.isNumber}) ||
            ["无","空","待填","待填写","待补充","待确认","未填写","未填","暂无","未提供","待定","todo","tbd","n/a"].contains(v)
    }
    struct Entry {
        let line: Int
        let value: String
    }
    // Do not turn A-12 into A-123, including when only the filename is visible.
    static func containsID(_ text:String, _ id:String) -> Bool {
        let target = id.precomposedStringWithCompatibilityMapping.lowercased()
        guard target.count >= 2 else { return false }
        let pattern = "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for:target) + "(?![a-z0-9])"
        return text.precomposedStringWithCompatibilityMapping.lowercased().range(of:pattern,options:.regularExpression) != nil
    }

    static func inspect(_ input:WorkInput, scenes:[WorkScene], projects:[WorkProject],
                        binding:WorkBinding? = nil, now:Date = Date()) -> WorkReport {
        let rows = input.lines
        var data = entries(rows,scenes:scenes,extra:projects.flatMap(\.rules),
                           sections:!input.partial || input.key.hasPrefix("paste:"))
        let minutes=WorkMinutes(rows,data:&data)
        let heading = ([input.title] + rows.prefix(4).filter{ !$0.contains("：") && !$0.contains(":") }).joined(separator:" ")
        let head = clean(heading)
        let history = input.historical || ["历史样例","历史资料","历史参考","往期","参考模板","旧版","示例","范本","样例","模板","仅供参考","旧项目"].contains(where:head.contains)
        let ids = (data["项目编号"] ?? []) + (data["项目号"] ?? [])
        let names = data["项目名称"] ?? []
        let codes = Set(ids.map { codeKey($0.value) }.filter{!$0.isEmpty})
        let labels = Set(names.map{clean($0.value)}.filter{!$0.isEmpty})
        let present = projects.filter { p in
            let code = codeKey(p.code)
            return (!code.isEmpty && (codes.contains(code) || containsID(heading,p.code))) ||
                ([p.name]+p.aliases).contains { name in
                    let key=clean(name)
                    let explicitOnly=p.suggestedMethod==name && p.name==name
                    return key.count>=2 && (labels.contains(key) || (!explicitOnly && containsID(heading,name)))
                }
        }
        var project: WorkProject?
        var reason = "暂未识别项目"
        let learned = projects.first{ $0.id == binding?.project }
        if present.count>1 || codes.count>1 || labels.count>1 {
            reason="出现多个项目，请核对归属"
        } else if let candidate=present.first ?? learned {
            let sameCode = codes.isEmpty || codes.contains(codeKey(candidate.code))
            let sameName = labels.isEmpty || ([candidate.name]+candidate.aliases).contains{labels.contains(clean($0))}
            let pinned=learned?.suggestedMethod
            let changedMethod=pinned != nil && pinned==candidate.name && candidate.code.isEmpty &&
                (data["方法名称"]?.count != 1 || data["方法名称"]?.first?.value != pinned)
            if changedMethod || !sameCode || !sameName || (learned != nil && learned?.id != candidate.id) {
                reason="文档信息与项目不符，请重新归类"
            } else {
                project=candidate
                reason = present.isEmpty ? "沿用本文件的归类" : "匹配项目名称或编号"
            }
        }

        // A lone generic field such as 负责人 is insufficient to infer a scene.
        let scores = scenes.compactMap { scene -> (WorkScene,Int)? in
            let matches=Set(scene.checks.map{clean($0.label)}).intersection(data.keys).count
            let named=([scene.name]+scene.keywords).contains { word in
                let key = clean(word)
                return key.count>=2 && head.contains(key)
            }
            guard named || matches >= 2 else{return nil}
            return (scene,(named ? 6:0)+matches*2)
        }.sorted{$0.1 > $1.1}
        let scene = scenes.first{$0.id==binding?.scene} ??
            ((scores.count>1 && scores[0].1==scores[1].1) ? nil:scores.first?.0)
        var report = WorkReport(id:input.key,title:input.title,scene:scene?.name ?? "场景待确认",
            sceneID:scene?.id ?? "",project:project?.id,reason:reason,partial:input.partial,
            reference:history,issues:[],checked:0,fields:[:],lines:[:],date:now)
        guard let scene else {return report}
        var checks = scene.checks
        for rule in project?.rules ?? [] {
            if let i=checks.firstIndex(where:{ clean($0.label)==clean(rule.label) }) { checks[i]=rule }
            else if data[clean(rule.label)] != nil { checks.append(rule) }
        }
        minutes.apply(to:&report,checks:checks,rows:rows)
        var used=Set<String>()
        for rule in checks {
            let k=clean(rule.label)
            guard !k.isEmpty, used.insert(k).inserted else {continue}
            if report.actions != nil && WorkMinutes.labels.contains(k){continue}
            var values = data[k] ?? []
            // In a window separate tasks may repeat a label. Only call out
            // an explicit blank, at its own line, without inferring a group.
            if input.partial && input.key.hasPrefix("window:") && values.count>1 &&
                WorkMinutes.labels.contains(k) && rule.expected.isEmpty {
                guard let blank=values.first(where:{isMissing($0.value)}) else{report.checked+=1;continue}
                values=[blank]
            }
            if input.partial && values.isEmpty {continue}
            report.checked+=1
            let at=values.first?.line
            let value=values.first?.value ?? ""
            func flag(_ kind:WorkIssue.Kind,_ message:String) {
                report.issues.append(WorkIssue(field:rule.label,kind:kind,line:at,message:message,
                    evidence:at.map{"第 \($0) 行 · "+String(rows[$0-1].prefix(180))} ?? "全文未定位到「\(rule.label)」",
                    source:rule.source,advice:rule.advice))
            }
            if values.isEmpty {flag(.absent,"未找到字段，请核对格式或补充");continue}
            if values.count>1 {
                flag(.ambiguous,"出现 \(values.count) 处同名字段，请逐项核对")
                continue
            }
            let v=clean(value)
            if isMissing(value) {
                flag(.empty,"请补充「\(rule.label)」");continue
            }
            if k=="实际结果" && ["正常","通过","符合","合格","pass","成功","符合预期"].contains(v) {
                flag(.weak,"请写出实际观测值，单写结论无法核对");continue
            }
            if !rule.expected.isEmpty && valueKey(value) != valueKey(rule.expected) {
                flag(.mismatch,"与项目要求「\(rule.expected)」不一致")
                // A conflicting original is still evidence of a discrepancy.
                // Never extract an invalid assignee, deadline or task from it.
                if ["方法名称","产品名称","软件版本","检测标准","技术依据"].contains(k),value.count<=180 {
                    report.fields[k]=value;report.lines[k]=at
                }
                continue
            }
            // Only retain fields needed for cross-document comparisons or explicit follow-up.
            if ["方法名称","产品名称","软件版本","检测标准","技术依据","项目编号","待办事项","负责人","截止日期","审批状态","申请编号"].contains(k) && value.count<=180 {
                report.fields[k]=value;report.lines[k]=at
            }
        }
        return report
    }
}
