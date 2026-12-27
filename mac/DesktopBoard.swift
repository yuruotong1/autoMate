import AppKit
import SwiftUI

private final class NotePanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    init(_ size:NSSize){
        super.init(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed=false;isOpaque=false;backgroundColor = .clear
        hidesOnDeactivate=false;level = .floating
        collectionBehavior=[.transient,.ignoresCycle,.fullScreenAuxiliary]
        isMovableByWindowBackground=true
    }
}
private struct DragTab:NSViewRepresentable {
    final class Handle:NSView {
        override func mouseDown(with event:NSEvent){window?.performDrag(with:event)}
    }
    func makeNSView(context:Context)->Handle {Handle()}
    func updateNSView(_ nsView:Handle,context:Context){}
}
// Only the explanation is visible at rest. Use the margins to drag, and
// the context menu for the less frequent operations.
private struct Bubble:View {
    private final class Hover:ObservableObject { @Published var active=false }
    @StateObject private var hover=Hover()
    let text:String,scroll:Bool
    let draw:()->Void,close:()->Void
    private var words:some View {
        Text(verbatim:text).font(.system(size:14,weight:.medium)).lineSpacing(3)
            .foregroundStyle(Color(red:0.19,green:0.16,blue:0.10))
            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            .fixedSize(horizontal:false,vertical:true)
    }
    var body:some View{
        Group {
            if scroll { ScrollView {words} } else {words}
        }
        .padding(.leading,21).padding(.trailing,12).padding(.vertical,10)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        .background(Color(red:1,green:0.959,blue:0.776),in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .overlay(alignment:.top){DragTab().frame(height:9)}
        .overlay(alignment:.bottomLeading){
            if hover.active {
                Button(action:close){
                    Image(systemName:"xmark").font(.system(size:9,weight:.bold))
                        .foregroundStyle(Color.white).frame(width:16,height:16)
                        .background(Color.black.opacity(0.68),in:Circle())
                        .frame(width:21,height:21).contentShape(Rectangle())
                }.buttonStyle(.plain).help("关闭贴纸").accessibilityLabel("关闭贴纸")
                 .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onHover {over in withAnimation(.easeOut(duration:0.1)){hover.active=over}}
        .contextMenu{
            Button("复制回复"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string)}
            Button("桌面画板",action:draw)
            Button("收起贴纸",action:close)
        }
    }
}

private enum Pen:Int,CaseIterable {
    case free,box,oval,arrow,text
    var icon:String {["pencil","rectangle","circle","arrow.up.right","textformat"][rawValue]}
    var title:String {["自由画笔","画框","圈选","箭头","文字"][rawValue]}
}
private final class Tools:ObservableObject {
    @Published var pen=Pen.box
}
private struct Palette:View {
    @ObservedObject var tools:Tools
    let undo:()->Void,done:()->Void
    var body:some View{
        HStack(spacing:6){
            Image(systemName:"line.3.horizontal").foregroundStyle(.secondary).overlay(DragTab())
            ForEach(Pen.allCases,id:\.rawValue){tool in
                Button{tools.pen=tool}label:{
                    Image(systemName:tool.icon).frame(width:30,height:28)
                        .background(tools.pen==tool ? Color.teal.opacity(0.24):Color.clear,in:RoundedRectangle(cornerRadius:7))
                }.help(tool.title).accessibilityLabel(tool.title)
            }
            Divider().frame(height:19)
            Button(action:undo){Image(systemName:"arrow.uturn.backward").frame(width:27,height:28)}.help("撤销").accessibilityLabel("撤销")
            Button("完成",action:done).foregroundStyle(.teal).fontWeight(.medium).help("退出标注并清除画面 (Esc)")
        }.buttonStyle(.plain).padding(9).background(.regularMaterial,in:RoundedRectangle(cornerRadius:13))
    }
}
private final class CanvasView:NSView,NSTextFieldDelegate {
    struct Stroke {
        let pen:Pen,start:NSPoint
        var end:NSPoint,points:[NSPoint]=[],label=""
    }
    var marks=[Stroke]()
    var tools:Tools!
    private var field:NSTextField?
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    private func point(_ e:NSEvent)->NSPoint {convert(e.locationInWindow,from:nil)}
    func finishLabel(){
        guard let field else{return}
        self.field=nil
        if !field.stringValue.isEmpty {
            let p=field.frame.origin
            marks.append(Stroke(pen:.text,start:p,end:p,label:field.stringValue))
        }
        field.removeFromSuperview();needsDisplay=true
    }
    func controlTextDidEndEditing(_ obj:Notification){finishLabel()}
    override func mouseDown(with e:NSEvent){
        finishLabel()
        let p=point(e)
        if tools.pen == .text {
            let f=NSTextField(frame:NSRect(x:min(p.x,bounds.width-282),y:min(p.y,bounds.height-32),width:274,height:30))
            f.placeholderString="输入标注，回车确认";f.font = .systemFont(ofSize:16);f.delegate=self
            field=f;addSubview(f);window?.makeFirstResponder(f)
        }else{
            marks.append(Stroke(pen:tools.pen,start:p,end:p,points:[p]))
        }
    }
    override func mouseDragged(with e:NSEvent){
        guard field==nil,!marks.isEmpty else{return}
        let p=point(e),i=marks.count-1
        marks[i].end=p
        if marks[i].pen == .free {marks[i].points.append(p)}
        needsDisplay=true
    }
    func undo(){finishLabel();if !marks.isEmpty{marks.removeLast()};needsDisplay=true}
    override func draw(_ dirtyRect:NSRect){
        NSColor.clear.setFill();dirtyRect.fill(using:.copy)
        for mark in marks {
            let a=mark.start,b=mark.end
            let rect=NSRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))
            let path:NSBezierPath
            switch mark.pen {
            case .free:
                path=NSBezierPath();path.move(to:a)
                for p in mark.points {path.line(to:p)}
            case .box:path=NSBezierPath(roundedRect:rect,xRadius:6,yRadius:6)
            case .arrow:path=AnnotationInk.arrow(from:a,to:b)
            case .oval:path=NSBezierPath(ovalIn:rect)
            case .text:
                let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:16,weight:.medium),.foregroundColor:NSColor.black]
                let label=mark.label as NSString
                let bounds=label.boundingRect(with:NSSize(width:260,height:500),options:.usesLineFragmentOrigin,attributes:attrs)
                let textFrame=NSRect(x:a.x+8,y:a.y+6,width:ceil(bounds.width)+1,height:ceil(bounds.height)+1)
                NSColor(srgbRed:1,green:0.959,blue:0.776,alpha:1).setFill()
                NSBezierPath(roundedRect:textFrame.insetBy(dx:-8,dy:-6),xRadius:8,yRadius:8).fill()
                label.draw(in:textFrame,withAttributes:attrs)
                continue
            }
            AnnotationInk.stroke(path)
        }
    }
}

final class DesktopBoard:NSObject,NSWindowDelegate {
    private var bubble:NotePanel?,canvas:NotePanel?,bar:NotePanel?
    private var expiry:DispatchWorkItem?
    private let tools=Tools()
    private var initial:NSPoint?
    var closedByUser:(()->Void)?
    private func closeNote(){dismiss();closedByUser?()}
    var marker:Marker?
    var drawing:Bool {canvas != nil}
    func isReplyWindow(_ window:NSWindow?)->Bool {window != nil && window === bubble}
    var replyResigned:(()->Void)?
    func windowDidResignKey(_ notification:Notification){
        if isReplyWindow(notification.object as? NSWindow) {replyResigned?()}
    }
    func clear(){endDrawing();dismiss()}
    func dismiss(){marker?.clear();removeNote()}
    private func removeNote(){
        bubble?.delegate=nil;bubble?.orderOut(nil);bubble=nil
    }
    func windowDidMove(_ notification:Notification){
        guard let p=notification.object as? NotePanel,p===bubble else{return}
        marker?.connect(to:p.frame)
    }
    static func place(_ size:CGSize,near ref:CGRect,in area:CGRect,targets:[CGRect],launcher:CGRect)->CGRect? {
        let gap:CGFloat=targets.isEmpty ? 9:58
        let w=size.width,h=size.height
        let below=CGPoint(x:ref.midX-w/2,y:ref.minY-h-gap)
        let above=CGPoint(x:ref.midX-w/2,y:ref.maxY+gap)
        let right=CGPoint(x:ref.maxX+gap,y:ref.midY-h/2)
        let left=CGPoint(x:ref.minX-w-gap,y:ref.midY-h/2)
        let order=targets.isEmpty ? [below,above,right,left]:[right,left,below,above]
        for pt in order {
            let r=CGRect(x:max(area.minX,min(pt.x,area.maxX-w)),y:max(area.minY,min(pt.y,area.maxY-h)),width:w,height:h)
            if !r.intersects(launcher.insetBy(dx:-4,dy:-4)) &&
                !targets.contains(where:{$0.insetBy(dx:-28,dy:-28).intersects(r)}) {return r}
        }
        return nil
    }
    func show(_ text:String,near anchor:CGRect?,launcher:CGRect){
        guard !text.isEmpty else{dismiss();return}
        let prior=bubble?.frame
        let moved=prior != nil && prior?.origin != initial
        removeNote()
        if anchor==nil {marker?.clear()}
        let ref=anchor ?? launcher
        let center=moved && anchor==nil ? prior!.origin:NSPoint(x:ref.midX,y:ref.midY)
        guard let visible=(NSScreen.screens.first{$0.frame.contains(center)} ?? NSScreen.main)?.visibleFrame.insetBy(dx:6,dy:6) else{return}
        let metrics=(text as NSString).boundingRect(with:NSSize(width:264,height:10000),
            options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:NSFont.systemFont(ofSize:14,weight:.medium)])
        let height=ceil(metrics.height*1.25)+20
        let size=NSSize(width:ceil(min(264,max(30,metrics.width+4)))+33,height:min(height,200))
        let p=NotePanel(size)
        let placed=Self.place(size,near:ref,in:visible,targets:marker?.boxes ?? [],launcher:launcher)
            ?? Self.place(size,near:launcher,in:visible,targets:[],launcher:launcher)
        var origin=placed?.origin ?? visible.origin
        if moved,let prior,anchor==nil {
            origin.x=min(visible.maxX-size.width,max(visible.minX,prior.minX))
            origin.y=min(visible.maxY-size.height,max(visible.minY,prior.maxY-size.height))
        }
        p.setFrameOrigin(origin)
        if !moved || anchor != nil {initial=p.frame.origin}
        let host=NSHostingView(rootView:Bubble(text:text,scroll:height>200,draw:{[weak self] in self?.start()},close:{[weak self] in self?.closeNote()}))
        host.sizingOptions=[];host.frame=CGRect(origin:.zero,size:size)
        p.contentView=host;p.hasShadow=true;bubble=p;p.delegate=self
        marker?.connect(to:p.frame)
        p.orderFrontRegardless()
    }
    // An inert transparent window exists only while the user is explicitly
    // marking up the screen. No screenshots, global hooks or synthesized input.
    func start(){
        endDrawing()
        guard let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main else{return}
        let frame=screen.visibleFrame
        let p=NotePanel(frame.size)
        p.setFrame(frame,display:false);p.isMovableByWindowBackground=false;p.hasShadow=false
        p.backgroundColor=NSColor.black.withAlphaComponent(0.003)
        let view=CanvasView(frame:CGRect(origin:.zero,size:frame.size))
        view.tools=tools;p.contentView=view
        canvas=p;p.makeKeyAndOrderFront(nil);p.makeFirstResponder(view)
        let size=NSSize(width:318,height:48)
        let b=NotePanel(size)
        let host=NSHostingView(rootView:Palette(tools:tools,undo:{[weak view] in view?.undo()},done:{[weak self] in self?.endDrawing()}))
        host.sizingOptions=[];host.frame=CGRect(origin:.zero,size:size)
        b.contentView=host;b.setFrameOrigin(NSPoint(x:frame.midX-size.width/2,y:frame.maxY-100))
        b.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        bar=b;b.orderFrontRegardless()
        let timeout=DispatchWorkItem{[weak self] in self?.endDrawing()}
        expiry=timeout;DispatchQueue.main.asyncAfter(deadline:.now()+180,execute:timeout)
    }
    func endDrawing(){
        expiry?.cancel();expiry=nil
        bar?.orderOut(nil);canvas?.orderOut(nil);bar=nil;canvas=nil
    }
}
