import AppKit
import ScreenCaptureKit
import ImageIO

final class WindowReader: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    private let hasDisplayAccess:()->Bool
    init(hasDisplayAccess:@escaping ()->Bool = CGPreflightScreenCaptureAccess){
        self.hasDisplayAccess=hasDisplayAccess
        super.init()
    }
    var displayChanging:(()->Void)?
    var displayAccessNeeded:(()->Void)?
    private var stream: SCStream?
    private var activeSource:(SCContentFilter,SCStreamConfiguration)?
    private var earlyFrame:(Int,Data)?
    private var pendingRead=0
    var cancelled:(()->Void)?
    func readCurrent(){
        guard let (filter,c)=activeSource else{cancelled?();return}
        if wantsDisplay && !hasDisplayAccess() {
            stop();displayAccessNeeded?();return
        }
        pendingRead+=1
        let key=session,read=pendingRead
        capture(filter,c,session:key,read:read)
    }
    // A newly presented window can have a nil or entirely uniform first
    // frame. Retry only that window, without extending the original grant.
    private func capture(_ filter:SCContentFilter,_ config:SCStreamConfiguration,
                         session key:Int,read:Int?=nil,retries:Int=2){
        SCScreenshotManager.captureImage(contentFilter:filter,configuration:config){[weak self] image,error in
            let data=image.flatMap{WindowSampler.hasContent($0) ? WindowSampler.jpeg($0):nil}
            let reason=error.map{"截图失败（"+String(($0 as NSError).code)+"），请重新选窗"} ?? "画面为空，请确认窗口已显示"
            DispatchQueue.main.async{
                guard let self,self.session==key,read.map({$0==self.pendingRead}) ?? self.waiting else{return}
                if data==nil,retries>0 {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.25){[weak self] in
                        guard let self,self.session==key,read.map({$0==self.pendingRead}) ?? self.waiting else{return}
                        self.capture(filter,config,session:key,read:read,retries:retries-1)
                    }
                    return
                }
                if read==nil {self.finishSelection()}
                if let data {self.snapshot?(data)}else{self.stop(self.wantsDisplay ? "未能读取屏幕，请检查共享权限或重试":reason)}
            }
        }
    }
    func abortPick(){
        pendingRead+=1
        if waiting {releaseSession()}
    }
    private lazy var picker = SCContentSharingPicker.shared
    private var pickerActive = false
    private var waiting = false
    private var single = true
    private var wantsDisplay = false
    private var followingDocument = false
    private var displayDeadline:DispatchWorkItem?
    private func boundDisplayRead(_ key:Int){
        displayDeadline?.cancel()
        let task=DispatchWorkItem{[weak self] in
            guard let self,self.waiting,self.session==key else{return}
            self.stop("读取屏幕超时，请重试")
        }
        displayDeadline=task
        DispatchQueue.main.asyncAfter(deadline:.now()+8,execute:task)
    }
    // A running skill stays on the display chosen at launch, even if the
    // pointer subsequently travels to another display.
    func readDisplay(){openDisplay(once:true)}
    func followDisplay(){openDisplay(once:false)}
    private func openDisplay(once:Bool){
        guard stream==nil,!waiting else{cancelled?();return}
        // Neither path asks for permission or presents the sharing picker.
        guard hasDisplayAccess() else{displayAccessNeeded?();return}
        single=once;wantsDisplay=true;waiting=true;session+=1
        let key=session
        boundDisplayRead(key)
        let screen=NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main
        guard let id=(screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else{
            stop("未找到当前显示器");return
        }
        SCShareableContent.getExcludingDesktopWindows(false,onScreenWindowsOnly:true){[weak self] content,_ in
            DispatchQueue.main.async{
                guard let self,self.waiting,self.session==key else{return}
                guard let content,let screen=content.displays.first(where:{$0.displayID==id}) else{
                    self.stop("无法读取当前显示器，请重试");return
                }
                let own=content.applications.filter{
                    $0.processID==ProcessInfo.processInfo.processIdentifier || $0.bundleIdentifier==Bundle.main.bundleIdentifier
                }
                let filter=SCContentFilter(display:screen,excludingApplications:own,exceptingWindows:[])
                self.begin(filter,display:screen)
            }
        }
    }
    private var timeout: DispatchWorkItem?
    private var session = 0
    private(set) var target:MarkTarget?
    var snapshot: ((Data)->Void)?
    private var sampler: WindowSampler?
    private(set) var revision = 0
    var frame: ((Int,Data)->Void)?
    func acknowledge(_ id:Int) {sampler?.acknowledge(id)}
    var status: ((Bool,String)->Void)?
    // Only bind an already verified, frontmost document. Never open a picker
    // or broaden an unavailable window to the entire display.
    func followWindow(_ window:SCWindow) {
        guard stream==nil,!waiting,hasDisplayAccess() else{stop("无法读取文档窗口");return}
        followingDocument=true;single=false;wantsDisplay=false;waiting=true;session+=1
        begin(SCContentFilter(desktopIndependentWindow:window),selected:window)
    }
    @available(macOS 14.4,*)
    func probe(_ window:NSWindow){
        guard stream==nil,!waiting else{cancelled?();return}
        single=true;wantsDisplay=false;session+=1;waiting=true
        let key=session
        SCShareableContent.getCurrentProcessShareableContent { [weak self,weak window] content,_ in
            DispatchQueue.main.async {
                guard let self,self.waiting,self.session==key else{return}
                guard let window,window.isVisible,
                      let w=content?.windows.first(where:{Int($0.windowID)==window.windowNumber}) else{
                    self.stop("未能获取自检窗口");return
                }
                self.begin(SCContentFilter(desktopIndependentWindow:w),selected:w)
            }
        }
    }
    func select(once:Bool) {
        guard stream==nil,!waiting else{return}
        single=once;wantsDisplay=false
        session+=1
        waiting = true
        // Only an explicit click can enter this path. Never request broad access.
        if CGPreflightScreenCaptureAccess(){
            let key=session
            SCShareableContent.getExcludingDesktopWindows(true,onScreenWindowsOnly:true){[weak self] content,_ in
                DispatchQueue.main.async {
                    guard let self,self.waiting,self.session==key else{return}
                    let windows=(content?.windows ?? []).filter{
                        $0.windowLayer==0 && $0.owningApplication != nil &&
                        $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier &&
                        $0.frame.width>80 && $0.frame.height>60
                    }
                    if windows.isEmpty {self.systemPicker();return}
                    let menu=NSMenu()
                    menu.addItem(withTitle:once ? "检查一个窗口":"跟随一个窗口 · 10 分钟",action:nil,keyEquivalent:"")
                    menu.addItem(.separator())
                    for (index,window) in windows.enumerated(){
                        let name=window.owningApplication?.applicationName ?? ""
                        let title=(window.title ?? "").replacingOccurrences(of:"\n",with:" ")
                        let label=String((name+" · "+(title.isEmpty ? "窗口 \(index+1)":title)).prefix(46))
                        let item=menu.addItem(withTitle:label,action:#selector(self.pick(_:)),keyEquivalent:"")
                        item.target=self;item.representedObject=window
                    }
                    menu.addItem(.separator())
                    menu.addItem(withTitle:"使用系统选择器…",action:#selector(self.useSystem),keyEquivalent:"").target=self
                    if !menu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil), self.session==key {
                        self.waiting=false;self.cancelled?()
                    }
                }
            }
        }else{systemPicker()}
    }
    @objc private func useSystem(){if waiting{systemPicker()}}
    @objc private func pick(_ item:NSMenuItem){
        guard waiting,let window=item.representedObject as? SCWindow else{return}
        begin(SCContentFilter(desktopIndependentWindow:window),selected:window)
    }
    private func systemPicker(){
        guard waiting,!wantsDisplay else{return}
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "local.tongmu.mini"]
        config.allowsChangingSelectedContent = false
        picker.defaultConfiguration = config
        pickerActive=true
        picker.add(self)
        picker.isActive = true
        NSApp.activate(ignoringOtherApps:true)
        picker.present(using:.window)
    }
    private func finishSelection(){
        displayDeadline?.cancel();displayDeadline=nil
        waiting=false
        guard pickerActive else{return}
        pickerActive=false
        picker.remove(self)
        picker.isActive=false
    }
    func stop(_ message:String = "") {
        releaseSession()
        status?(false,message)
    }
    private func releaseSession(){
        session+=1; timeout?.cancel();timeout=nil
        let old = stream
        stream=nil;activeSource=nil;earlyFrame=nil;target=nil;followingDocument=false
        old?.stopCapture { _ in }
        finishSelection()
        sampler?.stop();sampler=nil;revision=0
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { if self.pickerActive && self.waiting { self.finishSelection();self.cancelled?() } }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { if self.pickerActive && self.waiting {self.stop("未能打开共享选择器")} }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self,self.pickerActive else{return}
            self.begin(filter)
        }
    }
    private func begin(_ filter:SCContentFilter,selected:SCWindow?=nil,display:SCDisplay?=nil){
        guard waiting else{return}
        guard filter.style == (wantsDisplay ? .display:.window) else {stop("共享范围不符，请重新选择");return}
        let c = SCStreamConfiguration(), r=filter.contentRect
        var chosen=selected
        if #available(macOS 15.2,*),chosen==nil,filter.includedWindows.count==1 {chosen=filter.includedWindows.first}
        target=nil
        if wantsDisplay {
            if let screen=display {
                let rect=CGDisplayBounds(screen.displayID)
                if abs(rect.width-r.width)<2,abs(rect.height-r.height)<2 {
                    target=MarkTarget(id:kCGNullWindowID,bounds:rect,display:screen.displayID)
                }
            }
        }else if let w=chosen,abs(w.frame.width-r.width)<2,abs(w.frame.height-r.height)<2 {
            target=MarkTarget(id:w.windowID,bounds:w.frame)
        }
        c.ignoreShadowsSingleWindow=true
        let ratio = min(2,1600/max(1,r.width),1400/max(1,r.height))
        c.width=max(2,Int(r.width*ratio)/2*2); c.height=max(2,Int(r.height*ratio)/2*2)
        c.capturesAudio=false; c.showsCursor=false; c.queueDepth=3
        c.minimumFrameInterval=CMTime(value:1,timescale:2)
        c.pixelFormat=kCVPixelFormatType_32BGRA
        let key=self.session
        if self.single {
            // This path never starts an SCStream.
            if wantsDisplay {boundDisplayRead(key)}
            capture(filter,c,session:key,retries:wantsDisplay ? 0:2)
            return
        }
        let s=SCStream(filter:filter,configuration:c,delegate:self)
        self.stream=s
        let source=WindowSampler(desktop:wantsDisplay)
        self.sampler=source
        source.changing={ [weak self,weak source] in
            DispatchQueue.main.async {
                guard let self,let source,self.sampler === source else{return}
                self.displayChanging?()
            }
        }
        source.changed={ [weak self,weak source] id in
            DispatchQueue.main.async {guard let self,let source,self.sampler === source else{return}
                self.revision=id
                if self.followingDocument {self.displayChanging?()}
            }
        }
        source.output={ [weak self,weak source] id,data in
            DispatchQueue.main.async {guard let self,let source,self.sampler === source,self.revision==id else{return}
                if self.waiting {self.earlyFrame=(id,data)}else{self.frame?(id,data)}
            }
        }
        do {
            try s.addStreamOutput(source,type:.screen,sampleHandlerQueue:source.queue)
            s.startCapture { [weak self] error in DispatchQueue.main.async {
                guard let self,self.stream === s,self.session==key else {
                    // Cancellation can race startCapture's completion.
                    if error==nil {s.stopCapture{_ in}}
                    return
                }
                if error != nil {self.stop(self.wantsDisplay ? "无法读取当前屏幕":"无法读取所选窗口");return}
                self.waiting=false;self.activeSource=(filter,c)
                if self.wantsDisplay || self.followingDocument {
                    self.displayDeadline?.cancel();self.displayDeadline=nil
                    self.ensureFirstFrame(key)
                }else{
                    let timer=DispatchWorkItem{[weak self] in
                        guard let self,self.session==key else{return}
                        self.stop()
                    }
                    self.timeout=timer
                    DispatchQueue.main.asyncAfter(wallDeadline:.now()+600,execute:timer)
                }
                self.status?(true,"")
                if let (id,data)=self.earlyFrame,self.session==key,self.revision==id {
                    self.earlyFrame=nil;self.frame?(id,data)
                }
            }}
        } catch { self.stop(wantsDisplay ? "屏幕观察未开启":"窗口观察未开启") }
    }
    // A static display can report only idle buffers. Seed the same sampler
    // from a single screenshot if a complete stream frame never arrived.
    private func ensureFirstFrame(_ key:Int){
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5){[weak self] in
            guard let self,self.session==key,self.revision==0,
                  let (filter,c)=self.activeSource,let sampler=self.sampler else{return}
            guard self.hasDisplayAccess() else{self.stop();self.displayAccessNeeded?();return}
            SCScreenshotManager.captureSampleBuffer(contentFilter:filter,configuration:c){[weak self] sample,_ in
                DispatchQueue.main.async{
                    guard let self,self.session==key,self.revision==0 else{return}
                    guard let pixel=sample?.imageBuffer else{self.stop("未能读取屏幕，请重试");return}
                    sampler.queue.async{sampler.seed(pixel)}
                }
            }
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if self.stream === stream {self.stop(self.wantsDisplay ? "屏幕观察已停止":"窗口观察已停止")} }
    }
}

// Each selected window owns an independent sampler. Only the most recent
// candidate buffer is retained, including when the window goes static.
final class WindowSampler: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label:"studio.frames",qos:.utility)
    private let desktop:Bool
    private var sent:ScreenPrint?
    private var latest:ScreenPrint?
    private var sentAt:TimeInterval = -.infinity
    private var policy = WatchPolicy()
    private var pending: CVPixelBuffer?
    private var timer: DispatchWorkItem?
    private var revision = 0
    init(desktop:Bool=false){
        self.desktop=desktop
        super.init()
    }
    static func hasContent(_ image:CGImage)->Bool{
        guard image.width>12,image.height>12,
              let c=CGContext(data:nil,width:96,height:64,bitsPerComponent:8,bytesPerRow:96,
                              space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
              let raw=c.data else{return false}
        c.interpolationQuality = .high
        c.draw(image,in:CGRect(x:0,y:0,width:96,height:64))
        let samples=UnsafeBufferPointer(start:raw.assumingMemoryBound(to:UInt8.self),count:96*64)
        return Int(samples.max()!)-Int(samples.min()!)>3
    }
    static func jpeg(_ pixel: CVPixelBuffer) -> Data? {
        guard CVPixelBufferGetPixelFormatType(pixel)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel,.readOnly)==kCVReturnSuccess else{return nil}
        defer {CVPixelBufferUnlockBaseAddress(pixel,.readOnly)}
        guard let data=CVPixelBufferGetBaseAddress(pixel),
              let context=CGContext(data:data,width:CVPixelBufferGetWidth(pixel),height:CVPixelBufferGetHeight(pixel),
                 bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),space:CGColorSpaceCreateDeviceRGB(),
                 bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let image=context.makeImage() else{return nil}
        return jpeg(image)
    }
    static func jpeg(_ image:CGImage)->Data? {
        let bytes=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(bytes,"public.jpeg" as CFString,1,nil) else{return nil}
        CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:0.84] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else{return nil}
        return bytes as Data
    }
    var changing:(()->Void)?
    var changed: ((Int)->Void)?
    var output: ((Int,Data)->Void)?

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer=nil
            self.pending=nil
            self.sent=nil;self.latest=nil
            self.policy=WatchPolicy()
        }
    }

    func stream(_ stream:SCStream,didOutputSampleBuffer buffer:CMSampleBuffer,of type:SCStreamOutputType){
        guard type == .screen,buffer.isValid,let pixel=buffer.imageBuffer,
              let attachments=CMSampleBufferGetSampleAttachmentsArray(buffer,createIfNecessary:false)
                  as? [[SCStreamFrameInfo:Any]],
              let raw=attachments.first?[.status] as? Int,SCFrameStatus(rawValue:raw) == .complete else{return}
        accept(pixel)
    }

    func seed(_ pixel:CVPixelBuffer){
        if revision==0 && pending==nil {accept(pixel)}
    }

    func accept(_ pixel:CVPixelBuffer) {
        guard let signature=ScreenPrint(pixel:pixel) else{return}
        if desktop {sampleDesktop(pixel,signature);return}
        guard policy.change(signature,at:ProcessInfo.processInfo.systemUptime) else{return}
        revision += 1
        let id=revision
        changed?(id)
        timer?.cancel()
        pending=nil
        guard policy.due != nil else{return}
        pending=pixel
        schedule(id)
    }

    // A clock or animation can keep an entire desktop from ever settling.
    // Keep the most recent changed frame without pushing its deadline back.
    private func sampleDesktop(_ pixel:CVPixelBuffer,_ signature:ScreenPrint){
        if timer==nil,let sent,!signature.differs(from:sent){return}
        pending=pixel;latest=signature
        guard timer==nil else{return}
        // Hide the previous ring while the user scrolls. Redraw even if
        // the page returns to its first position during the settling time.
        if sent != nil {changing?()}
        let delay=max(WatchPolicy.settle,sentAt+WatchPolicy.minFireGap-ProcessInfo.processInfo.systemUptime)
        let job=DispatchWorkItem{[weak self] in
            guard let self,let pixel=self.pending,let signature=self.latest else{return}
            self.timer=nil;self.pending=nil;self.latest=nil
            guard let data=Self.jpeg(pixel) else{return}
            self.sent=signature;self.sentAt=ProcessInfo.processInfo.systemUptime
            self.revision+=1
            self.changed?(self.revision)
            self.output?(self.revision,data)
        }
        timer=job
        queue.asyncAfter(deadline:.now()+delay,execute:job)
    }

    private func schedule(_ id:Int) {
        guard let due=policy.due else{return}
        let task=DispatchWorkItem{[weak self] in
            guard let self,self.revision==id,let pixel=self.pending else{return}
            guard self.policy.fire(at:ProcessInfo.processInfo.systemUptime) else {
                self.schedule(id)
                return
            }
            self.pending=nil
            self.timer=nil
            guard let data=Self.jpeg(pixel) else{return}
            self.output?(id,data)
        }
        timer=task
        queue.asyncAfter(deadline:.now()+max(0,due-ProcessInfo.processInfo.systemUptime),execute:task)
    }

    func acknowledge(_ id:Int) {
        queue.async {if self.revision==id {self.policy.acknowledge()}}
    }
}
