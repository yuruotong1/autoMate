import Foundation

extension Skill {
    static func fresh(_ existing:[Skill])->Skill{
        let names=Set(existing.map(\.name))
        var n=0
        while true {
            let label="技能 "+(n<26 ? String(UnicodeScalar(65+n)!):String(n+1))
            if !names.contains(label){return Skill(name:label,steps:[Step(),Step(),Step()])}
            n+=1
        }
    }
    func prepared()->Skill {
        var s=self
        s.name=s.name.trimmingCharacters(in:.whitespacesAndNewlines)
        s.steps=s.steps.filter{!$0.isBlank}
        for i in s.steps.indices {
            let text=s.steps[i].instruction.trimmingCharacters(in:.whitespacesAndNewlines)
            s.steps[i].instruction=text.isEmpty ? "查看附件":text
        }
        return s
    }
    // New files are imported only on save. Existing references stay readable
    // even if an original file has since been moved outside the application.
    func importingFiles(previous:Skill?,root:URL)throws->Skill {
        let known=Set(previous?.steps.flatMap(\.files) ?? [])
        let folder=root.appendingPathComponent(id.uuidString,isDirectory:true)
        let fm=FileManager.default
        var imported=[String:String](),made=[URL]()
        var saved=self
        do {
            for i in steps.indices {
                saved.steps[i].files=try steps[i].files.map{path in
                    if known.contains(path){return path}
                    if let dest=imported[path]{return dest}
                    let src=URL(fileURLWithPath:path).resolvingSymlinksInPath()
                    guard try src.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else{
                        throw CocoaError(.fileReadUnsupportedScheme)
                    }
                    let dir=folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
                    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
                    made.append(dir)
                    let dest=dir.appendingPathComponent(src.lastPathComponent)
                    try fm.copyItem(at:src,to:dest)
                    imported[path]=dest.path
                    return dest.path
                }
            }
            return saved
        }catch{
            for dir in made {try? fm.removeItem(at:dir)}
            throw error
        }
    }
}

extension Skill {
    mutating func reposition(_ id:UUID,atGap gap:Int){
        guard let old=steps.firstIndex(where:{$0.id==id}),gap>=0,gap<=steps.count else{return}
        let target=gap > old ? gap-1:gap
        guard old != target else{return}
        let moved=steps.remove(at:old)
        steps.insert(moved,at:target)
    }
    mutating func insertStep(after id:UUID)->UUID?{
        guard let index=steps.firstIndex(where:{$0.id==id}) else{return nil}
        let new=Step()
        steps.insert(new,at:index+1)
        return new.id
    }
}
