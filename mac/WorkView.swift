import SwiftUI
import AppKit
// Use the property wrapper even with command line SDKs missing SwiftUIMacros.
private typealias ViewState<T> = SwiftUI.State<T>

private let pine=Color(red:0.03,green:0.42,blue:0.33)
private let muted=Color(nsColor:.secondaryLabelColor)
private let line=Color.primary.opacity(0.09)
private let paper=Color(nsColor:.textBackgroundColor)
private let amber=Color(red:0.70,green:0.34,blue:0.04)

struct WorkView:View {
    @ObservedObject var center:WorkCenter
    var library:()->Void
    var practice:()->Void
    var launch:(String)->Void
    @ViewState private var sheet:Page?
    @ViewState private var section=0
    @ViewState private var query=""
    enum Page:Identifiable {
        case project(WorkProject),paste,task(WorkTodo),review(WorkReport)
        var id:String {
            switch self {
            case .project(let p):return p.id.uuidString
            case .paste:return "paste"
            case .task(let t):return t.id.uuidString
            case .review(let r):return r.id
            }
        }
    }
    private var selected:WorkProject? {center.ledger.projects.first{$0.id==center.selection}}
    private var todo:[WorkTodo] {
        center.ledger.todos.filter{center.selection==nil || center.selection==$0.project}.sorted{
            if $0.done != $1.done {return !$0.done}
            return ($0.due ?? .distantFuture)<($1.due ?? .distantFuture)
        }
    }
    private var reports:[WorkReport] {
        let pending=center.selection==nil ? center.inbox:[]
        let pendingKeys=Set(center.inbox.map(\.id))
        let stored=center.ledger.reports.filter{(center.selection==nil || center.selection==$0.project) && !pendingKeys.contains($0.id)}
        return (pending+stored).sorted{$0.date>$1.date}.filter{
            query.isEmpty || ($0.title+$0.scene).localizedCaseInsensitiveContains(query)
        }
    }
    private func sidebarRow(_ text:String,icon:String,project:UUID?=nil)->some View{
        let active=project==center.selection
        return Button{center.selection=project;section=0;query=""}label:{
            HStack(spacing:10) {
                Image(systemName:icon).frame(width:18)
                Text(text).lineLimit(1)
                Spacer(minLength:2)
                let count=center.ledger.todos.filter{!$0.done && (project==nil || project==$0.project)}.count
                if count>0 {Text(String(count)).font(.caption.monospacedDigit())}
            }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
             .background(active ? pine.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:8))
        }.foregroundStyle(active ? pine:Color.primary).buttonStyle(.plain)
    }
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:9) {
                Image(nsImage:Brand.logo).resizable().frame(width:23,height:23)
                Text("桐木").font(.system(size:17,weight:.semibold))
            }.padding(.horizontal,10).padding(.top,17).padding(.bottom,12)
            sidebarRow("工作台",icon:"rectangle.grid.2x2")
            HStack{
                Text("跟进中的项目").font(.caption).foregroundStyle(muted)
                Spacer()
                Button{sheet = .project(WorkProject(name:"",code:""))}label:{Image(systemName:"plus").frame(width:22,height:22)}
                    .help("新建项目").accessibilityLabel("新建项目")
            }.buttonStyle(.plain).padding(.leading,12).padding(.trailing,6).padding(.top,12)
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    ForEach(center.ledger.projects){p in sidebarRow(p.name,icon:"folder",project:p.id)}
                    if center.ledger.projects.isEmpty {
                        Button("添加第一个项目"){sheet = .project(WorkProject(name:"",code:""))}
                            .foregroundStyle(pine).buttonStyle(.plain).padding(.leading,12).padding(.top,5)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            Button(action:library){Label("场景与标准",systemImage:"books.vertical")}
            Button(action:practice){Label("跟着红圈练习",systemImage:"graduationcap")}
            Label("数据保存在本机",systemImage:"lock").font(.caption).foregroundStyle(muted).padding(.bottom,16)
        }.labelStyle(.titleAndIcon).buttonStyle(.plain).padding(.horizontal,14).frame(width:208)
         .background(Color(nsColor:.windowBackgroundColor))
    }
    private var header:some View {
        HStack(spacing:12){
            VStack(alignment:.leading,spacing:4) {
                HStack{
                    Text(selected?.name ?? "工作台").font(.system(size:21,weight:.semibold)).lineLimit(1)
                    if let selected {
                        Button{sheet = .project(selected)}label:{Image(systemName:"slider.horizontal.3")}
                            .buttonStyle(.plain).help("项目要求").accessibilityLabel("项目要求")
                    }
                }
                Text(selected.map{$0.code.isEmpty ? "按项目名称识别":"项目编号  "+$0.code} ?? "核对材料，跟进待办，查看最近进展")
                    .font(.callout).foregroundStyle(muted)
            }
            Spacer(minLength:4)
            if center.busy {ProgressView().controlSize(.small)}
            Button("粘贴正文"){sheet = .paste}
            Button{center.chooseFiles()}label:{Label("核对文件",systemImage:"doc.badge.plus")}
                .keyboardShortcut("o",modifiers:.command).buttonStyle(.borderedProminent).tint(pine).disabled(center.busy)
        }.controlSize(.large).padding(.horizontal,26).frame(height:85)
    }
    private var starter:some View {
        VStack(alignment:.leading,spacing:12) {
            Label("先试一次材料预审",systemImage:"doc.text.magnifyingglass").font(.system(size:17,weight:.semibold))
            Text("用一份有两处问题的测试记录，看看桐木能查出什么。练习不会记入项目。")
                .foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            Button("查看示例结果 →"){
                center.loadSample()
                if let example=center.inbox.first {sheet = .review(example)}
            }.buttonStyle(.plain).foregroundStyle(pine).fontWeight(.medium)
        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
         .background(pine.opacity(0.065),in:RoundedRectangle(cornerRadius:14))
    }
    private func reportRow(_ raw:WorkReport)->some View {
        let report=center.ledger.compared(raw)
        let issues=report.issues.count
        let pending=center.inbox.contains{$0.id==raw.id}
        let group=center.ledger.projects.first{$0.id==report.project}?.name
        return Button{sheet = .review(raw)}label:{
            HStack(spacing:13){
                Image(systemName:report.reference ? "book":"doc.text").font(.title3).foregroundStyle(pine)
                    .frame(width:36,height:41).background(pine.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text(report.title).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Text((report.reference ? "仅供参考":pending ? "待归类":group ?? "未归类")+"  ·  "+report.scene)
                        .foregroundStyle(muted).font(.caption).lineLimit(1)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:4){
                    Text(issues>0 ? "\(issues) 项待核对":report.checked==0 ? "未匹配字段":"已核对 \(report.checked) 项")
                        .foregroundStyle(issues>0 ? amber:muted)
                    Text(report.date,format:.dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(muted)
                }
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.frame(minHeight:62).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func taskLine(_ t:WorkTodo)->some View {
        HStack(spacing:10){
            Button{
                var item=t;item.done.toggle();item.reminded=nil;item.snoozedUntil=nil
                center.change{$0.changeTask(item)}
            }label:{Image(systemName:t.done ? "checkmark.circle.fill":"circle").foregroundStyle(t.done ? pine:muted).font(.title3)}
                .buttonStyle(.plain).accessibilityLabel(t.done ? "重新跟进":"完成待办")
            Button{sheet = .task(t)}label:{
                HStack{
                    VStack(alignment:.leading,spacing:4){
                        Text(t.title).strikethrough(t.done)
                        let p=center.ledger.projects.first{$0.id==t.project}?.name ?? ""
                        Text([p,t.owner,t.evidence].filter{!$0.isEmpty}.joined(separator:" · ")).font(.caption).foregroundStyle(muted).lineLimit(1)
                    }
                    Spacer()
                    if let due=t.due {
                        Text(due,format:.dateTime.month().day().hour().minute()).foregroundStyle(due<Date() && !t.done ? amber:muted)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.frame(minHeight:55)
    }
    private func title(_ text:String)->some View {
        Text(text).font(.system(size:15,weight:.semibold)).padding(.top,10).padding(.bottom,5)
    }
    private func documentRow(_ skill:Skill,project:WorkProject)->some View {
        let saved=center.ledger.draft(project.id,skill.id)
        let label=saved.map{"已写 "+String($0.completed)+" / "+String($0.total)+" 项"} ?? "按项目要求检查，自动保存草稿"
        return HStack(spacing:14){
            Image(systemName:"square.and.pencil").font(.title2).foregroundStyle(pine)
            VStack(alignment:.leading,spacing:5){
                Text(skill.name).font(.headline).lineLimit(1)
                Text(label).font(.callout).foregroundStyle(muted)
            }
            Spacer()
            Button(saved==nil ? "开始写作":"继续写作"){
                launch(skill.id==Skill.standardPlan.id ? "plan":skill.id.uuidString)
            }.controlSize(.large)
        }.padding(17).background(pine.opacity(0.065),in:RoundedRectangle(cornerRadius:12))
    }
    @ViewBuilder private var content:some View {
        if section==0 {
            if reports.isEmpty && query.isEmpty && selected==nil {starter}
            if let selected,query.isEmpty {
                ForEach(center.writing){skill in documentRow(skill,project:selected)}
            }
            if let item=todo.first(where:{!$0.done}) {
                HStack{title("下一件事");Spacer();Button("全部待办"){section=1}.buttonStyle(.plain).foregroundStyle(pine)}
                taskLine(item)
                Divider()
            }
            HStack{
                title("最近核对")
                Spacer()
                TextField("搜索文件或场景",text:$query).textFieldStyle(.roundedBorder).frame(width:160)
            }
            if reports.isEmpty{
                Text(query.isEmpty ? "打开 Word、PDF、文本或图片，桐木会根据标题和字段匹配场景。":"没有匹配的核对记录。")
                    .foregroundStyle(muted).padding(.top,6)
            }
            ForEach(reports){r in reportRow(r);Divider()}
            if selected==nil && query.isEmpty {
                title("可用场景")
                ForEach(center.scenes){ s in
                    HStack{
                        Image(systemName:"checklist").foregroundStyle(pine)
                        Text(s.name).lineLimit(1)
                        Spacer()
                        Text("\(s.checks.count) 项要求").foregroundStyle(muted)
                        let writing=s.id=="plan" || center.writing.contains{$0.id.uuidString==s.id}
                        Button(writing ? "开始写作":"开始指导"){launch(s.id)}
                    }.frame(minHeight:32)
                }
            }
        }else if section==1 {
            HStack{
                title("待办 · \(todo.filter{!$0.done}.count) 项未完成")
                Spacer()
                Button("添加待办"){
                    if let id=center.selection ?? center.ledger.projects.first?.id {sheet = .task(WorkTodo(project:id,title:""))}
                    else {sheet = .project(WorkProject(name:"",code:""))}
                }
            }
            if todo.isEmpty {Text("新建项目后可添加待办。归类到项目的会议纪要也会自动提取待办。").foregroundStyle(muted)}
            ForEach(todo){t in taskLine(t);Divider()}
        }else{
            title("进展记录")
            let all=center.ledger.events.filter{selected==nil || $0.project==selected?.id}
            if all.isEmpty {Text("项目归档、重新核对和待办变动都会记录在这里。").foregroundStyle(muted)}
            ForEach(all){e in
                HStack(alignment:.firstTextBaseline,spacing:12){
                    Text(e.date,format:.dateTime.month().day().hour().minute()).font(.caption.monospacedDigit()).foregroundStyle(muted)
                    Circle().fill(pine).frame(width:6,height:6)
                    VStack(alignment:.leading,spacing:5){
                        Text(e.text)
                        Text([center.ledger.projects.first{$0.id==e.project}?.name ?? "",e.source].filter{!$0.isEmpty}.joined(separator:" · "))
                            .font(.caption).foregroundStyle(muted)
                    }
                }.padding(.vertical,7)
            }
        }
    }
    var body:some View{
        HStack(spacing:0){
            sidebar
            Divider()
            VStack(spacing:0){
                header
                Divider()
                FollowBar(center:center,follow:center.follow)
                if !center.message.isEmpty {Text(center.message).foregroundStyle(amber).padding(10).textSelection(.enabled)}
                if let alert=center.alert {
                    HStack {
                        Label("已到期 · "+alert.title,systemImage:"bell.fill")
                        Spacer()
                        Button("一小时后提醒"){center.acknowledge(alert,delay:true)}
                        Button("知道了"){center.acknowledge(alert)}
                    }.padding(12).background(amber.opacity(0.1))
                }
                HStack(spacing:22){
                    ForEach(["材料核对","待办","进展"].indices,id:\.self){i in
                        Button{section=i}label:{
                            Text(["材料核对","待办","进展"][i]).fontWeight(.medium)
                                .foregroundStyle(section==i ? pine:muted).frame(height:42)
                                .overlay(alignment:.bottom){if section==i {Rectangle().fill(pine).frame(height:2)}}
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                }.padding(.horizontal,26)
                Divider()
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:7){content}.padding(.horizontal,26).padding(.vertical,17)
                }
            }.background(paper)
        }.frame(minWidth:820,minHeight:540).tint(pine)
        .onChange(of:center.selection){_,_ in query="";section=0}
        .onChange(of:center.busy){_,b in if b {section=0;query=""}}
        .sheet(item:$sheet){page in
            switch page{
            case .project(let p):ProjectForm(center:center,draft:p)
            case .task(let t):TaskForm(center:center,task:t)
            case .paste:PasteForm(center:center)
            case .review(let r):ReportDetail(center:center,original:r)
            }
        }
    }
}

private struct ProjectForm:View {
    @ObservedObject var center:WorkCenter
    @ViewState var draft:WorkProject
    @Environment(\.dismiss) private var dismiss
    @ViewState private var rules=""
    @ViewState private var error=""
    @ViewState private var deleting=false
    private var editing:Bool {center.ledger.projects.contains{$0.id==draft.id}}
    var body:some View{
        VStack(alignment:.leading,spacing:15){
            Text(editing ? "项目要求":"新建项目").font(.title2.bold())
            TextField("项目名称，例如 星河兼容性测试",text:$draft.name).accessibilityLabel("项目名称")
            TextField("项目编号，例如 XM-001（可选）",text:$draft.code).accessibilityLabel("项目编号")
            Text("文件标题、正文中的项目名称和编号用于自动归类。").foregroundStyle(muted)
            Text("指定字段值").font(.headline)
            Text("每行一条，例如「软件版本：v2.1」。桐木会比对场景中对应的字段。").foregroundStyle(muted)
            TextEditor(text:$rules).font(.body).padding(8).frame(height:108).overlay(RoundedRectangle(cornerRadius:7).stroke(line)).accessibilityLabel("项目字段要求")
            if !error.isEmpty {Text(error).foregroundStyle(amber)}
            HStack{
                if editing {
                    Button("删除项目",role:.destructive){deleting=true}
                    .confirmationDialog("同时清除该项目的草稿、待办和核对记录，原始文件会保留。",isPresented:$deleting){
                        Button("删除项目和记录",role:.destructive){
                            if center.removeProject(draft.id){dismiss()}
                        }
                    }
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(editing ? "更新要求":"开始跟进"){save()}.keyboardShortcut(.defaultAction)
            }
        }.controlSize(.large).padding(25).frame(width:500).onAppear{
            rules=draft.rules.map{$0.label+"："+$0.expected}.joined(separator:"\n")
        }
    }
    private func save(){
        draft.name=draft.name.trimmingCharacters(in:.whitespacesAndNewlines)
        draft.code=draft.code.trimmingCharacters(in:.whitespacesAndNewlines)
        var checks=[WorkCheck]()
        for raw in rules.components(separatedBy:"\n") where !raw.trimmingCharacters(in:.whitespaces).isEmpty {
            let split=raw.split(maxSplits:1,whereSeparator:{"：:=".contains($0)}).map{$0.trimmingCharacters(in:.whitespaces)}
            guard split.count==2,!split[0].isEmpty,!split[1].isEmpty,split[0].count<=80,split[1].count<=180,
                  !checks.contains(where:{WorkReview.clean($0.label)==WorkReview.clean(split[0])}) else{
                error="请检查这一行，使用不重复的字段名和对应值："+String(raw.prefix(30));return
            }
            checks.append(WorkCheck(label:split[0],source:draft.name+" › 项目要求 · "+split[0],advice:"请与项目要求核对。",expected:split[1]))
        }
        draft.rules=checks
        if center.change({try $0.setProject(draft)}){
            center.selection=draft.id
            center.refresh(draft.id)
            dismiss()
        }else{error=center.message}
    }
}

private struct TaskForm:View {
    @ObservedObject var center:WorkCenter
    @ViewState var task:WorkTodo
    @Environment(\.dismiss) private var dismiss
    private var exists:Bool {center.ledger.todos.contains{$0.id==task.id}}
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("跟进待办").font(.title2.bold())
            Picker("所属项目",selection:$task.project){
                ForEach(center.ledger.projects){p in Text(p.name).tag(p.id)}
            }.disabled(exists)
            TextField("要跟进什么？",text:$task.title)
            TextField("负责人（选填）",text:$task.owner)
            Toggle("到期提醒",isOn:Binding(get:{task.due != nil},set:{task.due=$0 ? Date().addingTimeInterval(3600):nil}))
            if let due=task.due{
                DatePicker("截止时间",selection:Binding(get:{task.due ?? due},set:{task.due=$0}))
                Text("桐木运行时提醒，错过的提醒在下次启动时显示。").font(.caption).foregroundStyle(muted)
            }
            HStack {
                if exists {Button("移除",role:.destructive){if center.change({state in state.todos.removeAll{$0.id==task.id}}){dismiss()}}}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    task.reminded=nil;task.snoozedUntil=nil
                    if exists {task.manual=true}
                    if center.change({$0.changeTask(task)}) {dismiss()}
                }.keyboardShortcut(.defaultAction).disabled(task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).controlSize(.large).frame(width:455)
    }
}

private struct PasteForm:View {
    @ObservedObject var center:WorkCenter
    @Environment(\.dismiss) private var dismiss
    @ViewState private var text=""
    @ViewState private var title=""
    @ViewState private var partial=true
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text("核对正文").font(.title2.bold())
                Spacer()
                Picker("核对范围",selection:$partial){
                    Text("当前片段").tag(true)
                    Text("完整文档").tag(false)
                }.pickerStyle(.segmented).frame(width:240)
            }
            Text(partial ? "只检查已贴出的字段。":"检查整份材料的缺项，提取已归类会议的待办。").foregroundStyle(muted)
            TextField("文件名或标题（可选）",text:$title)
            Text("支持「字段名：内容」和两列表格。写明项目编号或项目名称可以自动归类。").foregroundStyle(muted)
            TextEditor(text:$text).font(.body).padding(8).overlay(RoundedRectangle(cornerRadius:6).stroke(line)).frame(height:260).accessibilityLabel("待核对正文")
            HStack{
                Text("\(text.count) / 100000").font(.caption).foregroundStyle(muted)
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("核对"){
                    let input=WorkInput(key:"paste:"+WorkInput.fingerprint((partial ? "part:":"full:")+title+"\n"+text),title:title.isEmpty ? "粘贴的正文":title,text:text,partial:partial)
                    center.check(input);dismiss()
                }.keyboardShortcut(.defaultAction).disabled(text.count>100000 || text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:565)
    }
}

private struct ReportDetail:View {
    @ObservedObject var center:WorkCenter
    let original:WorkReport
    @ViewState private var project:UUID?
    @ViewState private var scene=""
    @ViewState private var editing=false
    @ViewState private var adding=false
    @Environment(\.dismiss) private var dismiss
    private var report:WorkReport {
        center.ledger.compared(center.inbox.first{$0.id==original.id} ?? center.ledger.reports.first{$0.id==original.id} ?? original)
    }
    private var ready:Bool {center.hasInput(original.id)}
    @ViewBuilder private var assignment:some View {
        if report.reference {
            Label("参考资料，仅查看检查结果，不写入项目。",systemImage:"book").foregroundStyle(muted)
        }else if ready {
            HStack{
                Picker("项目",selection:$project){
                    Text("选择项目").tag(nil as UUID?)
                    ForEach(center.ledger.projects){p in Text(p.name).tag(Optional(p.id))}
                }
                Button{adding=true}label:{Image(systemName:"plus")}.help("新建项目").accessibilityLabel("新建项目")
                Picker("场景",selection:$scene){
                    Text("选择场景").tag("")
                    ForEach(center.scenes){s in Text(s.name).tag(s.id)}
                }
                Button("应用"){
                    center.classify(report.id,project:project,scene:scene)
                }.disabled(project==nil || scene.isEmpty)
            }
            Text(center.message.isEmpty ? report.reason:center.message).foregroundStyle(muted).font(.caption)
        }else{
            Text("历史核对结果 · 重新打开原件可以重新核对或纠正归属。").foregroundStyle(muted)
        }
    }
    var body:some View{
        let current=report
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(current.title).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction)
            }
            Text(current.scene+"   ·   "+current.summary).foregroundStyle(pine)
            assignment
            Divider()
            ScrollView{
                VStack(alignment:.leading,spacing:12){
                    if current.partial {Text("仅核对识别到的字段，未显示的内容没有计入缺项。").foregroundStyle(muted)}
                    if current.issues.isEmpty{
                        Text(current.checked==0 ? "请检查场景和字段格式。":"这些字段未发现规则内问题，仍需核对原件和专业结论。")
                            .padding(.vertical,14)
                    }
                    ForEach(current.issues){issue in
                        VStack(alignment:.leading,spacing:7) {
                            Label(issue.field+" · "+issue.message,systemImage:"exclamationmark.circle.fill")
                                .foregroundStyle(amber).fontWeight(.medium)
                            Text(issue.evidence).textSelection(.enabled)
                            if !issue.advice.isEmpty{Text(issue.advice).foregroundStyle(muted).textSelection(.enabled)}
                            Text("依据  "+issue.source).font(.caption).foregroundStyle(pine).textSelection(.enabled)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                         .background(amber.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                    }
                    if let body=center.sampleText(current.id) {
                        DisclosureGroup("本次核对原文",isExpanded:$editing){
                            Text(body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8)
                        }
                    }
                }.padding(.vertical,4)
            }
            Divider()
            HStack{
                if center.isFollowing(current.id) {
                    Label("文件更新时自动复查",systemImage:"arrow.triangle.2.circlepath").foregroundStyle(pine)
                    Button("停止"){center.stopFollowing(current.id)}
                }
                Spacer()
                Button("移除记录"){if center.forget(current.id){dismiss()}}
            }.font(.caption)
        }.padding(24).frame(width:660,height:520)
        .onAppear{project=current.project;scene=current.sceneID}
        .sheet(isPresented:$adding,onDismiss:{project=center.selection}){
            ProjectForm(center:center,draft:WorkProject(name:"",code:""))
        }
    }
}

private struct FollowBar:View {
    @ObservedObject var center:WorkCenter
    @ObservedObject var follow:WorkFollow
    @ViewState private var details=false
    var body:some View {
        HStack(spacing:12){
            Image(systemName:follow.enabled ? "eye.fill":"macwindow").font(.title3).foregroundStyle(pine)
            VStack(alignment:.leading,spacing:3){
                if let snap=follow.snapshot {
                    let report=snap.report
                    let name=center.ledger.projects.first{$0.id==report.project}?.name ?? "项目待确认"
                    Text(name+" · "+report.scene).fontWeight(.medium).lineLimit(1)
                    Text("上次可见内容 · "+(report.reference ? "参考资料":report.summary)).foregroundStyle(muted).font(.caption)
                }else if follow.denied {
                    Text("未开启屏幕录制权限，可继续核对文件或粘贴正文。")
                    Text("在系统设置中允许桐木录屏，按系统提示重新打开后再开启。").font(.caption).foregroundStyle(muted)
                }else{
                    Text(follow.status.isEmpty ? "边写边检查，自动切换项目和场景":follow.status).fontWeight(.medium)
                    Text("只看前台的 Word、WPS、Pages、文本编辑、预览和 Notion。仅记录核对统计，不保存画面。")
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }
            }
            Spacer(minLength:2)
            if follow.snapshot != nil {Button("查看与纠正"){details=true}}
            if follow.denied {
                Button("系统设置"){
                    if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"){
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Button(follow.enabled ? "停止跟随":follow.denied ? "重试":"跟随文档"){
                if follow.enabled{follow.stop()}else{follow.start()}
            }.foregroundStyle(pine)
        }.padding(.horizontal,26).padding(.vertical,11).background(pine.opacity(0.055))
        .sheet(isPresented:$details){
            if let snap=follow.snapshot {WindowReview(center:center,follow:follow,key:snap.window.key)}
        }
        .onChange(of:follow.snapshot?.window.key){_,_ in details=false}
    }
}

private struct WindowReview:View {
    @ObservedObject var center:WorkCenter
    @ObservedObject var follow:WorkFollow
    let key:String
    @ViewState private var project:UUID?
    @ViewState private var scene=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            if let snapshot=follow.snapshot,snapshot.window.key==key {
                let report=snapshot.report
                Text(report.title).font(.title2.bold()).lineLimit(1)
                Text(report.summary+" · "+report.reason).foregroundStyle(pine)
                if !report.reference {
                    HStack{
                        Picker("项目",selection:$project){
                            Text("自动判断").tag(nil as UUID?)
                            ForEach(center.ledger.projects){p in Text(p.name).tag(Optional(p.id))}
                        }
                        Picker("场景",selection:$scene){
                            Text("自动判断").tag("")
                            ForEach(center.scenes){s in Text(s.name).tag(s.id)}
                        }
                        Button("应用到此窗口"){
                            follow.correct(key,project:project,scene:scene.isEmpty ? nil:scene)
                        }
                    }.onAppear{project=report.project;scene=report.sceneID}
                    Text(center.message.isEmpty ? "本次跟随期间记住此窗口与标题，明确的项目编号冲突时停止归类。":center.message).foregroundStyle(muted)
                }else{Text("参考资料不写入项目进展。")}
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:12){
                        if report.issues.isEmpty {Text("仅核对当前能识别的字段。要检查完整内容，请选取原文件。")}
                        ForEach(report.issues){issue in
                            VStack(alignment:.leading,spacing:6){
                                Text(issue.field+" · "+issue.message).foregroundStyle(amber)
                                Text(issue.evidence)
                                Text(issue.advice).foregroundStyle(muted)
                                Text("依据  "+issue.source).font(.caption).foregroundStyle(pine)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }.textSelection(.enabled)
                }
            }
            HStack{Spacer();Button("完成"){dismiss()}.keyboardShortcut(.defaultAction)}
        }.padding(24).frame(width:620,height:420)
    }
}
