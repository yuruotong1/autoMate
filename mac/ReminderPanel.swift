import AppKit
import SwiftUI

// Passive, temporary reminders. No notification permission or network access.
// An unacknowledged item also stays in the workspace and menu bar.
final class ReminderPanel {
    private var panel:NSPanel?
    private var dismissal:DispatchWorkItem?
    func hide(){
        dismissal?.cancel();dismissal=nil
        panel?.orderOut(nil);panel=nil
    }
    func present(_ task:WorkTodo?,early:Bool,count:Int,open:@escaping ()->Void,delay:@escaping ()->Void){
        hide()
        guard let task,let screen=NSScreen.main?.visibleFrame else{return}
        let frame=CGRect(x:screen.maxX-346,y:screen.maxY-128,width:330,height:112)
        let win=NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        win.isOpaque=false;win.backgroundColor = .clear;win.level = .floating;win.hidesOnDeactivate=false
        win.collectionBehavior=[.transient,.ignoresCycle,.fullScreenAuxiliary]
        win.contentView=NSHostingView(rootView:TaskReminder(task:task,early:early,count:count,
            open:{[weak self] in self?.hide();open()},
            delay:{[weak self] in self?.hide();delay()},
            dismiss:{[weak self] in self?.hide()}))
        panel=win;win.orderFrontRegardless()
        let job=DispatchWorkItem{[weak self] in self?.hide()}
        dismissal=job;DispatchQueue.main.asyncAfter(deadline:.now()+14,execute:job)
    }
}

private struct TaskReminder:View {
    let task:WorkTodo,early:Bool,count:Int
    let open:()->Void,delay:()->Void,dismiss:()->Void
    var body:some View{
        VStack(alignment:.leading,spacing:9){
            HStack{
                Label(early ? "桐木 · 即将到期":"桐木 · 已到期",systemImage:"bell.fill").foregroundStyle(.teal)
                if let due=task.due {Text(due,format:.dateTime.month().day().hour().minute()).foregroundStyle(.secondary)}
                Spacer()
                Button(action:dismiss){Image(systemName:"xmark")}.buttonStyle(.plain).accessibilityLabel("关闭提示")
            }.font(.caption)
            Text(task.title).lineLimit(1).font(.system(size:15,weight:.semibold))
            HStack{
                Button(count>1 ? "查看全部 \(count) 项":"查看待办",action:open)
                Spacer()
                Button(early ? "到期再提醒":"一小时后提醒",action:delay)
            }.controlSize(.small)
        }.padding(16).frame(width:330,height:112)
          .background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
    }
}
