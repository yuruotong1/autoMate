import AppKit

// Screenshot coordinates are fractions measured from the top left. AppKit's
// origin is the bottom left of the primary screen, also for external displays.
struct MarkTarget {
    let id:CGWindowID
    let bounds:CGRect
    var display:CGDirectDisplayID?=nil
    // A display's capture is scaled independently of its Retina resolution.
    // Resolve the same display rather than the active app's screen or cursor.
    func appKitFrame(top:CGFloat)->CGRect? {
        if let display {
            return NSScreen.screens.first{screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value==display
            }?.frame
        }
        return CGRect(x:bounds.minX,y:top-bounds.maxY,width:bounds.width,height:bounds.height)
    }
    static func project(_ box:[Double],in frame:CGRect,top:CGFloat)->CGRect? {
        project(box,into:CGRect(x:frame.minX,y:top-frame.maxY,width:frame.width,height:frame.height))
    }
    static func project(_ box:[Double],into frame:CGRect)->CGRect? {
        guard box.count==4,box.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),
              box[2]>0,box[3]>0,box[0]+box[2]<=1.00001,box[1]+box[3]<=1.00001,
              frame.width>0,frame.height>0 else{return nil}
        return CGRect(x:frame.minX+box[0]*frame.width,
                      y:frame.maxY-(box[1]+box[3])*frame.height,
                      width:box[2]*frame.width,height:box[3]*frame.height)
    }
    func obstruction(_ rect:NSRect,top:CGFloat)->String? {
        if let display {
            return CGDisplayIsActive(display) != 0 && CGDisplayBounds(display)==bounds ? nil:"显示器已变更"
        }
        guard let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else{return "窗口列表不可用"}
        let area=CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
        for info in list {
            guard let number=info[kCGWindowNumber as String] as? CGWindowID,
                  let data=info[kCGWindowBounds as String] as? NSDictionary,
                  let frame=CGRect(dictionaryRepresentation:data) else{continue}
            if number==id {
                return abs(frame.minX-bounds.minX)<1 && abs(frame.minY-bounds.minY)<1 &&
                  abs(frame.width-bounds.width)<1 && abs(frame.height-bounds.height)<1 ? nil:"窗口已移动"
            }
            if (info[kCGWindowOwnerPID as String] as? Int32) != ProcessInfo.processInfo.processIdentifier,
               frame.intersects(area),(info[kCGWindowLayer as String] as? Int)==0 {return "目标被遮挡"}
        }
        return "窗口不可见"
    }
}
// The same pen is used for hand-drawn and automatically placed marks.
enum AnnotationInk {
    static let red=NSColor(srgbRed:0.92,green:0.20,blue:0.16,alpha:1)
    static func stroke(_ path:NSBezierPath) {
        path.lineCapStyle = .round;path.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.88).setStroke();path.lineWidth=4.8;path.stroke()
        red.setStroke();path.lineWidth=2.4;path.stroke()
    }
    static func arrow(from a:CGPoint,to b:CGPoint)->NSBezierPath {
        let path=NSBezierPath()
        let dx=b.x-a.x,dy=b.y-a.y,len=hypot(dx,dy)
        guard len>4 else{return path}
        let bend=min(15,len*0.14)
        let c=CGPoint(x:a.x+dx*0.57-dy/len*bend,y:a.y+dy*0.57+dx/len*bend)
        path.move(to:a);path.curve(to:b,controlPoint1:c,controlPoint2:c)
        let angle=atan2(b.y-c.y,b.x-c.x),arm=min(11,len*0.36)
        for theta in [angle-0.49,angle+0.49]{
            path.move(to:b);path.line(to:CGPoint(x:b.x-arm*cos(theta),y:b.y-arm*sin(theta)))
        }
        return path
    }
    static func endpoints(_ note:CGRect,_ box:CGRect)->(CGPoint,CGPoint)? {
        let gapX=max(note.minX-box.maxX,box.minX-note.maxX)
        let gapY=max(note.minY-box.maxY,box.minY-note.maxY)
        guard max(gapX,gapY)>26 else{return nil}
        if gapX>gapY {
            let left=note.maxX<=box.minX
            let y=min(max(box.midY,note.minY+10),note.maxY-10)
            return (CGPoint(x:left ? note.maxX+3:note.minX-3,y:y),
                    CGPoint(x:left ? box.minX-3:box.maxX+3,y:box.midY))
        }
        let below=note.maxY<=box.minY
        let x=min(max(box.midX,note.minX+10),note.maxX-10)
        return (CGPoint(x:x,y:below ? note.maxY+3:note.minY-3),
                CGPoint(x:box.midX,y:below ? box.minY-3:box.maxY+3))
    }
}
private final class InkView:NSView {
    var paths=[NSBezierPath]()
    override func draw(_ dirtyRect:NSRect){
        NSColor.clear.setFill();dirtyRect.fill(using:.copy)
        paths.forEach(AnnotationInk.stroke)
    }
}
final class Marker {
    private var panel:NSPanel?
    private var timer:Timer?
    private var guidance=false
    private var spaceObserver:NSObjectProtocol?
    private(set) var problem=""
    private(set) var arrowCount=0
    private(set) var boxes=[CGRect]()
    func clear(){
        timer?.invalidate();timer=nil
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver=nil
        }
        guidance=false
        panel?.orderOut(nil);panel=nil;boxes=[];arrowCount=0;problem=""
    }
    deinit {clear()}
    func connect(to note:CGRect?){
        guard let panel,let view=panel.contentView as? InkView else{return}
        var paths=boxes.map{box in
            let radius=guidance ? min(box.width,box.height)/2:6
            return NSBezierPath(roundedRect:box,xRadius:radius,yRadius:radius)
        }
        if let note {
            for box in boxes {
                guard let (a,b)=AnnotationInk.endpoints(note,box),hypot(b.x-a.x,b.y-a.y)<360 else{continue}
                let path=AnnotationInk.arrow(from:a,to:b)
                if !boxes.contains(where:{$0 != box && $0.intersects(path.bounds)}) {paths.append(path)}
            }
        }
        arrowCount=paths.count-boxes.count
        let frame=paths.reduce(CGRect.null){$0.union($1.bounds)}.insetBy(dx:-4,dy:-4).integral
        panel.setFrame(frame,display:false)
        let move=AffineTransform(translationByX:-frame.minX,byY:-frame.minY)
        for path in paths {path.transform(using:move)}
        view.paths=paths;view.needsDisplay=true
    }
    func show(_ box:[Double],on target:MarkTarget,others:[[Double]]=[],guidance:Bool=false)->CGRect?{
        clear()
        guard let top=NSScreen.screens.first?.frame.maxY,let area=target.appKitFrame(top:top) else{
            problem="显示器已变更";return nil
        }
        for coords in [box]+Array(others.prefix(2)){
            guard let rect=MarkTarget.project(coords,into:area),
                  !boxes.contains(where:{$0.intersects(rect)}) else{problem="坐标无效";continue}
            if let reason=target.obstruction(rect,top:top){problem=reason;continue}
            var ring=rect.insetBy(dx:guidance ? -10:-6,dy:guidance ? -6:-4).integral
            if target.display != nil {ring=ring.intersection(area.insetBy(dx:3,dy:3))}
            guard !ring.isEmpty else{problem="坐标无效";continue}
            boxes.append(ring)
        }
        guard let first=boxes.first else{return nil}
        self.guidance=guidance
        let p=NSPanel(contentRect:first,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=false
        p.ignoresMouseEvents=true;p.level = .floating;p.hidesOnDeactivate=false
        p.collectionBehavior=[.transient,.ignoresCycle,.fullScreenAuxiliary]
        p.contentView=InkView(frame:CGRect(origin:.zero,size:first.size))
        panel=p;connect(to:nil);p.orderFrontRegardless()
        if guidance {
            spaceObserver=NSWorkspace.shared.notificationCenter.addObserver(
                forName:NSWorkspace.activeSpaceDidChangeNotification,object:nil,queue:.main
            ){[weak self] _ in self?.clear()}
        }
        let end=guidance ? Double.infinity:ProcessInfo.processInfo.systemUptime+9
        timer=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){[weak self] timer in
            guard let self else{timer.invalidate();return}
            if ProcessInfo.processInfo.systemUptime>=end || target.appKitFrame(top:top) != area ||
                !self.boxes.allSatisfy({target.obstruction($0,top:top)==nil}) {self.clear()}
        }
        return first
    }
}
