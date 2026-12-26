import SwiftUI
import AppKit
private let green=Color(red:0.05,green:0.46,blue:0.35)

extension Assistant {
    var miniSize:NSSize {
        if compact {return listening ? NSSize(width:92,height:70):NSSize(width:38,height:38)}
        let detailHeight:CGFloat = item == nil ? 0 : (details ? 150:35)
        return NSSize(width:240,height:36 + detailHeight + (notice.isEmpty ? 0:28))
    }
    func dismissResult(){reset();input=""}
}

// Original autoMate artwork, shared with the application and menu bar.
enum Brand {
    static let logo:NSImage = {
        guard let url=Bundle.main.url(forResource:"logo",withExtension:"png"),
              let image=NSImage(contentsOf:url) else{return NSImage(size:NSSize(width:1,height:1))}
        return image
    }()
    static let tray:NSImage = {
        let image=logo.copy() as! NSImage
        image.size=NSSize(width:17,height:17)
        image.isTemplate=true
        image.accessibilityDescription="桐木"
        return image
    }()
}
private struct Launcher:View {
    var active:Bool
    var body:some View {
        Image(nsImage:Brand.logo).resizable().interpolation(.high).scaledToFit()
            .frame(width:25,height:25)
            .frame(width:38,height:38)
            .background(.white,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            .overlay(alignment:.bottomTrailing){
                if active {
                    Image(systemName:"eye.fill").font(.system(size:9))
                        .foregroundStyle(.white).frame(width:15,height:15).background(green,in:Circle())
                }
            }
            .contentShape(RoundedRectangle(cornerRadius:11,style:.continuous))
    }
}
struct Mini:View {
    @ObservedObject var model:Assistant
    var edit:()->Void
    @FocusState private var focus:Bool
    private let mint=green
    private var hasText:Bool{!model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    @ViewBuilder private var actions:some View {
        Button("编辑技能…",action:edit)
        ForEach(model.skills){s in Button(s.name){model.start(s)}}
        Divider()
        Button("粘贴截图"){model.expand?();model.pastePicture()}
        Button(model.observing ? "停止观察":"选择窗口并持续观察…"){model.toggleWatch()}
        Button(model.listening ? "停止听写":"语音输入"){model.dictate()}
        if hasText || model.item != nil || !model.notice.isEmpty || model.working {
            Button("清空对话"){model.stopVoice();model.dismissResult()}
        }
        if !model.compact {Button("收起  Esc"){model.fold?()}}
    }
    private var menu:some View {
        Menu{actions}label:{
            Image(systemName:model.observing ? "eye.fill":"ellipsis")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width:22,height:26)
        .foregroundStyle(model.observing ? green:Color.black).font(.system(size:14,weight:.bold))
        .accessibilityLabel("技能菜单").help("技能、截图与窗口观察  ⌘ ,")
    }
    private var voiceButton:some View {
        Button{
            if model.listening || !hasText {model.dictate()}else{model.send()}
        }label:{
            ZStack {
                Circle().fill(.black)
                if model.listening {RoundedRectangle(cornerRadius:2).fill(.white).frame(width:9,height:9)}
                else{Image(systemName:hasText ? "arrow.up":"mic.fill").font(.system(size:13,weight:.semibold)).foregroundStyle(.white)}
            }.frame(width:model.compact ? 18:24,height:model.compact ? 18:24).contentShape(Circle())
        }.accessibilityLabel(model.listening ? "停止听写":(hasText ? "发送":"语音输入"))
    }
    private var idle:some View {
        VStack(spacing:4){
            Button{model.expand?()}label:{Launcher(active:model.observing)}
                .accessibilityLabel("打开桐木").contextMenu{actions}
            if model.listening {
                HStack(spacing:6){
                    Text(model.recording ? "听写中":"准备中").font(.system(size:12,weight:.medium))
                    voiceButton
                }.padding(.leading,10).padding(.trailing,5).frame(height:28)
                .background(.white.opacity(0.95),in:Capsule())
            }
        }
    }
    private var entry:some View {
        HStack(spacing:8){
            TextField("",text:Binding(get:{model.input},set:{model.editText($0)}),
                      prompt:Text(model.listening ? (model.recording ? "正在听写…":"准备中…"):"说话或输入")
                        .foregroundColor(.black.opacity(0.5)))
                .accessibilityLabel("输入任务").font(.system(size:14,weight:.medium))
                .textFieldStyle(.plain).focusEffectDisabled().focused($focus)
                .lineLimit(1).onSubmit{model.send()}
                .onAppear{
                    DispatchQueue.main.async{
                        guard !model.compact else{return}
                        focus=true
                    }
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.08){
                        guard !model.compact,let panel=NSApp.keyWindow as? FloatPanel,
                              let editor=panel.firstResponder as? NSTextView,
                              editor.selectedRange().length==editor.string.utf16.count else{return}
                        editor.setSelectedRange(NSRange(location:editor.string.utf16.count,length:0))
                    }
                }
            menu
            if model.working {ProgressView().controlSize(.small).frame(width:24)}else{voiceButton}
        }.padding(.leading,14).padding(.trailing,6).frame(height:36)
    }
    private func result(_ s:Step,_ f:Skill)->some View{
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:5){
                Button{model.details.toggle()}label:{
                    HStack(spacing:5){
                        Text("\(model.step+1)/\(f.steps.count)").font(.system(size:10,weight:.semibold).monospacedDigit()).foregroundStyle(mint)
                        Text(model.issue.isEmpty ? s.name:"核对"+model.issue).font(.system(size:12,weight:.medium)).lineLimit(1)
                        Image(systemName:model.details ? "chevron.up":"chevron.down").font(.system(size:9)).foregroundStyle(.secondary)
                    }
                }.help("查看步骤说明")
                Spacer(minLength:2)
                Button(model.step+1==f.steps.count ? "完成":"下一步"){
                    if model.step+1==f.steps.count {model.dismissResult();model.fold?()}else{model.next()}
                }.font(.system(size:11,weight:.semibold)).foregroundStyle(mint)
            }.frame(height:32)
            if model.details {
                VStack(alignment:.leading,spacing:5){
                    Text(f.name).font(.caption).foregroundStyle(mint).lineLimit(1)
                    ScrollView{Text([s.desc,model.note].filter{!$0.isEmpty}.joined(separator:" ")).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).font(.system(size:12))}
                    HStack{
                        if !s.attachment.isEmpty{Button("附件"){NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:s.attachment)])}}
                        if !s.action.isEmpty{Button("Quicker"){model.quicker()}}
                        Spacer()
                        Button("清空"){model.dismissResult()}
                    }.font(.caption).foregroundStyle(mint)
                }.padding(.bottom,10).frame(height:115)
            }
        }.padding(.horizontal,13).padding(.bottom,3)
    }
    @ViewBuilder private var expanded:some View {
        VStack(spacing:0){
            entry
            if let s=model.item,let f=model.current {result(s,f)}
            if !model.notice.isEmpty {
                Button{model.notice=""}label:{
                    Text(model.notice).font(.system(size:11)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal,10).padding(.bottom,6)
                }.frame(height:28).help(model.notice)
            }
        }.frame(width:240)
        .background(.ultraThinMaterial)
        .background(.white.opacity(0.94))
        .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
    }
    var body:some View {
        Group{if model.compact {idle}else{expanded}}
            .frame(width:model.miniSize.width,height:model.miniSize.height)
            .buttonStyle(.plain).tint(mint).environment(\.colorScheme,.light)
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)){n in
                if n.object is FloatPanel && !model.compact {focus=true}
            }
    }
}
struct LibraryView:View {
    @ObservedObject var model:Assistant
    @Binding var draft:Skill
    @Binding var msg:String
    @Binding var dirty:Bool
    func choose(_ s:Skill){
        if dirty{
            let prompt=NSAlert();prompt.messageText="放弃未保存的改动？"
            prompt.addButton(withTitle:"取消");prompt.addButton(withTitle:"放弃改动")
            if prompt.runModal() != .alertSecondButtonReturn{return}
        }
        draft=s;dirty=false;msg=""
    }
    func save(){
        let name=draft.name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,!model.skills.contains(where:{$0.name==name&&$0.id != draft.id}),
              draft.steps.allSatisfy({!$0.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}) else{msg="检查名称和步骤名，技能不能重名";return}
        draft.name=name
        if draft.keys.trimmingCharacters(in:.whitespaces).isEmpty{draft.keys=name}
        model.save(draft);dirty=false;msg="已保存在本机"
    }
    var body:some View{
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:13){
                HStack{Text("技能库").font(.headline);Spacer();Button{choose(Skill())}label:{Image(systemName:"plus")}.help("新建技能")}
                ScrollView{
                    ForEach(model.skills){s in
                        Button{choose(s)}label:{HStack{Image(systemName:"square.stack");Text(s.name).lineLimit(1);Spacer()}.padding(9).background(draft.id==s.id ? green.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain)
                    }
                }
                Text("⌥ 空格   呼出助手\n⌘ ,        打开技能库").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(width:192).background(.quaternary.opacity(0.45))
            Divider()
            VStack(spacing:0){
                HStack{
                    TextField("技能名",text:$draft.name).textFieldStyle(.plain).font(.title2.bold())
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                    Button("试运行"){model.start(draft)}.disabled(draft.name.isEmpty)
                    Button("保存"){save()}.buttonStyle(.borderedProminent).tint(green).keyboardShortcut("s")
                }.padding(18)
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:12){
                        TextField("匹配词，用逗号隔开",text:$draft.keys)
                        ForEach(draft.steps.indices,id:\.self){i in
                            StepEditor(step:$draft.steps[i],index:i,count:draft.steps.count,move:{d in draft.steps.swapAt(i,i+d)},remove:{draft.steps.remove(at:i)})
                            Button{draft.steps.insert(Step(),at:i+1)}label:{Label(i==draft.steps.count-1 ? "添加步骤":"插入步骤",systemImage:"plus.circle")}.buttonStyle(.plain).foregroundStyle(green).frame(maxWidth:.infinity)
                        }
                    }.padding(18)
                }
            }
        }.frame(minWidth:760,minHeight:520)
        .onAppear{if let f=model.skills.first{draft=f}}
        .onChange(of:draft){_,_ in
            dirty=draft != (model.skills.first{$0.id==draft.id} ?? draft)
            if !model.skills.contains(where:{$0.id==draft.id}) && !draft.name.isEmpty {dirty=true}
        }
    }
}

struct StepEditor:View {
    @Binding var step:Step
    let index:Int,count:Int
    let move:(Int)->Void
    let remove:()->Void
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            HStack{
                Text(String(format:"%02d",index+1)).font(.headline.monospacedDigit()).foregroundStyle(green)
                TextField("步骤名",text:$step.name).textFieldStyle(.plain).font(.headline)
                Button{move(-1)}label:{Image(systemName:"arrow.up")}.disabled(index==0)
                Button{move(1)}label:{Image(systemName:"arrow.down")}.disabled(index+1>=count)
                Button(action:remove){Image(systemName:"trash")}.disabled(count<2)
            }
            TextField("描述这一步怎么做",text:$step.desc,axis:.vertical).lineLimit(2...5)
            HStack{
                Button{
                    let p=NSOpenPanel();p.allowsMultipleSelection=false
                    if p.runModal() == .OK { step.attachment=p.url?.path ?? "" }
                }label:{Label(step.attachment.isEmpty ? "关联附件":URL(fileURLWithPath:step.attachment).lastPathComponent,systemImage:"paperclip").lineLimit(1)}
                if !step.attachment.isEmpty{Button("移除"){step.attachment=""}}
                Spacer()
                Picker("标准",selection:$step.guide){
                    Text("无").tag("");Text("测试证据").tag("evidence");Text("会议待办").tag("meeting")
                }.frame(width:164)
            }
            DisclosureGroup("检查字段与 Quicker 动作"){
                TextField("必填字段，用逗号隔开",text:$step.fields)
                TextField("Quicker 动作 ID 或名称（需本机支持）",text:$step.action)
            }.font(.callout)
        }.padding(16).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).stroke(.primary.opacity(0.15)))
    }
}
