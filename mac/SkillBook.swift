import AppKit
import Combine
import UniformTypeIdentifiers

// A draft keeps blank steps and whitespace. Only prepared copies are runnable.
// Snapshots point to managed files, so undo never depends on the pasteboard.
final class SkillBook:ObservableObject {
    struct Revision:Codable {
        var past=[Skill]()
        var present:Skill
        var future=[Skill]()
    }
    @Published private(set) var draft:Skill
    @Published var message=""
    @Published private(set) var dirty=false
    @Published private(set) var history:Revision
    private let model:Assistant
    private let defaults:UserDefaults
    private let root:URL
    private var pending:DispatchWorkItem?
    private var ticket=UUID()
    private let imports=DispatchQueue(label:"tongmu.import",qos:.userInitiated)
    private var inFlight:DispatchWorkItem?
    private var imported:Result<Skill,Error>?
    private var original:Skill?
    private var historyKey:String {"skill-history-"+draft.id.uuidString}
    var canUndo:Bool {dirty || !history.past.isEmpty}
    var canRedo:Bool {!dirty && !history.future.isEmpty}
    var ready:Bool {
        let s=draft.prepared()
        return !s.name.isEmpty && !s.steps.isEmpty && !model.pages.contains{$0.id != s.id && $0.prepared().name==s.name}
    }

    init(model:Assistant,defaults:UserDefaults = .standard,root:URL?=nil){
        self.model=model;self.defaults=defaults
        self.root=root ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("桐木/Attachments")
        let first=model.pages.first ?? .fresh([])
        draft=first;history=Revision(present:first)
        loadHistory()
    }
    private func loadHistory(){
        if let bytes=defaults.data(forKey:historyKey),let stored=try? JSONDecoder().decode(Revision.self,from:bytes),
           stored.present==draft {history=stored}
        else{history=Revision(present:draft)}
    }
    func choose(_ page:Skill){
        guard page.id != draft.id,flush() else{return}
        model.openStep=nil;model.hoverGap=nil;message=""
        draft=model.pages.first{$0.id==page.id} ?? page
        loadHistory()
    }
    func pickPackage(){
        guard flush() else{return}
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.json];picker.allowsMultipleSelection=false
        picker.prompt="导入技能";picker.message="选择包含章节和参考原文的桐木技能 JSON 文件。"
        picker.begin{[weak self] choice in
            guard let self,choice == .OK,let url=picker.url else{return}
            self.message="正在读取技能…"
            self.imports.async{
                let result=Result{try SkillImport.load(url)}
                DispatchQueue.main.async{
                    do{try self.importPackage(result.get())}
                    catch{self.message=error.localizedDescription}
                }
            }
        }
    }
    func importPackage(_ content:SkillImport.Contents)throws{
        guard flush() else{throw SkillImport.Failure.damaged}
        let page=try SkillImport.install(content,defaults:defaults,root:root)
        if let data=defaults.data(forKey:"local-skills-v1"){
            model.pages=try JSONDecoder().decode([Skill].self,from:data)
        }
        choose(page);message="已导入本机"
    }
    func edit(_ value:Skill){
        guard value.id==draft.id,value != draft else{return}
        draft=value;dirty=true;message="保存中…"
        schedule()
    }
    private func schedule(){
        pending?.cancel()
        let work=DispatchWorkItem{[weak self] in self?.beginSave()}
        pending=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:work)
    }
    private func beginSave(){
        guard dirty,inFlight==nil else{return}
        let candidate=draft,previous=history.present,root=self.root
        let known=Set(previous.steps.flatMap(\.files))
        if candidate.steps.allSatisfy({$0.files.allSatisfy(known.contains)}) {
            commit(candidate);return
        }
        // Copy new attachments off the main thread. Typing can continue.
        original=candidate
        let id=UUID();ticket=id
        let work=DispatchWorkItem{[weak self] in
            let result=Result{try candidate.importingFiles(previous:previous,root:root)}
            self?.imported=result
            DispatchQueue.main.async{[weak self] in
                if self?.ticket==id {self?.finishImport()}
            }
        }
        inFlight=work;imports.async(execute:work)
    }
    private func finishImport(){
        guard let task=inFlight,let before=original else{return}
        task.wait()
        ticket=UUID();inFlight=nil;original=nil
        defer{imported=nil}
        guard case .success(let saved)=imported else{
            message="附件未保存，请移除或重选"
            if before != draft {schedule()}
            return
        }
        let old=before.steps.flatMap(\.files),new=saved.steps.flatMap(\.files)
        let moved=Dictionary(zip(old,new),uniquingKeysWith:{a,_ in a})
        var latest=draft
        for i in latest.steps.indices {
            latest.steps[i].files=latest.steps[i].files.map{moved[$0] ?? $0}
        }
        let known=Set(new+history.present.steps.flatMap(\.files))
        if latest.steps.flatMap(\.files).allSatisfy(known.contains){
            commit(latest)
        }else{
            commit(saved);edit(latest)
        }
    }
    @discardableResult func flush()->Bool {
        pending?.cancel();pending=nil
        if inFlight != nil {finishImport()}
        if dirty {
            pending?.cancel();beginSave()
            if inFlight != nil {finishImport()}
        }
        return !dirty
    }
    private func commit(_ value:Skill){
        if value != history.present {
            history.past=Array((history.past+[history.present]).suffix(20))
            history.present=value;history.future=[]
        }
        persist()
    }
    private func persist(){
        let page=history.present
        var pages=model.pages
        if let i=pages.firstIndex(where:{$0.id==page.id}){pages[i]=page}else{pages.append(page)}
        do {
            let data=try JSONEncoder().encode(pages),versions=try JSONEncoder().encode(history)
            defaults.set(data,forKey:"local-skills-v1")
            defaults.set(versions,forKey:historyKey)
            model.pages=pages
            if draft != page {draft=page}
            dirty=false
            let title=page.prepared().name
            if title.isEmpty {message="已存草稿 · 请命名"}
            else if pages.contains(where:{$0.id != page.id && $0.prepared().name==title}) {message="已存草稿 · 名称重复"}
            else{message="已自动保存"}
            if let id=model.openStep,!page.steps.contains(where:{$0.id==id}) {model.openStep=nil}
        }catch{message="保存失败，请重试";dirty=true}
    }
    func undo(){
        if !flush(){
            pending?.cancel();draft=history.present;dirty=false;message="已撤销未保存的改动";return
        }
        guard let last=history.past.popLast() else{return}
        history.future.append(history.present);history.present=last;persist()
    }
    func redo(){
        guard canRedo,let next=history.future.popLast() else{return}
        history.past.append(history.present);history.present=next;persist()
    }
}
