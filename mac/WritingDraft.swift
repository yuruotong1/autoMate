import Foundation
import Combine

// Answers live separately from the reusable skill, keyed by chapter ID and
// field label so reordering chapters never moves their contents.
final class WritingDraft:ObservableObject {
    let skill:Skill
    private let defaults:UserDefaults
    private let key:String
    @Published private var answers:[String:String]
    @Published var index:Int {
        didSet {
            let valid=max(0,min(index,skill.steps.count-1))
            if valid != index {index=valid;return}
            if index != oldValue {flush()}
        }
    }

    init(skill:Skill,defaults:UserDefaults = .standard){
        let storage="writing-v1-"+skill.id.uuidString
        self.skill=skill;self.defaults=defaults;self.key=storage
        answers=defaults.dictionary(forKey:storage) as? [String:String] ?? [:]
        let last=defaults.string(forKey:storage+"-chapter")
        index=skill.steps.firstIndex{$0.id.uuidString==last} ?? 0
    }
    func text(_ step:Step,_ field:WritingField)->String {
        answers[step.id.uuidString+"."+field.label] ?? ""
    }
    func edit(_ text:String,step:Step,field:WritingField){
        guard text != self.text(step,field) else{return}
        answers[step.id.uuidString+"."+field.label]=text.isEmpty ? nil:text
        flush()
    }
    func flush(){
        defaults.set(answers,forKey:key)
        if skill.steps.indices.contains(index){defaults.set(skill.steps[index].id.uuidString,forKey:key+"-chapter")}
    }
    func advice(_ step:Step,_ field:WritingField)->String? {
        let value=text(step,field).trimmingCharacters(in:.whitespacesAndNewlines)
        let prompt=field.prompt.isEmpty ? "请填写"+field.label+"。":field.prompt
        if value.isEmpty {return prompt}
        let words=value.lowercased().filter{$0.isLetter || $0.isNumber}
        if words.isEmpty || ["待定","待填写","待补充","稍后补充","暂无","同上","无","todo","tbd","na"].contains(words)
            || words.allSatisfy({$0=="x"}) {return "请替换占位内容。"+prompt}
        if words.range(of:"已(经)?(通过|验证|达标|完成|符合|满足)|验证通过|验证成功|结果合格|全部合格|符合要求$|满足要求$|^合格$|^通过$",options:.regularExpression) != nil,
           !["记录编号","报告编号","见附件","见记录","见报告"].contains(where:value.contains){
            return "请写明拟如何验证和判定，已有结果请注明记录编号。"
        }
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
    var markdown:String {
        var title=skill.name
        if let first=skill.steps.first,let field=first.writing?.first,field.label=="方法名称",
           advice(first,field)==nil {
            let method=text(first,field).trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"《》")))
            if method.count<=100,!method.contains(where:{$0.isNewline}) {title="《"+method+"》方法开发计划书"}
        }
        var blocks=["# "+title]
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
