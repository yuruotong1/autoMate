import SwiftUI
import AppKit
private let green=Color(red:0.05,green:0.46,blue:0.35)

extension Assistant {
    static let iconSize=NSSize(width:26,height:26)
    var miniSize:NSSize {
        if compact {return Self.iconSize}
        #if SKYCUA_DIRECT
        let detailHeight:CGFloat = working ? 22 : (setup == nil ? 0:131)
        #else
        if run != nil {return RunPanel.size}
        let detailHeight:CGFloat = item == nil ? 0:35
        #endif
        return NSSize(width:240,height:36 + detailHeight + (notice.isEmpty ? 0:28))
    }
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
    let badge:String?
    var body:some View {
        Image(nsImage:Brand.logo).resizable().interpolation(.high).scaledToFit()
            .frame(width:18,height:18)
            .frame(width:Assistant.iconSize.width,height:Assistant.iconSize.height)
            .background(.white,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .overlay(alignment:.bottomTrailing){
                if let badge {
                    Image(systemName:badge).font(.system(size:8,weight:.bold))
                        .foregroundStyle(.white).frame(width:12,height:12).background(green,in:Circle())
                }
            }
            .contentShape(Rectangle())
    }
}
struct Mini:View {
    @ObservedObject var model:Assistant
    var showMenu:()->Void
    @FocusState private var focus:Bool
    private let mint=green
    #if !SKYCUA_DIRECT
    private var hasText:Bool{!model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    private var menu:some View {
        Button(action:showMenu){
            Image(systemName:model.observing ? "eye.fill":"ellipsis")
                .frame(width:24,height:28).contentShape(Rectangle())
        }.foregroundStyle(model.observing ? green:Color.black).font(.system(size:14,weight:.bold))
         .accessibilityLabel("场景菜单").help("选择场景，跟着提示操作")
    }
    private var voiceButton:some View {
        Button{
            if model.listening || !hasText {model.dictate()}else{model.send()}
        }label:{
            ZStack {
                Circle().fill(model.listening ? green:Color.black)
                if model.listening {RoundedRectangle(cornerRadius:2).fill(.white).frame(width:9,height:9)}
                else{Image(systemName:hasText ? "arrow.up":"mic.fill").font(.system(size:13,weight:.semibold)).foregroundStyle(.white)}
            }.frame(width:24,height:24).contentShape(Circle())
        }.accessibilityLabel(model.listening ? "结束语音对话":(hasText ? "发送":"连续语音对话"))
    }
    private var iconState:(badge:String?,label:String) {
        if model.following {return ("eye.fill","正在跟随窗口，右键可停止")}
        if model.listening {return ("mic.fill","语音输入中")}
        if model.observing {return ("eye.fill","正在看屏，点击查看指导")}
        if model.run != nil {return ("list.bullet","查看当前指导")}
        if !model.workHint.isEmpty {return ("bell.fill","有工作提醒，打开工作台查看")}
        if model.working {return ("ellipsis","正在回答")}
        if model.item != nil || !model.answer.isEmpty || !model.notice.isEmpty {return ("exclamationmark","查看回复")}
        return (nil,"打开桐木")
    }
    private var idle:some View {
        let state=iconState
        return Button{if model.following || !model.workHint.isEmpty {model.openWork?()}else{model.expand?()}}label:{Launcher(badge:state.badge)}
            .accessibilityLabel(state.label)
            .help(state.label+" · 右键可隐藏或退出桐木")
    }
    #else
    private var iconState:(badge:String?,label:String) {
        if model.listening {return ("mic.fill","语音输入中")}
        if model.working {return ("stop.fill","正在执行，点击停止")}
        if !model.notice.isEmpty {return ("exclamationmark",model.notice)}
        return (nil,"打开桐木")
    }
    private var idle:some View {
        let state=iconState
        return Button{
            if model.working {model.cancelReply();return}
            model.expand?()
        }label:{Launcher(badge:state.badge)}
            .accessibilityLabel(state.label)
            .help(state.label+" · 右键可隐藏或退出桐木")
    }
    #endif
    private var entry:some View {
        HStack(spacing:8){
            #if !SKYCUA_DIRECT
            Button{model.openWork?()}label:{
                Image(systemName:model.workHint.isEmpty ? "rectangle.grid.2x2":"bell.fill")
                    .font(.system(size:14,weight:.semibold)).foregroundStyle(green).frame(width:20,height:26)
            }.help(model.workHint.isEmpty ? "工作台  ⌘1":model.workHint).accessibilityLabel("打开工作台")
            #endif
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
            #if SKYCUA_DIRECT
            if model.working || model.listening {
                let label = model.working ? model.progress : model.transcript.isEmpty ? model.voiceStatus : model.transcript
                Text(label).lineLimit(1).truncationMode(.head)
                    .font(.system(size:14,weight:.medium)).foregroundStyle(green)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .accessibilityLabel(label)
            } else {
                editor("说话或输入")
            }
            VoiceButton(model:model).frame(width:36,height:36)
            #else
            let hint=model.working ? "正在回答，仍可输入…" : model.listening ? (model.transcript.isEmpty ? model.voiceStatus:model.transcript) : (LocalChecker.hasModel ? "说话或输入":"明天提醒我交材料")
            editor(hint)
            if model.working {
                Button{model.cancelReply()}label:{
                    Image(systemName:"stop.circle").font(.system(size:17)).frame(width:22,height:28)
                }.accessibilityLabel("停止回答").help("停止回答，也可以按 Esc")
            }else{menu}
            voiceButton
            #endif
        }.padding(.leading,14).padding(.trailing,entryPadding).frame(height:36)
    }
    #if SKYCUA_DIRECT
    private var entryPadding:CGFloat { 0 }
    private var editorLabel:String { "输入消息" }
    private var mayFocus:Bool { !model.compact && model.panelRun == nil && NSApp.keyWindow is FloatPanel }
    #else
    private var entryPadding:CGFloat { 6 }
    private var editorLabel:String { "输入任务" }
    private var mayFocus:Bool { !model.compact }
    #endif
    private func editor(_ hint:String)->some View {
        TextField("",text:Binding(get:{model.input},set:{model.editText($0)}),
                  prompt:Text(hint).foregroundColor(model.listening ? green:.black.opacity(0.5)))
            .accessibilityLabel(editorLabel).font(.system(size:14,weight:.medium))
            .textFieldStyle(.plain).focusEffectDisabled().focused($focus)
            .lineLimit(1).onSubmit{model.send()}
            .onAppear{
                DispatchQueue.main.async{
                    guard mayFocus else{return}
                    focus=true
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.08){
                    guard !model.compact,let panel=NSApp.keyWindow as? FloatPanel,
                          let editor=panel.firstResponder as? NSTextView,
                          editor.selectedRange().length==editor.string.utf16.count else{return}
                    editor.setSelectedRange(NSRange(location:editor.string.utf16.count,length:0))
                }
            }
    }
    #if !SKYCUA_DIRECT
    private func result(_ s:Step,_ f:Skill)->some View{
        HStack(spacing:6){
            Text(model.issue.isEmpty ? f.name:"请核对"+model.issue)
                .font(.system(size:12)).lineLimit(1).help(s.plainText)
            Spacer(minLength:0)
            Button(f.isWriting ? "开始写作":"开始指导"){model.launch(f)}.foregroundStyle(green).font(.system(size:12,weight:.medium))
        }.padding(.horizontal,14).frame(height:35)
    }
    #endif
    @ViewBuilder private var expanded:some View {
        VStack(spacing:0){
            entry
            #if SKYCUA_DIRECT
            if model.working {
                Text(model.input)
                    .font(.system(size:12)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(width:210,height:16,alignment:.leading)
                    .padding(.bottom,6)
            } else if let step=model.setup {
                SetupCard(step:step,shortcut:model.shortcutAvailable){model.setupAction?()}
            }
            #else
            if let s=model.item,let f=model.current {result(s,f)}
            #endif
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
        Group{
            #if SKYCUA_DIRECT
            if model.compact {idle}else{expanded}
            #else
            if model.compact {idle}
            else if let run=model.run {
                RunPanel(run:run,stop:{model.stopRun()},paste:{model.pastePicture()})
            }else{expanded}
            #endif
        }
            .frame(width:model.miniSize.width,height:model.miniSize.height)
            .buttonStyle(.plain).tint(mint).environment(\.colorScheme,.light)
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)){n in
                #if SKYCUA_DIRECT
                if n.object is FloatPanel && !model.compact && model.panelRun==nil && !model.listening {focus=true}
                #else
                if n.object is FloatPanel && !model.compact && model.run==nil && !model.listening {focus=true}
                #endif
            }
    }
}
#if !SKYCUA_DIRECT
private struct StepDrag {
    let id:UUID
    let y:CGFloat
    let offset:CGFloat
}
struct LibraryView:View {
    @StateObject private var ai=SkillQuestion()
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
            HStack(spacing:10){
                Rectangle().fill(.quaternary).frame(height:1)
                Image(systemName:hover ? "plus.circle.fill":"arrow.down")
                .font(.system(size:hover ? 20:17,weight:.medium))
                .foregroundStyle(hover || active ? green:Color.secondary)
                .frame(width:28,height:28)
                Rectangle().fill(.quaternary).frame(height:1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
         .onHover{on in
             if on {model.hoverGap=id}else if model.hoverGap==id {model.hoverGap=nil}
         }
         .accessibilityLabel("在步骤 \(index+1) 后插入步骤").help("点击在这里插入一步")
    }
    @ObservedObject var model:Assistant
    @ObservedObject var book:SkillBook
    @Binding var draft:Skill
    private var existing:Skill? {model.pages.first{$0.id==draft.id}}
    private var ready:Bool {book.ready}
    private func choose(_ s:Skill){book.choose(s)}
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Text("场景与标准").font(.system(size:15,weight:.semibold))
                Spacer()
                Button{book.pickPackage()}label:{
                    Image(systemName:"square.and.arrow.down").frame(width:22,height:24)
                }.buttonStyle(.plain).help("导入本地场景 JSON").accessibilityLabel("导入场景")
                Button{if book.flush(){choose(.fresh(model.pages))}}label:{
                    Image(systemName:"plus").frame(width:24,height:24)
                }.buttonStyle(.plain).help("新建场景").accessibilityLabel("新建场景")
            }.padding(.horizontal,7)
            ScrollView {
                VStack(spacing:4){
                    ForEach(model.pages){s in row(s)}
                    if existing==nil {row(draft)}
                }
            }
            VStack(alignment:.leading,spacing:9){
                Label("第一次使用",systemImage:"graduationcap").font(.system(size:13,weight:.semibold))
                Text("先打开要操作的页面，再选场景。桐木会逐步提示，你来操作。")
                    .font(.system(size:12)).lineSpacing(3).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Button("跟着红圈练习 →"){
                    if book.flush(){ai.clear();model.launch(PracticeForm.skill,practice:PracticeForm())}
                }.buttonStyle(.plain).foregroundStyle(green).font(.system(size:12,weight:.medium))
            }.padding(12).background(green.opacity(0.05),in:RoundedRectangle(cornerRadius:10)).padding(.bottom,14)
        }.padding(.horizontal,12).padding(.top,19).frame(width:188)
         .background(Color(nsColor:.windowBackgroundColor))
    }
    private func row(_ s:Skill)->some View{
        let selected=draft.id==s.id
        return Button{choose(s)}label:{
            HStack(spacing:9){
                Image(systemName:s.isWriting ? "square.and.pencil":"square.stack").foregroundStyle(selected ? green:Color.secondary)
                Text(selected ? (draft.name.isEmpty ? "未命名场景":draft.name):(s.name.isEmpty ? "未命名场景":s.name))
                    .lineLimit(1).fontWeight(selected ? .medium:.regular)
                Spacer(minLength:0)
            }.padding(.horizontal,10).frame(height:36).contentShape(Rectangle())
             .background(selected ? green.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain)
    }
    private var header:some View {
        HStack(spacing:12){
            TextField("场景名称",text:$draft.name).textFieldStyle(.plain)
                .font(.system(size:19,weight:.semibold)).accessibilityLabel("场景名称")
            Text(book.message).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(book.message)
            HStack(spacing:8){
                Button{book.undo()}label:{Image(systemName:"arrow.uturn.backward")}
                    .disabled(!book.canUndo).help("撤销 ⌘Z").accessibilityLabel("撤销")
                Button{book.redo()}label:{Image(systemName:"arrow.uturn.forward")}
                    .disabled(!book.canRedo).help("重做 ⇧⌘Z").accessibilityLabel("重做")
            }.buttonStyle(.plain)
            if LocalChecker.hasModel {
                Button{if book.flush(){ai.visible.toggle();if !ai.visible {ai.clear()}}}label:{
                    Label("问 AI",systemImage:"sparkles")
                }.disabled(!ready)
            }
            Button(book.draft.prepared().isWriting ? "开始写作":"开始指导"){if book.flush(){ai.clear();model.launch(book.draft.prepared())}}
                .buttonStyle(.borderedProminent).tint(green).disabled(!ready)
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
                if draft.steps.allSatisfy(\.isBlank) {
                    Text("每步写一个动作，比如点击「新增」。用「」标出名称，桐木会在屏幕上找它。")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,24).padding(.top,12)
                }
                HStack {
                    Text("识别关键词").font(.caption).foregroundStyle(.secondary)
                    TextField("用逗号分隔，例如 测试记录，测试用例",text:$draft.keys)
                        .textFieldStyle(.plain).accessibilityLabel("识别关键词")
                }.padding(.horizontal,24).frame(height:35)
                if ai.visible {SkillQuestionView(ai:ai,draft:draft)}
                ScrollViewReader{proxy in
                    ScrollView{
                        VStack(spacing:0){
                            Capsule().fill(targetGap==0 ? green:Color.clear).frame(height:2).padding(.bottom,4)
                            ForEach($draft.steps){$step in
                                let id=step.id
                                let index=draft.steps.firstIndex(where:{$0.id==id}) ?? 0
                                StepEditor(step:$step,index:index,count:draft.steps.count,expanded:model.openStep==id,onError:{book.message="粘贴失败，请选择本机文件"},toggle:{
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
        }.frame(minWidth:760,minHeight:490)
        .onDisappear{ai.cancel();book.flush()}
        .onChange(of:draft){previous,next in
            ai.clear()
            if previous.id != next.id {ai.question="";ai.visible=false}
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
    private final class Cursor:ObservableObject {
        @Published var index=0
        @Published var id=UUID()
        @Published var caret:Int?
    }
    @StateObject private var cursor=Cursor()
    private func focus(_ index:Int,at position:Int?=nil){
        cursor.index=index;cursor.caret=position;cursor.id=UUID()
        if !expanded {toggle()}
    }
    private func insert(_ urls:[URL],at index:Int,selection:NSRange?=nil){
        if let next=step.insertFiles(urls,at:index,selection:selection){
            focus(next,at:0)
        }
    }
    private func pickFiles(at index:Int){
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true;panel.canChooseDirectories=false
        panel.prompt="插入"
        if panel.runModal() == .OK {insert(panel.urls,at:index)}
    }
    private var handle:some View {
        VStack(spacing:2.5){
            ForEach(0..<3,id:\.self){_ in
                HStack(spacing:2.5){
                    Circle().frame(width:2.5,height:2.5)
                    Circle().frame(width:2.5,height:2.5)
                }
            }
        }.foregroundStyle(.secondary).frame(width:20,height:26)
         .contentShape(Rectangle()).gesture(grip).help("拖动调整顺序")
    }
    private var numberButton:some View{
        Button{if expanded {toggle()}else{focus(0)}}label:{
            Text(number).font(.system(size:12,weight:.semibold).monospacedDigit())
                .foregroundStyle(green).padding(.vertical,4).padding(.horizontal,8)
                .background(green.opacity(0.09),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).accessibilityLabel(number+(expanded ? " 收起":" 编辑"))
    }
    private func paragraph(_ i:Int)->Binding<String>{
        Binding(get:{
            let parts=step.paragraphs
            return parts.indices.contains(i) ? parts[i]:""
        },set:{step.setParagraph(i,$0)})
    }
    @ViewBuilder private func textBlock(_ index:Int,_ content:String)->some View {
        let placeholder=index==0 ? "这一步要做什么？":"继续写，或粘贴图片和文件"
        if expanded {
            StepText(label:number+"内容"+String(index+1),text:paragraph(index),
                     attach:{insert($0,at:index,selection:$1)},error:onError,
                     focusID:index==cursor.index ? cursor.id:nil,caret:cursor.caret)
                .frame(maxWidth:.infinity,alignment:.leading)
                .overlay(alignment:.topLeading){
                    if content.isEmpty {
                        Text(placeholder).font(.system(size:14)).foregroundStyle(.tertiary)
                            .padding(.top,5).allowsHitTesting(false)
                    }
                }
                .overlay(alignment:.leading){
                    Button{pickFiles(at:index)}label:{
                        Image(systemName:"plus").frame(width:22,height:24)
                    }.buttonStyle(.plain).foregroundStyle(.secondary).offset(x:-26)
                        .help("在这段文字下方插入图片或文件")
                }
        }else if !content.isEmpty || (index==0 && step.files.isEmpty) {
            VStack(alignment:.leading,spacing:6){
                if content.isEmpty {Text(placeholder).foregroundStyle(.tertiary)}
                else if index==0 {
                    Text(verbatim:step.name).font(.system(size:17,weight:.semibold))
                    if !step.desc.isEmpty {Text(verbatim:step.desc)}
                }else {Text(verbatim:content)}
            }.font(.system(size:15)).lineSpacing(4)
             .fixedSize(horizontal:false,vertical:true)
             .frame(maxWidth:.infinity,alignment:.leading)
             .contentShape(Rectangle()).onTapGesture{focus(index)}
        }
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
    var body:some View {
        let parts=step.paragraphs,paths=step.files
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:6){
                handle
                numberButton
                if let target=step.focusLabel {
                    Label(target,systemImage:"circle.dashed").font(.system(size:11)).lineLimit(1)
                        .foregroundStyle(.secondary).help("指导时会尝试在屏幕上圈出「"+target+"」")
                }
                Spacer()
                Button{pickFiles(at:paths.count)}label:{
                    Image(systemName:"paperclip").frame(width:24,height:24)
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("在末尾添加图片或文件")
                 .accessibilityLabel("添加附件")
                if expanded {
                    Button("完成"){toggle()}.buttonStyle(.plain).foregroundStyle(green)
                }
                options
            }
            VStack(alignment:.leading,spacing:10){
                ForEach(parts.indices,id:\.self){i in
                    if i>0 {
                        StepMaterial(url:URL(fileURLWithPath:paths[i-1]),remove:expanded ? {
                            step.removeFile(at:i-1);focus(i-1)
                        }:nil).id(paths[i-1])
                    }
                    textBlock(i,parts[i])
                        .dropDestination(for:URL.self){urls,_ in
                            guard urls.contains(where:\.isFileURL) else{return false}
                            insert(urls,at:i);return true
                        }
                }
                if expanded && step.writing==nil {
                    TextField("核对字段，用逗号分隔",text:$step.fields)
                        .textFieldStyle(.roundedBorder).accessibilityLabel(number+"核对字段")
                }
            }.padding(.leading,26).padding(.trailing,6)
        }.padding(.horizontal,10).padding(.top,9).padding(.bottom,14)
         .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
         .overlay(RoundedRectangle(cornerRadius:10).stroke(expanded ? green.opacity(0.38):Color.clear).allowsHitTesting(false))
         .background{Color.clear.contentShape(Rectangle()).onTapGesture{if !expanded {focus(0)}}}
         .dropDestination(for:URL.self){urls,_ in
            guard urls.contains(where:\.isFileURL) else{return false}
            insert(urls,at:paths.count);return true
         }
    }
}
#endif
