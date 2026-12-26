import AppKit

// A live, disposable sample. The question contains neither the random code
// nor any screen coordinates. No other process's windows enter this test.
final class WindowProbe {
    private var window:NSWindow?
    private(set) var code=""
    func close(){window?.orderOut(nil);window=nil;code=""}
    func open()->NSWindow {
        close()
        code=String(Int.random(in:10000...99999))
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:620,height:384),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false
        win.title="桐木 · 标注自检"
        win.backgroundColor = .white
        func row(_ value:String,y:CGFloat,bold:Bool=false){
            let label=NSTextField(labelWithString:value)
            label.font = .systemFont(ofSize:bold ? 26:22,weight:bold ? .semibold:.regular)
            label.textColor = .black
            label.frame=NSRect(x:48,y:y,width:536,height:36)
            win.contentView?.addSubview(label)
        }
        row("例会纪要",y:304,bold:true)
        row("会议编号："+code,y:234)
        row("会议议题：确认下周安排",y:178)
        row("负责人：",y:122)
        row("截止日期：",y:66)
        win.level = .floating
        win.center();win.orderFrontRegardless();win.displayIfNeeded()
        window=win
        DispatchQueue.main.asyncAfter(deadline:.now()+36){[weak self,weak win] in
            if let win,self?.window===win {self?.close()}
        }
        return win
    }
}
