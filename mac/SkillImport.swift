import Foundation

// Include each reference as plain Markdown in a single portable JSON.
// A selected file never grants access to other paths on the user's computer.
// Do not decode a package as Skill: IDs, native actions and stored paths are private.
enum SkillImport {
    private struct Package:Decodable {
        let name:String
        let keys:String?
        let steps:[Entry]
        struct Entry:Decodable {
            let name:String
            let desc:String?
            let fields:String?
            let files:[String]?
            let reference:String?
            let writing:[WritingField]?
        }
    }

    enum Failure:String,LocalizedError {
        case invalid="请提供有效的本地技能 JSON，文件大小不能超过 1 MB。"
        case content="请填写技能名和步骤名，技能需包含 1 至 80 个步骤。"
        case writing="撰写技能每步需有 1 至 60 个字段。请填写字段名和提示，字段名最多 80 个字符，不能重复或含分隔符。"
        case files="请将参考原文写入技能包的 reference 字段。最多 32 份资料，不支持外部文件路径。"
        case duplicate="技能库已有同名技能，请修改名称后重试。"
        case damaged="现有技能库无法解码，已停止导入并保留原始数据。"
        var errorDescription:String? {rawValue}
    }

    private static func writingFields(_ fields:[WritingField]?)throws->[WritingField] {
        guard let fields,(1...60).contains(fields.count) else{throw Failure.writing}
        var seen=Set<String>()
        let separators=CharacterSet(charactersIn:",，、;；:：").union(.newlines).union(.controlCharacters)
        return try fields.map{field in
            let label=field.label.trimmingCharacters(in:.whitespacesAndNewlines)
            let prompt=field.prompt.trimmingCharacters(in:.whitespacesAndNewlines)
            let normalized=label.precomposedStringWithCompatibilityMapping
            let key=normalized.lowercased().filter{!$0.isWhitespace}
            guard !key.isEmpty,label.utf16.count<=80,!prompt.isEmpty,
                  normalized.rangeOfCharacter(from:separators)==nil,seen.insert(key).inserted
                else{throw Failure.writing}
            return WritingField(label:label,prompt:prompt,example:field.example)
        }
    }

    struct Contents {
        let skill:Skill
        let references:[String?]
    }
    static func load(_ file:URL)throws->Contents {
        guard file.isFileURL,file.pathExtension.lowercased()=="json",
              let meta=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
              meta.isRegularFile==true,meta.isSymbolicLink==false,
              let handle=try? FileHandle(forReadingFrom:file) else{throw Failure.invalid}
        defer{try? handle.close()}
        guard let data=try handle.read(upToCount:1024*1024+1),data.count<=1024*1024,
              let package=try? JSONDecoder().decode(Package.self,from:data) else{throw Failure.invalid}
        let name=package.name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,(1...80).contains(package.steps.count) else{throw Failure.content}
        let references=package.steps.map{$0.reference?.trimmingCharacters(in:.whitespacesAndNewlines)}
        guard package.steps.allSatisfy({$0.files?.isEmpty != false}),
              references.compactMap({$0}).count<=32 else{throw Failure.files}
        let writingMode=package.steps.contains{$0.writing != nil}
        let steps=try package.steps.map{entry in
            let title=entry.name.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !title.isEmpty else{throw Failure.content}
            var step=Step(name:title,desc:entry.desc ?? "",fields:entry.fields ?? "")
            if writingMode {
                let fields=try writingFields(entry.writing)
                step.writing=fields
                step.fields=fields.map(\.label).joined(separator:"，")
            }
            return step
        }
        return Contents(skill:Skill(name:name,keys:package.keys ?? "",steps:steps),references:references)
    }

    static func install(_ content:Contents,defaults:UserDefaults,root:URL)throws->Skill {
        let key="local-skills-v1",skill=content.skill
        var pages:[Skill]
        if let existing=defaults.object(forKey:key){
            guard let data=existing as? Data,let list=try? JSONDecoder().decode([Skill].self,from:data)
                else{throw Failure.damaged}
            pages=list
        }else{pages=Skill.samples()}
        guard !pages.contains(where:{$0.name.trimmingCharacters(in:.whitespacesAndNewlines)==skill.name})
            else{throw Failure.duplicate}
        var saved=skill
        let fm=FileManager.default
        let folder=root.appendingPathComponent(skill.id.uuidString,isDirectory:true)
        guard !fm.fileExists(atPath:folder.path) else{throw Failure.files}
        do{
            for (index,body) in content.references.enumerated(){
                guard let body,!body.isEmpty else{continue}
                try fm.createDirectory(at:folder,withIntermediateDirectories:true)
                let title=String(skill.steps[index].name.filter{$0.isLetter || $0.isNumber || $0=="、"}.prefix(60))
                let url=folder.appendingPathComponent(String(index+1)+"-"+title+".md")
                try Data(body.utf8).write(to:url,options:.atomic)
                saved.steps[index].attach([url])
            }
            let data=try JSONEncoder().encode(pages+[saved])
            defaults.set(data,forKey:key)
            return saved
        }catch{
            try? fm.removeItem(at:folder)
            throw error
        }
    }
}
