import AppKit
import Combine
import CryptoKit
import UniformTypeIdentifiers

extension WorkScene {
    static func catalog(_ skills:[Skill])->[WorkScene] {
        let separators=CharacterSet(charactersIn:",，、\n;；")
        var list=[WorkScene]()
        for skill in skills {
            var checks=[WorkCheck]()
            for step in skill.steps {
                let title = skill.name+" › "+step.name
                if let fields=step.writing {
                    for field in fields {
                        checks.append(WorkCheck(label:field.label,source:title,advice:field.prompt))
                    }
                }else{
                    for name in step.fields.components(separatedBy:separators) {
                        let field=name.trimmingCharacters(in:.whitespacesAndNewlines)
                        if !field.isEmpty {checks.append(WorkCheck(label:field,source:title,advice:step.desc))}
                    }
                }
            }
            guard !checks.isEmpty else{continue}
            let keys=skill.keys.components(separatedBy:separators)
            list.append(WorkScene(id:skill.id.uuidString,name:skill.name,keywords:keys,checks:checks))
        }
        if !list.contains(where:{$0.name.contains("方法开发计划书")}) {list.append(.plan)}
        return list
    }
}

extension WorkInput {
    static func fingerprint(_ key:String)->String {
        SHA256.hash(data:Data(key.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func file(_ url:URL)throws->WorkInput {
        guard url.isFileURL,let attrs=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey]),
              attrs.isRegularFile==true,attrs.isSymbolicLink != true,let size=attrs.fileSize,
              size<=32*1024*1024 else{throw ReadFailure.invalid}
        let body:String,partial:Bool
        if let image=MaterialImage.thumbnail(url,limit:2600){
            body=SkillContext.ocr(image);partial=true
        }else if let (doc,truncated)=SkillContext.document(url,limit:100000){
            body=String(doc.prefix(100000));partial=truncated || doc.count>100000
        }else{throw ReadFailure.noText}
        guard !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw ReadFailure.noText}
        return WorkInput(key:fingerprint(url.standardizedFileURL.path),title:url.lastPathComponent,
                         text:body.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n"),partial:partial)
    }
    enum ReadFailure:String,LocalizedError {
        case invalid="请选择不超过 32 MB 的本地文件。"
        case noText="没有读到文字。请尝试粘贴正文或选取清晰截图。"
        var errorDescription:String?{rawValue}
    }
}

final class WorkCenter:ObservableObject {
    @Published private(set) var ledger=WorkLedger()
    @Published private(set) var scenes=[WorkScene]()
    @Published private(set) var writing=[Skill]()
    @Published var selection:UUID?
    @Published private(set) var inbox=[WorkReport]()
    @Published var message=""
    @Published private(set) var busy=false
    @Published var alert:WorkTodo?
    lazy var follow=WorkFollow(center:self)
    private var inputs=[String:WorkInput]()
    private var damaged=false
    private let file:URL
    private var pages:AnyCancellable?
    private var timer:Timer?
    var attention:((String?)->Void)?
    private var sources=[String:URL]()
    private var stamp=[String:Date]()
    private var reading=Set<String>()
    init(model:Assistant,store:URL?=nil){
        file=store ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("桐木/Workspace/records.json")
        do{ledger=try WorkLedger.load(file)}
        catch{damaged=true;message=error.localizedDescription}
        pages=model.$pages.sink{[weak self] pages in
            let valid=pages.map{$0.prepared()}.filter{!$0.name.isEmpty}
            let scenes=WorkScene.catalog(valid)
            self?.scenes=scenes
            self?.writing=valid.filter(\.isWriting)+(scenes.contains(.plan) ? [Skill.standardPlan]:[])

        }
    }
    func start(){
        guard timer==nil else{return}
        timer=Timer.scheduledTimer(withTimeInterval:6,repeats:true){[weak self] _ in self?.tick()}
        tick()
    }
    func tick(_ now:Date=Date()){
        if alert==nil,let due=ledger.todos.filter({$0.needsAlert(now)}).min(by:{($0.due ?? now)<($1.due ?? now)}) {
            alert=due
            attention?("待办已到期 · "+due.title)
        }
        guard !busy else{return}
        for (key,url) in sources where !reading.contains(key) {
            guard let date=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date,
                  date != stamp[key] else{continue}
            read([url],watch:true)
            break
        }
    }
    @discardableResult func change(_ body:(inout WorkLedger)throws->Void)->Bool {
        guard !damaged else{message=WorkLedger.Error.damaged.localizedDescription;return false}
        do{
            var next=ledger
            try body(&next)
            try next.save(file)
            ledger=next;message=""
            if let alert,!ledger.todos.contains(where:{$0.id==alert.id && $0.needsAlert(Date())}){
                self.alert=nil;attention?(nil)
            }
            return true
        }catch{message=error.localizedDescription;return false}
    }
    func acknowledge(_ item:WorkTodo,delay:Bool=false){
        var task=item
        if delay {task.snoozedUntil=Date().addingTimeInterval(3600);task.reminded=nil}
        else {task.reminded=Date()}
        change{$0.changeTask(task)}
    }
    func check(_ input:WorkInput,watch:Bool=false){
        inputs[input.key]=input
        let report=WorkReview.inspect(input,scenes:scenes,projects:ledger.projects,binding:ledger.bindings[input.key])
        var recorded=false
        if let old=ledger.reports.first(where:{$0.id==report.id}),
           old.project != report.project || old.sceneID != report.sceneID || !report.canRecord {
            change{$0.hold(report.id)}
        }
        if ledger.pendingKeys?.contains(report.id)==true {
            message="文件内容与上次归类不同，已暂停比对。请重新选择项目和场景。"
        }else if report.canRecord {
            var next=ledger
            let modified=next.record(report)
            recorded = !modified || change{$0=next}
            if modified && watch && recorded {
                let count=ledger.compared(report).issues.count
                attention?(count==0 ? "重新核对后未发现规则内问题":"文件有更新 · \(count) 项待核对")
            }
        }
        inbox.removeAll{$0.id==input.key}
        if !recorded {inbox.insert(report,at:0)}
        if !watch {selection=recorded ? report.project:nil}
    }
    func classify(_ key:String,project:UUID?,scene:String?){
        guard let input=inputs[key] else{message="请重新打开原文件后归类。";return}
        let binding=WorkBinding(project:project,scene:scene)
        let review=WorkReview.inspect(input,scenes:scenes,projects:ledger.projects,binding:binding)
        guard review.project==project else{message=review.reason;return}
        guard change({$0.assign(key,to:binding)}) else{return}
        check(input)
    }
    @discardableResult func forget(_ key:String)->Bool{
        guard change({$0.forgetReport(key)}) else{return false}
        inbox.removeAll{$0.id==key}
        inputs[key]=nil;sources[key]=nil;stamp[key]=nil;return true
    }
    func removeProject(_ id:UUID)->Bool {
        let keys=Set(ledger.reports.filter{$0.project==id}.map(\.id)+inbox.filter{$0.project==id}.map(\.id))
        guard change({$0.remove(id)}) else{return false}
        follow.stop()
        inbox.removeAll{keys.contains($0.id)}
        for key in keys {inputs[key]=nil;sources[key]=nil;stamp[key]=nil}
        selection=nil
        return true
    }
    func refresh(_ project:UUID){
        let keys=ledger.reports.filter{$0.project==project}.map(\.id)
        for key in keys {if let input=inputs[key]{check(input,watch:true)}}
    }
    func loadSample(){
        check(WorkInput(key:"demo:test",title:"示例 · 测试记录",text:"产品名称：温度记录仪\n软件版本：v2.1\n测试环境：室温 23 ℃\n预期结果：偏差小于 1 ℃\n实际结果：通过\n证据编号：待补充",historical:true))
    }
    func sampleText(_ key:String)->String? {inputs[key]?.text}
    func hasInput(_ key:String)->Bool {inputs[key] != nil}
    func isFollowing(_ key:String)->Bool {sources[key] != nil}
    func stopFollowing(_ key:String){sources[key]=nil;stamp[key]=nil;objectWillChange.send()}
    func chooseFiles(){
        guard !busy else{return}
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true
        panel.prompt="核对文件"
        panel.message="本机核对 Word、PDF、文本和截图。本次运行期间会在文件更新后重新核对，可随时停止。"
        panel.allowedContentTypes=[.pdf,.image,.plainText,.rtf]+["doc","docx","md","csv"].compactMap{UTType(filenameExtension:$0)}
        panel.begin{[weak self] result in
            if result == .OK {self?.read(panel.urls)}
        }
    }
    func read(_ urls:[URL],watch:Bool=false){
        guard !busy,!urls.isEmpty else{return}
        guard urls.count<=20 else{message="每次最多核对 20 份文档。";return}
        busy=true;message=""
        let keys=urls.map{WorkInput.fingerprint($0.standardizedFileURL.path)}
        reading.formUnion(keys)
        let batch=Task.detached(priority:.userInitiated){
            urls.map{ url in
                let date=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date
                return (url,date,Result{try WorkInput.file(URL(fileURLWithPath:url.path))})
            }
        }
        Task{@MainActor [weak self] in
            let results=await batch.value
            guard let self else{return}
            self.busy=false;self.reading.subtract(keys)
            var errors=[String]()
            for (i,item) in results.enumerated(){
                let (url,date,result)=item
                if watch && self.sources[keys[i]]==nil{continue}
                switch result{
                case .success(let input):
                    self.sources[input.key]=url;self.stamp[input.key]=date
                    self.check(input,watch:watch)
                case .failure(let error):
                    self.stopFollowing(keys[i])
                    errors.append(url.lastPathComponent+" · "+error.localizedDescription)
                }
            }
            if urls.count>1 && !watch {self.selection=nil}
            if !errors.isEmpty {self.message=errors.joined(separator:"\n")}
        }
    }
}
