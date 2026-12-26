import SwiftUI
import AppKit
private let green=Color(red:0.05,green:0.46,blue:0.35)

extension Assistant {
    var miniSize:NSSize {
        if compact {return listening ? NSSize(width:92,height:70):NSSize(width:38,height:38)}
        let detailHeight:CGFloat = item == nil ? 0 : (details ? 150:35)
        return NSSize(width:240,height:36 + detailHeight + (notice.isEmpty ? 0:28))
    }
    func dismissResult(){endFollow();clearChat();reset();input=""}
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
    var suggestion:Bool
    var body:some View {
        Image(nsImage:Brand.logo).resizable().interpolation(.high).scaledToFit()
            .frame(width:25,height:25)
            .frame(width:38,height:38)
            .background(.white,in:RoundedRectangle(cornerRadius:11,style:.continuous))
            .overlay(alignment:.bottomTrailing){
                if active {
                    Image(systemName:suggestion ? "exclamationmark" : "eye.fill").font(.system(size:9,weight:.bold))
                        .foregroundStyle(.white).frame(width:13,height:13).background(green,in:Circle())
                }
            }
            .contentShape(RoundedRectangle(cornerRadius:11,style:.continuous))
    }
}
struct Mini:View {
    @ObservedObject var model:Assistant
    var showMenu:()->Void
    @FocusState private var focus:Bool
    private let mint=green
    private var hasText:Bool{!model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    private var menu:some View {
        Button(action:showMenu){
            Image(systemName:model.observing ? "eye.fill":"ellipsis")
                .frame(width:24,height:28).contentShape(Rectangle())
        }.foregroundStyle(model.observing ? green:Color.black).font(.system(size:14,weight:.bold))
         .accessibilityLabel("技能菜单").help("技能、截图与窗口检查")
    }
    private var voiceButton:some View {
        Button{
            if model.listening || !hasText {model.dictate()}else{model.send()}
        }label:{
            ZStack {
                Circle().fill(model.listening ? green:Color.black)
                if model.listening {RoundedRectangle(cornerRadius:2).fill(.white).frame(width:9,height:9)}
                else{Image(systemName:hasText ? "arrow.up":"mic.fill").font(.system(size:13,weight:.semibold)).foregroundStyle(.white)}
            }.frame(width:model.compact ? 18:24,height:model.compact ? 18:24).contentShape(Circle())
        }.accessibilityLabel(model.listening ? "结束语音对话":(hasText ? "发送":"连续语音对话"))
    }
    private var idle:some View {
        VStack(spacing:4){
            Button{model.expand?()}label:{Launcher(active:model.observing,suggestion:model.item != nil)}
                .accessibilityLabel(model.observing ? (model.item == nil ? "跟随中，右键可停止":"有检查提示，点击查看"):"打开桐木")
                .help(model.observing ? (model.item == nil ? "正在跟随所选窗口，右键可停止":"有检查提示，点击查看"):"打开桐木")
            if model.listening {
                HStack(spacing:6){
                    Text(model.recording ? "在听":"准备中").font(.system(size:12,weight:.medium))
                    voiceButton
                }.padding(.leading,10).padding(.trailing,5).frame(height:28)
                .background(.white.opacity(0.95),in:Capsule())
            }
        }
    }
    private var entry:some View {
        HStack(spacing:8){
            if model.listening {
                if model.recording {
                    HStack(alignment:.center,spacing:2){
                        ForEach(0..<5,id:\.self){i in
                            Capsule().fill(i<model.inputLevel ? green:green.opacity(0.25))
                                .frame(width:2.5,height:i<model.inputLevel ? CGFloat(15-abs(i-2)*4):4)
                        }
                    }.accessibilityLabel("麦克风音量 \(model.inputLevel) / 5")
                }
            }
            let hint=model.working ? "正在回答，仍可输入…" : model.listening ? (model.transcript.isEmpty ? model.voiceStatus:model.transcript) : "说话或输入"
            TextField("",text:Binding(get:{model.input},set:{model.editText($0)}),
                      prompt:Text(hint).foregroundColor(model.listening ? green:.black.opacity(0.5)))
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
            if model.working {
                Button{model.cancelReply()}label:{
                    Image(systemName:"stop.circle").font(.system(size:17)).frame(width:22,height:28)
                }.accessibilityLabel("停止回答").help("停止回答，也可以按 Esc")
            }else{menu}
            voiceButton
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
                    ScrollView{Text([s.instruction,model.note].filter{!$0.isEmpty}.joined(separator:" ")).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).font(.system(size:12))}
                    HStack{
                        if !s.files.isEmpty{Button("附件"){NSWorkspace.shared.activateFileViewerSelecting(s.files.map{URL(fileURLWithPath:$0)})}}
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
                Button{model.tapNotice()}label:{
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
                if n.object is FloatPanel && !model.compact && !model.listening {focus=true}
            }
    }
}
private struct StepDrag {
    let id:UUID
    let y:CGFloat
    let offset:CGFloat
}
struct LibraryView:View {
    @GestureState private var drag:StepDrag?
    private func slot(_ y:CGFloat)->Int{
        draft.steps.firstIndex{(model.stepRects[$0.id]?.midY ?? .infinity) > y} ?? draft.steps.count
    }
    private var targetGap:Int?{drag.map{slot($0.y)}}
    private func reorder(_ id:UUID)->some Gesture {
        DragGesture(minimumDistance:3,coordinateSpace:.named("workflow"))
            .updating($drag){ value,state,_ in
                state=StepDrag(id:id,y:value.location.y,offset:value.translation.height)
            }.onEnded{value in
                guard value.location.x >= -12,value.location.x <= (model.stepRects[id]?.maxX ?? 0)+12 else{return}
                let gap=slot(value.location.y)
                withAnimation(.easeOut(duration:0.14)){draft.reposition(id,atGap:gap)}
            }
    }
    private func separator(after id:UUID,index:Int,proxy:ScrollViewProxy)->some View{
        let hover=model.hoverGap==id && drag==nil
        let active=targetGap==index+1
        return Button{
            guard let added=draft.insertStep(after:id) else{return}
            model.hoverGap=nil;model.openStep=added
            DispatchQueue.main.async{proxy.scrollTo(added)}
        }label:{
            Image(systemName:hover ? "plus.circle.fill":"arrow.down")
                .font(.system(size:hover ? 20:17,weight:.medium))
                .foregroundStyle(hover || active ? green:Color.secondary)
                .frame(width:54,height:36).contentShape(Rectangle())
        }.buttonStyle(.plain)
         .onHover{on in
             if on {model.hoverGap=id}else if model.hoverGap==id {model.hoverGap=nil}
         }
         .accessibilityLabel("在步骤 \(index+1) 后插入步骤").help("点击在这里插入一步")
    }
    @ObservedObject var model:Assistant
    @Binding var draft:Skill
    @Binding var msg:String
    @Binding var dirty:Bool
    private var existing:Skill? {model.skills.first{$0.id==draft.id}}
    private var ready:Bool {!draft.prepared().steps.isEmpty && !draft.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    func choose(_ s:Skill){
        guard s.id != draft.id else{return}
        if dirty{
            let prompt=NSAlert();prompt.messageText="放弃未保存的改动？"
            prompt.addButton(withTitle:"取消");prompt.addButton(withTitle:"放弃改动")
            if prompt.runModal() != .alertSecondButtonReturn{return}
        }
        model.openStep=nil;model.hoverGap=nil;draft=s;dirty=false;msg=""
        StepClipboard.shared.clean()
    }
    func save(){
        let candidate=draft.prepared()
        guard ready,!model.savingSkill else{return}
        guard !model.skills.contains(where:{$0.name==candidate.name && $0.id != candidate.id}) else{msg="技能名已存在";return}
        let previous=existing
        model.savingSkill=true;msg="正在保存…"
        Task {
            do {
                let saved=try await Task.detached(priority:.userInitiated){
                    let support=try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                    return try candidate.importingFiles(previous:previous,root:support.appendingPathComponent("桐木/Attachments"))
                }.value
                model.save(saved);model.openStep=nil;draft=saved;dirty=false;msg="已保存";StepClipboard.shared.clean()
            }catch{msg="附件未保存，请重新选择"}
            model.savingSkill=false
        }
    }
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Text("技能库").font(.system(size:15,weight:.semibold))
                Spacer()
                Button{choose(.fresh(model.skills))}label:{
                    Image(systemName:"plus").frame(width:24,height:24)
                }.buttonStyle(.plain).help("新建技能").accessibilityLabel("新建技能")
            }.padding(.horizontal,7)
            ScrollView {
                VStack(spacing:4){
                    ForEach(model.skills){s in row(s)}
                    if existing==nil {row(draft)}
                }
            }
        }.padding(.horizontal,12).padding(.top,19).frame(width:188)
         .background(Color(nsColor:.windowBackgroundColor))
    }
    private func row(_ s:Skill)->some View{
        let selected=draft.id==s.id
        return Button{choose(s)}label:{
            HStack(spacing:9){
                Image(systemName:"square.stack").foregroundStyle(selected ? green:Color.secondary)
                Text(selected ? (draft.name.isEmpty ? "未命名技能":draft.name):s.name)
                    .lineLimit(1).fontWeight(selected ? .medium:.regular)
                Spacer(minLength:0)
            }.padding(.horizontal,10).frame(height:36).contentShape(Rectangle())
             .background(selected ? green.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain)
    }
    private var header:some View {
        HStack(spacing:12){
            TextField("技能名称",text:$draft.name).textFieldStyle(.plain)
                .font(.system(size:19,weight:.semibold)).accessibilityLabel("技能名称")
            Text(msg).font(.caption).foregroundStyle(.secondary).fixedSize()
            Button("试运行"){model.start(draft.prepared())}.disabled(!ready)
            Button("保存"){save()}.buttonStyle(.borderedProminent).tint(green)
                .keyboardShortcut("s").disabled(!ready)
        }.padding(.horizontal,24).frame(height:62)
    }
    private func move(_ id:UUID,_ offset:Int){
        guard let i=draft.steps.firstIndex(where:{$0.id==id}), draft.steps.indices.contains(i+offset) else{return}
        draft.steps.swapAt(i,i+offset)
    }
    var body:some View{
        HStack(spacing:0){
            sidebar
            Divider()
            VStack(spacing:0){
                header
                Divider()
                ScrollViewReader{proxy in
                    ScrollView{
                        VStack(spacing:0){
                            Capsule().fill(targetGap==0 ? green:Color.clear).frame(height:2).padding(.bottom,4)
                            ForEach($draft.steps){$step in
                                let id=step.id
                                let index=draft.steps.firstIndex(where:{$0.id==id}) ?? 0
                                StepEditor(step:$step,index:index,count:draft.steps.count,expanded:model.openStep==id,onError:{msg="粘贴失败，请选择本机文件"},toggle:{
                                    model.openStep=model.openStep==id ? nil:id
                                    if model.openStep==id {DispatchQueue.main.async{proxy.scrollTo(id)}}
                                },grip:AnyGesture(reorder(id).map{_ in ()}),move:{move(id,$0)},remove:{
                                    if draft.steps.count>1 {model.openStep=nil;draft.steps.removeAll{$0.id==id}}
                                })
                                .shadow(color:.black.opacity(drag?.id==id ? 0.15:0),radius:8,y:4)
                                .opacity(drag?.id==id ? 0.85:1)
                                .offset(y:drag?.id==id ? (drag?.offset ?? 0):0)
                                .zIndex(drag?.id==id ? 2:0)
                                .id(id)
                                .onGeometryChange(for:CGRect.self){$0.frame(in:.named("workflow"))}action:{rect in
                                    model.stepRects[id]=rect
                                }
                                .onDisappear{model.stepRects.removeValue(forKey:id)}
                                if index+1<draft.steps.count {separator(after:id,index:index,proxy:proxy)}
                            }
                            Capsule().fill(targetGap==draft.steps.count ? green:Color.clear).frame(height:2).padding(.vertical,5)
                            Button{
                                let s=Step()
                                draft.steps.append(s);model.openStep=s.id
                                DispatchQueue.main.async{proxy.scrollTo(s.id,anchor:.bottom)}
                            }label:{
                                Label("添加步骤",systemImage:"plus.circle").frame(maxWidth:.infinity).frame(height:32)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).foregroundStyle(green)
                        }.coordinateSpace(name:"workflow").padding(.horizontal,24).padding(.vertical,12)
                    }.id(draft.id)
                }
            }.background(Color(nsColor:.textBackgroundColor))
        }.frame(minWidth:700,minHeight:490).disabled(model.savingSkill)
        .onAppear{if draft.name.isEmpty && !dirty {draft=model.skills.first ?? .fresh([])}}
        .onChange(of:draft){_,_ in
            dirty=existing.map{$0 != draft} ?? (draft.steps.contains{!$0.isBlank} || draft.name != Skill.fresh(model.skills).name)
            if dirty {msg=""}
        }
    }
}

struct StepEditor:View {
    @Binding var step:Step
    let index:Int,count:Int
    let expanded:Bool
    let onError:()->Void
    let toggle:()->Void
    let grip:AnyGesture<Void>
    let move:(Int)->Void
    let remove:()->Void
    private var number:String {String(format:"步骤 %02d",index+1)}
    private func pickFiles(){
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true;panel.canChooseDirectories=false
        panel.prompt="添加附件"
        if panel.runModal() == .OK {step.attach(panel.urls)}
    }
    private var handle:some View {
        VStack(spacing:2.5){
            ForEach(0..<3,id:\.self){_ in
                HStack(spacing:2.5){
                    Circle().frame(width:2.5,height:2.5)
                    Circle().frame(width:2.5,height:2.5)
                }
            }
        }.foregroundStyle(.secondary).frame(width:24,height:36)
         .contentShape(Rectangle()).gesture(grip).help("拖动调整顺序")
    }
    private var numberButton:some View{
        Button(action:toggle){
            Text(number).font(.system(size:12,weight:.semibold).monospacedDigit())
                .foregroundStyle(green).padding(.vertical,5).padding(.horizontal,9)
                .background(green.opacity(0.09),in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain).accessibilityLabel(number+(expanded ? " 收起":" 编辑"))
    }
    private var editor:some View {
        StepText(label:number+"内容",text:$step.instruction,expanded:expanded,
                 activate:{if !expanded {toggle()}},attach:{step.attach($0)},error:onError)
            .frame(maxWidth:.infinity,alignment:.leading)
            .overlay(alignment:.topLeading){
                if step.instruction.isEmpty {
                    Text(step.files.isEmpty ? "这一步要做什么？":"查看附件")
                        .font(.system(size:15)).foregroundStyle(.tertiary)
                        .padding(.top,5).allowsHitTesting(false)
                }
            }.clipped()
    }
    private var options:some View {
        Menu{
            Button("上移"){move(-1)}.disabled(index==0)
            Button("下移"){move(1)}.disabled(index==count-1)
            Divider()
            Button("删除步骤",role:.destructive,action:remove).disabled(count==1)
        }label:{Image(systemName:"ellipsis").frame(width:22,height:16)}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(number+"更多操作")
    }
    private var materials:some View{
        VStack(alignment:.leading,spacing:7){
            ForEach(step.files,id:\.self){path in
                HStack(spacing:7){
                    Image(nsImage:NSWorkspace.shared.icon(forFile:path)).resizable().frame(width:17,height:17)
                    Text(URL(fileURLWithPath:path).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Button{step.files.removeAll{$0==path}}label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("移除附件").accessibilityLabel("移除附件")
                }.font(.callout).padding(.horizontal,9).padding(.vertical,5)
                 .background(.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
            }
            HStack(spacing:10){
                Button(action:pickFiles){Label("添加附件",systemImage:"paperclip")}
                    .buttonStyle(.plain).foregroundStyle(green).help("一次可选多个文件")
                Text("也可粘贴或拖入文件和截图").foregroundStyle(.secondary)
            }.font(.caption).padding(.top,3)
        }.padding(.bottom,7)
    }
    var body:some View{
        HStack(alignment:.top,spacing:8){
            handle
            numberButton.padding(.top,5)
            VStack(alignment:.leading,spacing:6){
                editor
                if expanded {materials}
            }.padding(.top,3)
            if expanded {options.padding(.top,8)}
            else if !step.files.isEmpty {
                Label(String(step.files.count),systemImage:"paperclip")
                    .font(.caption).foregroundStyle(.secondary).padding(.top,10)
            }
        }.padding(.leading,8).padding(.trailing,14).padding(.vertical,10)
         .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:12))
         .overlay(RoundedRectangle(cornerRadius:12).stroke(expanded ? green.opacity(0.55):Color.primary.opacity(0.13),lineWidth:1).allowsHitTesting(false))
         .background{Color.clear.contentShape(Rectangle()).onTapGesture{if !expanded {toggle()}}}
         .dropDestination(for:URL.self){urls,_ in
            let files=urls.filter(\.isFileURL)
            guard !files.isEmpty else{return false}
            if !expanded {toggle()}
            step.attach(files)
            return true
         }
    }
}
