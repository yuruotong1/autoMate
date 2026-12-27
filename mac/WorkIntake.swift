import AppKit

// Only use explicit identifiers in user-supplied materials. A window title,
// OCR fragment, historical example or weak name cannot create a project.
struct WorkIntake {
    private static func single(_ values:[WorkReview.Entry])->String? {
        guard let first=values.first?.value,(2...80).contains(first.count),
              !WorkReview.isMissing(first),values.allSatisfy({WorkReview.codeKey($0.value)==WorkReview.codeKey(first)}) else{return nil}
        return first
    }

    static func project(for input:WorkInput,review:WorkReport,scenes:[WorkScene],ledger:WorkLedger)->WorkProject? {
        guard !review.partial,!review.reference,!review.sceneID.isEmpty,review.project==nil,
              ledger.bindings[input.key]==nil,ledger.pendingKeys?.contains(input.key) != true,
              !ledger.reports.contains(where:{$0.id==input.key}),
              let scene=scenes.first(where:{$0.id==review.sceneID}) else{return nil}
        var data=WorkReview.entries(input.lines,scenes:scenes,extra:ledger.projects.flatMap(\.rules))
        _=WorkMinutes(input.lines,data:&data)
        guard Set(scene.checks.map{WorkReview.clean($0.label)}).intersection(data.keys).count>=2 else{return nil}
        let ids=(data["项目编号"] ?? [])+(data["项目号"] ?? [])
        let names=data["项目名称"] ?? []
        let number=single(ids),label=single(names)
        guard (ids.isEmpty || number != nil),(names.isEmpty || label != nil),let name=label ?? number else{return nil}
        if let number {
            guard number.range(of:"^[A-Za-z0-9][A-Za-z0-9_./-]{1,79}$",options:.regularExpression) != nil,
                  number.contains(where:{$0.isNumber}) else{return nil}
            let candidates=(input.title+" "+(input.lines.first ?? "")).components(separatedBy:.whitespaces)
            for token in candidates where token.range(of:"^[a-zA-Z]{2,10}-[0-9]{2,}[a-zA-Z0-9-]*$",options:.regularExpression) != nil {
                if WorkReview.codeKey(number) != WorkReview.codeKey(token){return nil}
            }
        }
        if let label {
            guard !WorkReview.clean(label).isEmpty,!["项目名称","项目编号","测试项目","未命名项目","待补","待命名","示例","临时项目"].contains(WorkReview.clean(label)),
                  label.rangeOfCharacter(from:CharacterSet(charactersIn:"|,，;；、\\<>"))==nil else{return nil}
        }
        var inferred=WorkProject(name:name,code:number ?? "")
        let matched=ledger.projects.filter{p in
            (!p.code.isEmpty && WorkReview.codeKey(p.code)==WorkReview.codeKey(inferred.code)) ||
              WorkReview.clean(p.name)==WorkReview.clean(inferred.name)
        }
        guard matched.count<=1 else{return nil}
        if var old=matched.first {
            guard let label,let number else{return nil}
            if old.code.isEmpty && WorkReview.clean(old.name)==WorkReview.clean(label) {old.code=number}
            else if old.code==old.name && WorkReview.codeKey(old.code)==WorkReview.codeKey(number) {old.name=label}
            else{return nil}
            inferred=old
        }
        var next=ledger
        guard (try? next.setProject(inferred)) != nil else{return nil}
        let check=WorkReview.inspect(input,scenes:scenes,projects:next.projects)
        return check.project==inferred.id && check.canRecord ? inferred:nil
    }

    static func paste(_ text:String,scenes:[WorkScene],image:Bool=false)->WorkInput? {
        let body=text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard !body.isEmpty,body.count<=100000 else{return nil}
        let prefix=image ? "image:":"paste:"
        let first=String(body.prefix(100).prefix(while:{!$0.isNewline}))
            .trimmingCharacters(in:CharacterSet(charactersIn:" #*"))
        let heading=first.count<=60 && !first.contains(where:{"：:|\t".contains($0)}) ? first:""
        var input=WorkInput(key:prefix+WorkInput.fingerprint(body),title:heading,text:body)
        let probe=WorkReview.inspect(input,scenes:scenes,projects:[])
        let scene=probe.sceneID.isEmpty ? "正文":probe.scene
        let label=heading.isEmpty ? scene:heading
        input.title=(image ? "截图 · ":"")+label
        input.partial=image || probe.sceneID.isEmpty || probe.issues.contains{$0.kind == .absent}
        return input
    }
}

extension WorkCenter {
    func receiveText(_ body:String,image:Bool=false){
        guard let input=WorkIntake.paste(body,scenes:scenes,image:image) else{
            message=image ? "没读到清晰文字，请换一张截图。":"请粘贴 10 万字以内的正文。";return
        }
        message=""
        check(input,importing:!image)
    }
    func paste(_ board:NSPasteboard = .general){
        guard !loading else{return}
        if let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty {
            read(urls);return
        }
        if let body=board.string(forType:.string),!body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            receiveText(body);return
        }
        if let pic=NSImage(pasteboard:board),let image=pic.cgImage(forProposedRect:nil,context:nil,hints:nil) {
            readPicture(image);return
        }
        message="先复制一段正文、截图或本地文件，再按 ⌘V。"
    }
}
