import Foundation
import Combine

extension Skill {
    static let standardPlan:Skill = {
        let titles=["需求与范围","技术与判定","验证与交付"]
        let prompts=["说清本次要解决的问题，以及适用的对象和边界。","列明技术依据、检测参数及判定方式。","写明验证安排和计划交付的材料。"]
        let steps=titles.indices.map{i -> Step in
            let fields=WorkScene.plan.checks.dropFirst(i*3).prefix(3).map{
                WritingField(label:$0.label,prompt:$0.advice,example:nil)
            }
            return Step(id:UUID(uuidString:"059CBAD3-8C07-44A1-A661-A78FA7C7960"+String(i))!,
                        name:titles[i],desc:prompts[i],writing:fields)
        }
        return Skill(id:UUID(uuidString:"F1F9FBF4-A842-463C-9B80-0E1B89841792")!,
                     name:WorkScene.plan.name,keys:WorkScene.plan.keywords.joined(separator:"，"),steps:steps)
    }()
}

// Answers live separately from the reusable skill, keyed by chapter ID and
// field label so reordering chapters never moves their contents.
final class WritingDraft:ObservableObject {
    let skill:Skill
    private let defaults:UserDefaults
    private let key:String
    private weak var center:WorkCenter?
    let project:WorkProject?
    @Published private(set) var saveStatus="本机自动保存"
    private(set) var initialFocus:String?
    private(set) var copiedCount=0
    private var pending:DispatchWorkItem?
    private var updates:AnyCancellable?
    @Published private var answers:[String:String]
    private var filledFrom=[String:String]()
    @Published var index:Int {
        didSet {
            let valid=max(0,min(index,skill.steps.count-1))
            if valid != index {index=valid;return}
            if index != oldValue {flush()}
        }
    }

    init(skill:Skill,defaults:UserDefaults = .standard,context:(WorkCenter,WorkProject)?=nil){
        let storage="writing-v1-"+skill.id.uuidString
        self.skill=skill;self.defaults=defaults;self.key=storage
        center=context?.0;project=context?.1
        if let (workspace,owner)=context {
            let saved=workspace.ledger.draft(owner.id,skill.id)
            answers=saved?.answers ?? [:]
            index=skill.steps.firstIndex{$0.id==saved?.chapter} ?? 0
            filledFrom=saved?.filledFrom ?? [:]
            fillKnownFields(from:workspace.ledger,owner:owner)
            updates=workspace.$ledger.dropFirst().receive(on:DispatchQueue.main).sink{[weak self] _ in
                self?.objectWillChange.send()
            }
        }else{
            answers=defaults.dictionary(forKey:storage) as? [String:String] ?? [:]
            let last=defaults.string(forKey:storage+"-chapter")
            index=skill.steps.firstIndex{$0.id.uuidString==last} ?? 0
        }
    }
    // A user edit, including a deliberate blank, always wins. Narrative
    // examples and attachments from the template are never candidate values.
    private func fillKnownFields(from ledger:WorkLedger,owner:WorkProject){
        for step in skill.steps {
            for field in step.writing ?? [] {
                let key=step.id.uuidString+"."+field.label
                guard answers[key]==nil else{continue}
                let label=WorkReview.clean(field.label)
                // Requirements must never be copied into result or approval fields.
                guard ["方法名称","产品名称","软件版本","检测标准","技术依据"].contains(label) else{continue}
                if let rule=owner.rules.first(where:{WorkReview.clean($0.label)==label && !WorkReview.isMissing($0.expected)}) {
                    answers[key]=rule.expected
                    filledFrom[key]="项目要求"
                    continue
                }
                let originals=ledger.reports.filter{ledger.current($0.id) && $0.project==owner.id && !$0.reference && !$0.partial && $0.fields[label] != nil}
                let values=Set(originals.compactMap{$0.fields[label]}.map(WorkReview.valueKey))
                guard values.count==1,let source=originals.first,let line=source.lines[label],
                      let value=source.fields[label],!WorkReview.isMissing(value),
                      !originals.contains(where:{$0.issues.contains{WorkReview.clean($0.field)==label}}) else{continue}
                answers[key]=value
                filledFrom[key]=source.title+" · 第 "+String(line)+" 行"
            }
        }
    }
    // Only an explicit “接着原文写” starts a copy from this particular
    // document. Do not merge narrative answers from several documents.
    func usePlan(_ data:[String:[WorkReview.Entry]],report:WorkReport)->Bool {
        guard let project,report.project==project.id,report.canRecord,!report.partial,
              let center,center.ledger.draft(project.id,skill.id)==nil else{return false}
        let disputed=Set(report.issues.map{WorkReview.clean($0.field)})
        var values=[String:String](),origins=[String:String]()
        for step in skill.steps {
            for field in step.writing ?? [] {
                let name=WorkReview.clean(field.label)
                guard WorkReview.planLabels.contains(name),!disputed.contains(name),
                      let entries=data[name],entries.count==1,let item=entries.first,
                      !WorkReview.isMissing(item.value),item.value.count<=8000 else{continue}
                let key=step.id.uuidString+"."+field.label
                values[key]=item.value
                origins[key]=report.title+" · 第 "+String(item.line)+" 行"
            }
        }
        guard !values.isEmpty else{return false}
        answers=values;filledFrom=origins;copiedCount=values.count
        // Missing material comes before suggestions on existing prose.
        var suggestion:(Int,String)?
        for (i,step) in skill.steps.enumerated(){
            if let field=step.writing?.first(where:{text(step,$0).isEmpty}) {
                suggestion=(i,field.label)
                break
            }
            if suggestion==nil,let field=step.writing?.first(where:{advice(step,$0) != nil}) {
                suggestion=(i,field.label)
            }
        }
        if let (chapter,field)=suggestion {initialFocus=field;index=chapter}
        flush()
        return true
    }
    func origin(_ step:Step,_ field:WritingField)->String? {filledFrom[step.id.uuidString+"."+field.label]}
    func text(_ step:Step,_ field:WritingField)->String {
        answers[step.id.uuidString+"."+field.label] ?? ""
    }
    func edit(_ text:String,step:Step,field:WritingField){
        guard text != self.text(step,field) else{return}
        let key=step.id.uuidString+"."+field.label
        filledFrom[key]=nil
        answers[key]=text.isEmpty && project==nil ? nil:text
        if project==nil {flush();return}
        saveStatus="正在保存…"
        pending?.cancel()
        let job=DispatchWorkItem{[weak self] in self?.flush()}
        pending=job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:job)
    }
    func flush(){
        pending?.cancel();pending=nil
        if let project {
            guard let center,center.ledger.projects.contains(where:{$0.id==project.id}),
                  skill.steps.indices.contains(index) else{saveStatus="项目已移除，请导出草稿";return}
            let old=center.ledger.draft(project.id,skill.id)
            let current=ProjectDraft(project:project.id,template:skill.id,chapter:skill.steps[index].id,
                answers:answers,completed:completed,total:total,filledFrom:filledFrom.isEmpty ? nil:filledFrom)
            if (answers.isEmpty && old==nil) || current==old {saveStatus="本机自动保存";return}
            saveStatus=center.change{try $0.saveDraft(current,name:skill.name)} ? "已保存到项目":"保存失败，请导出草稿"
            return
        }
        defaults.set(answers,forKey:key)
        if skill.steps.indices.contains(index){defaults.set(skill.steps[index].id.uuidString,forKey:key+"-chapter")}
    }
    func requirement(_ field:WritingField)->WorkCheck?{
        guard let project else{return nil}
        let active=center?.ledger.projects.first{$0.id==project.id} ?? project
        return active.rules.first{WorkReview.clean($0.label)==WorkReview.clean(field.label) && !$0.expected.isEmpty}
    }
    func discrepancy(_ step:Step,_ field:WritingField)->String? {
        guard let project,let center else{return nil}
        let label=WorkReview.clean(field.label)
        guard ["方法名称","产品名称","软件版本","检测标准","技术依据"].contains(label) else{return nil}
        let actual=WorkReview.valueKey(text(step,field))
        guard !actual.isEmpty,let other=center.ledger.reports.first(where:{report in
            guard center.ledger.current(report.id),report.project==project.id,!report.partial,!report.reference,let value=report.fields[label] else{return false}
            return WorkReview.valueKey(value) != actual
        }),let value=other.fields[label],let line=other.lines[label] else{return nil}
        return "请核对同项目的「"+other.title+"」第 "+String(line)+" 行，原文为「"+value+"」。"
    }
    func advice(_ step:Step,_ field:WritingField)->String? {
        let value=text(step,field).trimmingCharacters(in:.whitespacesAndNewlines)
        let prompt=field.prompt.isEmpty ? "请填写"+field.label+"。":field.prompt
        if let rule=requirement(field),WorkReview.valueKey(value) != WorkReview.valueKey(rule.expected) {
            return "项目要求填写「"+rule.expected+"」。请核对本次材料。"
        }
        if value.isEmpty {return prompt}
        if let warning=discrepancy(step,field){return warning}
        let words=value.lowercased().filter{$0.isLetter || $0.isNumber}
        if words.isEmpty || ["待定","待填写","待补充","稍后补充","暂无","同上","无","todo","tbd","na"].contains(words)
            || words.allSatisfy({$0=="x"}) {return "请替换占位内容。"+prompt}
        if words.range(of:"已(经)?(通过|验证|达标|完成|符合|满足)|验证通过|验证成功|结果合格|全部合格|符合要求$|满足要求$|^合格$|^通过$",options:.regularExpression) != nil,
           !["记录编号","报告编号","见附件","见记录","见报告"].contains(where:value.contains){
            return "请写明拟如何验证和判定，已有结果请注明记录编号。"
        }
        if requirement(field) != nil {return nil}
        // Versioned references can be concise.
        if field.label=="技术依据",words.count>=3,
           value.range(of:#"(?:[A-Za-z0-9一二三四五六七八九十]+\s*版$|[A-Za-z]+[ /-]*[0-9]+)"#,options:.regularExpression) != nil {return nil}
        if words.count < (field.label=="方法名称" ? 3:5) {return "请再写具体些。"+prompt}
        return nil
    }
    var total:Int {skill.steps.reduce(0){$0+($1.writing?.count ?? 0)}}
    var completed:Int {
        skill.steps.reduce(0){n,step in n+(step.writing ?? []).filter{advice(step,$0)==nil}.count}
    }
    // A new step is intentional. Reusing the imported step would give the
    // model historical reports, which it may confuse with this draft.
    func reviewSkill()->Skill {
        let chapter=skill.steps[index]
        let contents=(chapter.writing ?? []).map{field in
            let value=text(chapter,field).trimmingCharacters(in:.whitespacesAndNewlines)
            return field.label+"（"+field.prompt+"）\n"+(value.isEmpty ? "尚未撰写":value)
        }.joined(separator:"\n")
        return Skill(name:skill.name,steps:[Step(name:chapter.name,desc:contents)])
    }
    var documentTitle:String {
        var title=skill.name
        if let first=skill.steps.first,let field=first.writing?.first,field.label=="方法名称",
           advice(first,field)==nil {
            let method=text(first,field).trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"《》")))
            if method.count<=100,!method.contains(where:{$0.isNewline}) {title="《"+method+"》方法开发计划书"}
        }
        return title
    }
    func isOriginal(_ url:URL)->Bool {
        guard let center else{return false}
        let path=url.standardizedFileURL.resolvingSymlinksInPath().path
        return (center.ledger.files ?? [:]).values.contains{link in
            URL(fileURLWithPath:link.path).standardizedFileURL.resolvingSymlinksInPath().path.caseInsensitiveCompare(path) == .orderedSame
        }
    }
    var markdown:String {
        var blocks=["# "+documentTitle]
        if let project {
            blocks.append("项目名称："+project.name)
            if !project.code.isEmpty {blocks.append("项目编号："+project.code)}
        }
        for (i,step) in skill.steps.enumerated(){
            let name=step.name.trimmingCharacters(in:.whitespacesAndNewlines)
            blocks.append("## "+(name.isEmpty ? "第\(i+1)章":name))
            for field in step.writing ?? [] {
                let value=text(step,field).trimmingCharacters(in:.whitespacesAndNewlines)
                blocks.append(field.label+"："+(value.isEmpty ? "待补充":value))
            }
        }
        return blocks.joined(separator:"\n\n")+"\n"
    }
}

// Only expose explicit Notion page links in the local Markdown references.
// Reading a draft never initiates a network request.
struct NotionReference:Identifiable {
    let title:String
    let url:URL
    var id:URL {url}
    static func links(in step:Step)->[NotionReference] {
        let pattern=#"\[([^\]\n]{1,120})\]\((https://(?:(?:app\.)?notion\.com/p/|(?:www\.)?notion\.so/)[a-zA-Z0-9_-]+(?:\?pvs=\d+)?)\)"#
        guard let regex=try? NSRegularExpression(pattern:pattern) else{return []}
        var output=[NotionReference](),seen=Set<URL>()
        for path in step.files {
            let url=URL(fileURLWithPath:path)
            guard ["md","markdown"].contains(url.pathExtension.lowercased()),
                  let file=try? FileHandle(forReadingFrom:url) else{continue}
            defer{try? file.close()}
            guard let data=try? file.read(upToCount:65536) else{continue}
            let body=String(decoding:data,as:UTF8.self) as NSString
            for result in regex.matches(in:body as String,range:NSRange(location:0,length:body.length)){
                let title=body.substring(with:result.range(at:1)).replacingOccurrences(of:"Notion · ",with:"")
                guard let link=URL(string:body.substring(with:result.range(at:2))),seen.insert(link).inserted else{continue}
                output.append(NotionReference(title:title,url:link))
            }
        }
        return output
    }
}
