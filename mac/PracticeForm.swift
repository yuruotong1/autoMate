import AppKit

// A self-contained example. Only edits made by the user change the fields.
// Reading local view state lets the first lesson work without screen access.
final class PracticeForm:NSObject,NSWindowDelegate,NSTextFieldDelegate {
    static let name="练习 · 填写检测申请"
    static var skill:Skill {
        Skill(name:name,steps:[
            Step(name:"选择「非标方法」",desc:"在练习表单中勾选红圈内的选项。"),
            Step(name:"填写「方法编号」",desc:"在红圈内输入 FG-017，桐木会自动提示下一步。"),
            Step(name:"填写「方法名称」",desc:"在红圈内输入「兼容性测试」，完成这次练习。")
        ])
    }
    private final class Ring:NSView {
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        override func draw(_ dirtyRect:NSRect){
            AnnotationInk.stroke(NSBezierPath(roundedRect:bounds.insetBy(dx:3,dy:3),xRadius:11,yRadius:11))
        }
    }
    private let window=NSWindow(contentRect:NSRect(x:0,y:0,width:500,height:324),
        styleMask:[.titled,.closable],backing:.buffered,defer:false)
    private let option=NSButton(checkboxWithTitle:"非标方法",target:nil,action:nil)
    private let code=NSTextField(),method=NSTextField()
    private let ring=Ring()
    private let status=NSTextField(labelWithString:"")
    private var onClose:(()->Void)?
    var edited:(()->Void)?
    func open(onClose:@escaping()->Void){
        self.onClose=onClose
        window.delegate=self;window.title="桐木 · 本地练习";window.isReleasedWhenClosed=false
        let base=window.contentView!
        func add(_ view:NSView,_ x:CGFloat,_ top:CGFloat,_ width:CGFloat,_ height:CGFloat){
            view.frame=NSRect(x:x,y:324-top-height,width:width,height:height)
            base.addSubview(view)
        }
        func label(_ name:String,_ y:CGFloat){
            let v=NSTextField(labelWithString:name);v.textColor = .secondaryLabelColor
            add(v,32,y,94,22)
        }
        let title=NSTextField(labelWithString:"样品检测申请")
        title.font = .systemFont(ofSize:22,weight:.semibold)
        add(title,32,23,420,32)
        let info=NSTextField(labelWithString:"跟着红圈填写，桐木会逐步提示。这张练习表单不会保存或提交。")
        info.textColor = .secondaryLabelColor;info.font = .systemFont(ofSize:12)
        add(info,32,62,440,22)
        option.target=self;option.action=#selector(didCheck)
        label("方法类型",108);add(option,130,104,94,26)
        for (i,field) in [code,method].enumerated(){
            let y=CGFloat(154+i*53),name=i==0 ? "方法编号":"方法名称"
            label(name,y+6);field.placeholderString=name;field.setAccessibilityLabel(name)
            field.bezelStyle = .roundedBezel;field.font = .systemFont(ofSize:15)
            field.delegate=self
            add(field,130,y,338,32)
        }
        let line=NSBox();line.boxType = .separator
        add(line,32,264,436,1)
        status.textColor = .secondaryLabelColor;status.font = .systemFont(ofSize:13)
        add(status,32,282,440,24)
        base.addSubview(ring)
        window.center()
        if let area=window.screen?.visibleFrame {
            window.setFrameOrigin(NSPoint(x:window.frame.minX,y:max(area.minY+8,min(window.frame.minY,area.maxY-window.frame.height-227))))
        }
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil);window.makeFirstResponder(nil)
    }
    func show(_ index:Int){
        let control:[NSView]=[option,code,method]
        ring.frame=control[index].frame.insetBy(dx:-8,dy:-6)
        ring.needsDisplay=true;ring.isHidden=false
        status.stringValue=Self.skill.steps[index].desc
    }
    func hide(_ message:String=""){
        ring.isHidden=true;status.stringValue=message
    }
    var progress:Int {
        guard option.state == .on else{return 0}
        guard code.stringValue.trimmingCharacters(in:.whitespaces).uppercased()=="FG-017" else{return 1}
        return method.stringValue.trimmingCharacters(in:.whitespaces)=="兼容性测试" ? 3:2
    }
    @objc private func didCheck(){edited?()}
    func controlTextDidChange(_ notification:Notification){
        if (window.firstResponder as? NSTextView)?.hasMarkedText() != true {edited?()}
    }
    func controlTextDidEndEditing(_ notification:Notification){edited?()}
    func windowWillClose(_ notification:Notification){onClose?()}
    func close(){onClose=nil;edited=nil;window.orderOut(nil)}
}
