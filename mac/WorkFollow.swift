import AppKit
import ScreenCaptureKit
import SwiftUI

final class WorkFollow:ObservableObject {
    @Published private(set) var enabled=false
    @Published private(set) var denied=false
    @Published private(set) var snapshot:WorkSnapshot?
    @Published private(set) var status=""
    private weak var center:WorkCenter?
    private var timer:Timer?
    private var observer:NSObjectProtocol?
    private var reader:WindowReader?
    private var target:WorkWindow?
    private var generation=0
    private var bindings=[String:WorkBinding]()
    private var budget=HintBudget()
    private let marker=Marker()
    private var tip:NSPanel?
    private var dismissal:DispatchWorkItem?
    private var progress:DispatchWorkItem?
    private let access:()->Bool
    @Published private(set) var web=false
    private var deadline=0.0
    private let document:()->WorkWindow?
    private let browser:()->WorkWindow?
    private func front()->WorkWindow? {web ? browser():document()}
    private var processing:Task<Void,Never>?
    var changed:((Bool)->Void)?
    var showWork:(()->Void)?
    init(center:WorkCenter,access:@escaping ()->Bool=CGPreflightScreenCaptureAccess,
         front:@escaping ()->WorkWindow?=WorkWindow.current,
         browser:@escaping ()->WorkWindow?=WorkWindow.browser) {
        self.center=center;self.access=access;self.document=front;self.browser=browser
    }
    func request(web:Bool) {
        if !access(){_ = CGRequestScreenCaptureAccess()}
        start(web:web)
    }
    func start(web:Bool=false) {
        guard !enabled else{return}
        self.web=web
        deadline=ProcessInfo.processInfo.systemUptime+15
        guard access() else{stop();denied=true;return}
        denied=false;enabled=true;changed?(true)
        status=web ? "请在 15 秒内切到要核对的网页":"切到文档窗口，桐木会自动匹配项目和场景"
        observer=NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main
        ){[weak self] _ in self?.poll()}
        timer=Timer.scheduledTimer(withTimeInterval:0.45,repeats:true){[weak self] _ in self?.poll()}
        poll()
    }
    func stop(_ reason:String="") {
        timer?.invalidate();timer=nil
        if let observer{NSWorkspace.shared.notificationCenter.removeObserver(observer);self.observer=nil}
        disconnect();snapshot=nil;bindings.removeAll();budget=HintBudget()
        enabled=false;denied=false;status=reason;changed?(false)
    }
    private func clearHint(){
        dismissal?.cancel();dismissal=nil;tip?.orderOut(nil);tip=nil
        marker.clear()
    }
    private func invalidate(){
        processing?.cancel();processing=nil
        progress?.cancel();progress=nil;clearHint();snapshot=nil
    }
    private func disconnect(){
        generation+=1;target=nil
        let old=reader;reader=nil;old?.status=nil;old?.stop()
        invalidate()
    }
    func poll(){
        guard enabled else{return}
        guard access() else{stop();denied=true;return}
        let next=front()
        if web {
            if let target,target.key != next?.key {
                stop("已离开原网页，跟随已停止。");return
            }
            if next==nil && ProcessInfo.processInfo.systemUptime>deadline {
                stop("未选中网页，跟随已停止。");return
            }
        }
        if next==nil && NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            if snapshot != nil {snapshot=nil}
        }
        guard next != target else{return}
        let last=snapshot
        disconnect()
        guard let next else{
            snapshot=last
            status="等待文档窗口"
            return
        }
        target=next;status="正在核对可见字段…"
        let token=generation
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45){[weak self] in
            guard let self,self.matches(token) else{return}
            self.windows(for:next){[weak self] content,_ in
                DispatchQueue.main.async {
                    guard let self,self.matches(token) else{return}
                    guard let w=content?.windows.first(where:{ $0.windowID==next.id && $0.isOnScreen &&
                        $0.owningApplication?.processID==next.pid && $0.owningApplication?.bundleIdentifier==next.app &&
                        $0.frame==next.frame && $0.title==next.title }) else{
                        self.stop("当前窗口无法读取，请切回文档后重试。");return
                    }
                    self.attach(w,token:token)
                }
            }
        }
    }
    private func windows(for window:WorkWindow,completion:@escaping (SCShareableContent?,Error?)->Void){
        if #available(macOS 14.4,*),window.pid==ProcessInfo.processInfo.processIdentifier {
            SCShareableContent.getCurrentProcessShareableContent(completionHandler:completion)
        }else{
            SCShareableContent.getExcludingDesktopWindows(true,onScreenWindowsOnly:true,completionHandler:completion)
        }
    }
    private func matches(_ token:Int)->Bool {
        enabled && token==generation && access() && target != nil && target==front()
    }
    private func attach(_ window:SCWindow,token:Int) {
        let source=WindowReader(hasDisplayAccess:access)
        reader=source
        source.status={ [weak self] on,message in
            guard let self,!on,token==self.generation else{return}
            self.stop(message.isEmpty ? "跟随文档已暂停。":message)
        }
        source.displayAccessNeeded={ [weak self] in
            guard let self,token==self.generation else{return}
            self.stop();self.denied=true
        }
        source.displayChanging={ [weak self] in
            guard let self,self.generation==token else{return}
            self.invalidate()
        }
        source.frame={ [weak self,weak source] revision,data in
            guard let self,self.matches(token),let target=self.target,let center=self.center else{return}
            let checks=center.scenes.flatMap(\.checks)+center.ledger.projects.flatMap(\.rules)
            let labels=Set(checks.map(\.label)+["项目名称","项目编号","项目号"])
            self.processing?.cancel()
            self.processing=Task{ @MainActor [weak self,weak source] in
                let result=await Task.detached(priority:.utility){try? WorkScreen.read(data,labels:labels)}.value
                guard !Task.isCancelled,let self,self.matches(token),source?.revision==revision else{return}
                guard let result else{self.stop("文字识别失败，可改用核对文件。");return}
                self.present(target,lines:result,token:token,revision:revision)
            }
        }
        source.followWindow(window)
    }
    private func present(_ window:WorkWindow,lines:[ScreenLine],token:Int,revision:Int) {
        guard let center else{return}
        if lines.contains(where:{PageAdvice.sensitive($0.text)}) {
            stop("检测到登录或敏感信息，已停止跟随。");return
        }
        let result=WorkSnapshot.inspect(window,lines:lines,center:center,binding:bindings[window.key])
        let report=result.report
        guard report.checked>0 || !report.sceneID.isEmpty || report.project != nil else{
            status="未匹配到项目或场景";return
        }
        snapshot=result
        guard !report.reference else{return}
        let project=center.ledger.projects.first{$0.id==report.project}
        let name=project.map{$0.name+" · "+report.scene} ?? report.scene
        if let issue=report.issues.first,let box=result.firstBox,let mark=reader?.target {
            let hint=issue.field+" · "+issue.message
            if budget.allow(window.key+name+hint,at:ProcessInfo.processInfo.systemUptime) {
                let ring=marker.show(box,on:mark,guidance:true)
                showTip(name,hint,target:mark,avoid:ring)
            }
        }
        // Log only a stable, independently identified scene. Do not write
        // screen-derived values, OCR excerpts or tasks into the ledger.
        guard !web,let project,report.checked>=2,!project.code.isEmpty,
              WorkReview.containsID(window.title,project.code),bindings[window.key]==nil else{return}
        let event=DispatchWorkItem{[weak self] in
            guard let self,self.matches(token),self.reader?.revision==revision,
                  let center=self.center,center.ledger.projects.contains(project) else{return}
            let text="窗口核对 · "+report.scene+" · "+report.summary
            if !center.ledger.events.contains(where:{$0.project==project.id && $0.text==text && Date().timeIntervalSince($0.date)<1800}){
                center.change{$0.log(project.id,text,source:"仅检查可见字段")}
            }
        }
        progress=event;DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:event)
    }
    func correct(_ key:String,project:UUID?,scene:String?){
        guard let center,let old=snapshot,old.window.key==key else{return}
        let binding=WorkBinding(project:project,scene:scene)
        let updated=WorkSnapshot.inspect(old.window,lines:old.lines,center:center,binding:binding)
        guard project==nil || updated.report.project==project else{center.message=updated.report.reason;return}
        center.message="";bindings[key]=binding;snapshot=updated;budget=HintBudget()
    }
    private func showTip(_ name:String,_ hint:String,target:MarkTarget,avoid:CGRect?){
        guard let top=NSScreen.screens.first?.frame.maxY,let area=target.appKitFrame(top:top),
              let screen=NSScreen.screens.first(where:{$0.frame.contains(CGPoint(x:area.midX,y:area.midY))})
              else{return}
        let bounds=screen.visibleFrame.intersection(area).insetBy(dx:16,dy:16)
        var frame=CGRect(x:bounds.maxX-304,y:bounds.maxY-90,width:304,height:90)
        if let avoid,avoid.intersects(frame){frame.origin.y=bounds.minY}
        guard bounds.contains(frame),avoid?.intersects(frame) != true else{marker.clear();return}
        let panel=NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.level = .floating;panel.hidesOnDeactivate=false
        panel.collectionBehavior=[.transient,.ignoresCycle,.fullScreenAuxiliary]
        panel.contentView=NSHostingView(rootView:FollowNote(name:name,hint:hint,web:web,open:{[weak self] in
            self?.clearHint()
            if self?.web==false {self?.showWork?()}
        },close:{[weak self] in self?.clearHint()}))
        tip=panel;panel.orderFrontRegardless()
        let job=DispatchWorkItem{[weak self] in self?.clearHint()}
        dismissal=job;DispatchQueue.main.asyncAfter(deadline:.now()+8,execute:job)
    }
}

private struct FollowNote:View {
    let name:String,hint:String
    let web:Bool
    let open:()->Void,close:()->Void
    var body:some View{
        HStack(alignment:.top,spacing:9){
            Button(action:open){
                VStack(alignment:.leading,spacing:6){
                    Label(name,systemImage:"eye").font(.caption).foregroundStyle(.teal).lineLimit(1)
                    Text(hint).font(.system(size:14,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.help(web ? "收起提示":"查看核对依据或纠正归属")
            Button(action:close){Image(systemName:"xmark")}.accessibilityLabel("关闭提示")
        }.buttonStyle(.plain).padding(14).frame(width:304,height:90)
          .background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
    }
}
