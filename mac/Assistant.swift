import SwiftUI
import AppKit

struct Step:Codable,Identifiable,Equatable {
    var id=UUID(),name="",desc="",fields="",guide="",action="",attachment=""
}
struct Skill:Codable,Identifiable,Equatable {
    var id=UUID(),name="",keys="",steps=[Step()]
    static func samples()->[Skill]{
        guard let url=Bundle.main.url(forResource:"samples",withExtension:"json"),
              let json=try? Data(contentsOf:url),
              let rows=try? JSONSerialization.jsonObject(with:json) as? [[String:Any]] else{return []}
        return rows.map { r in
            let steps=(r["steps"] as? [[String:String]] ?? []).map{s in
                Step(name:s["name"] ?? "",desc:s["desc"] ?? "",fields:s["fields"] ?? "",guide:s["guide"] ?? "")
            }
            return Skill(name:r["name"] as? String ?? "",keys:r["keys"] as? String ?? "",steps:steps)
        }
    }
}
struct Finding:Decodable {let state:String;var i:Int?,at:Int?,key:String?,note:String?}

final class Assistant:ObservableObject {
    @Published var skills:[Skill] = (UserDefaults.standard.data(forKey:"local-skills-v1").flatMap{try? JSONDecoder().decode([Skill].self,from:$0)}) ?? Skill.samples()
    @Published var compact=true
    @Published var recording=false
    @Published var details=false
    var expand:(()->Void)?
    var fold:(()->Void)?
    @Published var input=""
    @Published var notice=""
    @Published var listening=false
    @Published var observing=false
    @Published var working=false
    @Published var current:Skill?
    @Published var step=0
    @Published var issue=""
    @Published var note=""
    @Published var selected:UUID?
    var item:Step?{guard let s=current?.steps,s.indices.contains(step) else{return nil};return s[step]}
    private let voice=Voice(), reader=WindowReader()
    private var generation=0
    private var pending:Data?
    private var ongoing:Int?
    var update:(()->Void)?
    var reveal:(()->Void)?
    private var lastHint=""
    private var manual=false
    init(){
        reader.status={ [weak self] on,msg in
            guard let self=self else{return}
            self.observing=on;if !msg.isEmpty {self.notice=msg;self.expand?()};self.pending=nil;self.lastHint=""
            if on && !self.manual && self.input.isEmpty {self.fold?()}
            if !on && !self.manual { self.invalidate(); self.current=nil }
            self.update?()
        }
        reader.frame={ [weak self] data in
            guard let self=self,self.observing,!self.manual,!self.listening,self.input.isEmpty,self.compact || self.item != nil else{return}
            if self.ongoing != nil {self.pending=data;return}
            self.analyze(data)
        }
    }
    func invalidate(){generation+=1;ongoing=nil;working=false;pending=nil}
    func editText(_ value:String){
        if listening {stopVoice()}
        if ongoing != nil || working || manual || current != nil || !notice.isEmpty {reset()}
        input=value
    }
    func reset(){invalidate();details=false;current=nil;manual=false;notice="";issue="";note="";lastHint="";update?()}
    func stopVoice(){voice.stop();listening=false;recording=false}
    func dictate(){
        if listening {stopVoice();expand?();return}
        reset();let prior=input
        listening=true;compact=true
        voice.begin(started:{[weak self] in self?.recording=true}) { [weak self] t,done in
            guard let self=self else{return}
            if done{self.listening=false;self.recording=false;self.notice=t;self.expand?()}
            else{self.input=prior+t}
            self.update?()
        }
    }
    func toggleWatch(){
        if observing{reader.stop();return}
        stopVoice();reader.select()
    }
    func save(_ skill:Skill){
        if let i=skills.firstIndex(where:{$0.id==skill.id}){skills[i]=skill}else{skills.append(skill)}
        selected=skill.id
        if let data=try? JSONEncoder().encode(skills){UserDefaults.standard.set(data,forKey:"local-skills-v1")}
        reset()
    }
    func start(_ skill:Skill){
        reset();stopVoice();manual=true;current=skill;step=0;expand?();update?()
    }
    func next(){
        guard let f=current else{return}
        manual=true;invalidate()
        if step+1<f.steps.count{step+=1;issue="";note=""}
        else{reset();notice="流程完成 · "+f.name}
        update?()
    }
    func send(){
        guard !working else{return}
        stopVoice();reset()
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty{return}
        if ["停止观察","暂停观察","停止","暂停"].contains(value){if observing{reader.stop()};notice="已停止";update?();return}
        manual=true;analyze(nil)
    }
    func pastePicture(){
        stopVoice();reset()
        guard let pic=NSImage(pasteboard:.general),let image=pic.cgImage(forProposedRect:nil,context:nil,hints:nil) else {notice="请先复制一张截图";update?();return}
        let scale=min(1,1600/Double(image.width),1400/Double(image.height))
        let w=max(1,Int(Double(image.width)*scale)),h=max(1,Int(Double(image.height)*scale))
        guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
        c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        guard let scaled=c.makeImage(),let data=NSBitmapImageRep(cgImage:scaled).representation(using:.jpeg,properties:[.compressionFactor:0.9]) else{return}
        manual=true;input="";analyze(data)
    }
    private func analyze(_ image:Data?){
        let id=generation,watch = !manual
        guard let encoded=try? JSONEncoder().encode(skills),
              let list=try? JSONSerialization.jsonObject(with:encoded) else{return}
        var req:[String:Any]=["flows":list,"text":input]
        if let image=image{req["jpeg"]=image.base64EncodedString()}
        guard let payload=try? JSONSerialization.data(withJSONObject:req) else{return}
        ongoing=id;working = !watch
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Assistant.request(payload)
            DispatchQueue.main.async {
                if self.ongoing==id {self.ongoing=nil}
                guard self.generation==id else{return}
                if watch && !self.compact && self.current==nil {self.pending=nil;return}
                self.working=false
                if let f=result,let i=f.i,let j=f.at,self.skills.indices.contains(i),self.skills[i].steps.indices.contains(j){
                    let name=self.skills[i].name
                    self.current=self.skills[i];self.step=j;self.issue=f.key ?? "";self.note=f.note ?? "";self.notice=""
                    let hint=name+String(j)+self.issue
                    if watch && self.lastHint != hint{self.lastHint=hint;self.reveal?()}
                }else{
                    if watch && self.current != nil {self.compact=true}
                    self.current=nil;self.lastHint=""
                    switch result?.state {
                    case "none":self.notice=watch ? "" : "没有匹配的技能，点右侧菜单选择"
                    case "paused":self.notice=watch ? "" : "已暂停，未启动流程。"
                    case "tie":self.notice=watch ? "" : "匹配到多个技能，点右侧菜单选择"
                    default:self.notice="本地工具未响应，请重新尝试。"
                    }
                }
                self.update?()
                if let next=self.pending,self.observing,!self.manual,self.input.isEmpty,!self.listening{self.pending=nil;self.analyze(next)}
            }
        }
    }
    static func request(_ data:Data)->Finding? {
        guard let resources=Bundle.main.resourceURL else{return nil}
        let p=Process(),stdin=Pipe(),stdout=Pipe()
        p.executableURL=Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("node")
        p.arguments=[resources.appendingPathComponent("assist/desktop.mjs").path]
        p.currentDirectoryURL=resources;p.standardInput=stdin;p.standardOutput=stdout;p.standardError=FileHandle.nullDevice
        p.environment=["PATH":"/usr/bin:/bin","HOME":NSHomeDirectory(),"TMPDIR":NSTemporaryDirectory()]
        do {
            try p.run()
            DispatchQueue.global().asyncAfter(deadline:.now()+25){if p.isRunning{p.terminate()}}
            try stdin.fileHandleForWriting.write(contentsOf:data+Data([10]))
            try stdin.fileHandleForWriting.close()
            let bytes=stdout.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return try JSONDecoder().decode(Finding.self,from:bytes)
        } catch{return nil}
    }
    func quicker(){
        guard let a=item?.action.trimmingCharacters(in:.whitespacesAndNewlines),!a.isEmpty,
              let code=a.addingPercentEncoding(withAllowedCharacters:CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-_."))),
              let url=URL(string:"quicker:runaction:"+code),
              let target=NSWorkspace.shared.urlForApplication(toOpen:url) else{
            notice="未找到支持 Quicker 协议的应用";update?();return
        }
        let dialog=NSAlert();dialog.messageText="运行 Quicker 动作？";dialog.informativeText=target.lastPathComponent+" · "+a
        dialog.addButton(withTitle:"取消");dialog.addButton(withTitle:"运行")
        if dialog.runModal() == .alertSecondButtonReturn {NSWorkspace.shared.open(url)}
    }
}
