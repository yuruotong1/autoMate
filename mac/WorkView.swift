import SwiftUI
import AppKit
// Use the property wrapper even with command line SDKs missing SwiftUIMacros.
private typealias ViewState<T> = SwiftUI.State<T>

private let pine=Color(nsColor:NSColor(name:nil){appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        ? NSColor(srgbRed:0.34,green:0.83,blue:0.70,alpha:1)
        : NSColor(srgbRed:0.03,green:0.42,blue:0.33,alpha:1)
})
private let muted=Color(nsColor:.secondaryLabelColor)
private let line=Color.primary.opacity(0.09)
private let paper=Color(nsColor:.textBackgroundColor)
private let amber=Color(nsColor:NSColor(name:nil){appearance in
    appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        ? NSColor(srgbRed:1,green:0.70,blue:0.38,alpha:1)
        : NSColor(srgbRed:0.64,green:0.31,blue:0.04,alpha:1)
})

struct WorkView:View {
    @ObservedObject var center:WorkCenter
    var library:()->Void
    var practice:()->Void
    var launch:(String,WorkReport?)->Void
    @ViewState private var copyAfterDismiss:WorkReport?
    @ViewState private var sheet:Page?
    @ViewState private var section=0
    @ViewState private var query=""
    @ViewState private var dropping=false
    @ViewState private var showScenes=false
    @ViewState private var newTask=""
    @ViewState private var response=""
    enum Page:Identifiable {
        case project(WorkProject),task(WorkTodo),review(WorkReport)
        var id:String {
            switch self {
            case .project(let p):return p.id.uuidString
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
        center.visibleReports(query:query)
    }
    private func sidebarRow(_ text:String,icon:String,project:UUID?=nil)->some View{
        let active=project==center.selection
        return Button{center.clearOpened();center.selection=project;section=0;query=""}label:{
            HStack(spacing:10) {
                Image(systemName:icon).frame(width:18)
                Text(text).lineLimit(1).truncationMode(.middle).help(text)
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
                        Text("核对材料后自动识别项目").font(.caption).foregroundStyle(muted).padding(.leading,12).padding(.top,5)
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
    private var showExample:Bool {
        section==0 && selected==nil && query.isEmpty && reports.isEmpty && !todo.contains(where:{!$0.done})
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
                if let selected,!selected.code.isEmpty && selected.name != selected.code {
                    Text(selected.code).font(.callout).foregroundStyle(muted)
                }else if !showExample && section==0 {
                    Text("拖入文件或按 ⌘V 粘贴").font(.callout).foregroundStyle(muted)
                }
            }
            Spacer(minLength:4)
            if center.loading {ProgressView().controlSize(.small)}
            Button{center.paste()}label:{Label("粘贴",systemImage:"doc.on.clipboard")}
                .disabled(center.loading).help("粘贴正文、截图或文件  ⌘V")
            Button{center.chooseFiles()}label:{Label("核对文件",systemImage:"doc.badge.plus")}
                .keyboardShortcut("o",modifiers:.command).buttonStyle(.borderedProminent).tint(pine).disabled(center.loading)
        }.controlSize(.large).padding(.horizontal,26).frame(height:74)
    }
    private func reportRow(_ raw:WorkReport,expanded:Bool=false)->some View {
        let report=center.ledger.compared(raw)
        let note=center.noteSummary(report)
        let stale = !center.isCurrentReview(report.id)
        let issues=note==nil ? report.issues.count:0
        let pending=center.inbox.contains{$0.id==raw.id}
        let hasDraft=report.project.map{project in
            center.writing.contains{skill in
                let scene=skill.id==Skill.standardPlan.id ? "plan":skill.id.uuidString
                return scene==report.sceneID && center.ledger.draft(project,skill.id) != nil
            }
        } ?? false
        let group=center.ledger.projects.first{$0.id==report.project}?.name
        return Button{sheet = .review(raw)}label:{
            HStack(spacing:13){
                Image(systemName:report.reference ? "book":"doc.text").font(.title3).foregroundStyle(pine)
                    .frame(width:36,height:41).background(pine.opacity(0.065),in:RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text((hasDraft ? "原文 · ":"")+report.title).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Text(note != nil ? "笔记 · 查看原文":(report.reference ? "仅供参考":pending ? "本次核对":group ?? "未归类")+"  ·  "+report.scene)
                        .foregroundStyle(muted).font(.caption).lineLimit(1)
                    if stale {
                        Text(center.missing.contains(report.id) ? "暂时读不到原件，点此重新定位。":"上次核对结果")
                            .font(.callout).foregroundStyle(amber)
                    }else if !expanded,note==nil,let first=report.issues.first {
                        Text(first.field+" · "+first.message).font(.callout).foregroundStyle(amber).lineLimit(2).padding(.bottom,4)
                    }
                }
                Spacer()
                VStack(alignment:.trailing,spacing:4){
                    if stale {Label(center.isFollowing(report.id) && !center.missing.contains(report.id) ? "复查中":"复查暂停",systemImage:"clock").foregroundStyle(muted)}
                    else {Text(note ?? (issues>0 ? "\(issues) 项待核对":report.checked==0 ? "未匹配字段":"已核对 \(report.checked) 项"))
                        .foregroundStyle(issues>0 ? amber:muted)}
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
                        let p=center.projectName(t.project)
                        Text([p,t.owner,t.evidence].filter{!$0.isEmpty}.joined(separator:" · ")).font(.caption).foregroundStyle(muted).lineLimit(1)
                    }
                    Spacer()
                    if center.waiting(t) && !t.done {
                        Text("等待核对原件").foregroundStyle(amber)
                    }else if t.sourceMissing==true && !t.done {
                        Text("原文有变 · 已暂停").foregroundStyle(amber)
                    }else if let due=t.due {
                        VStack(alignment:.trailing,spacing:4){
                            Text(WorkTodo.timeLabel(due)).foregroundStyle(due<Date() && !t.done ? amber:muted)
                            if let snooze=t.snoozedUntil,!t.done,t.reminded==nil {
                                Text("稍后提醒 "+snooze.formatted(.dateTime.hour().minute())).font(.caption).foregroundStyle(muted)
                            }
                        }
                    }else if t.timeUnclear==true && !t.done {
                        Text("未设提醒").foregroundStyle(amber)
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
        let candidates=reports.filter{$0.project==project.id && center.canDraft($0,with:skill)}
        let opened=candidates.filter{center.openedKeys.contains($0.id)}
        let source=opened.count==1 ? opened.first:(candidates.count==1 && center.openedKeys.isEmpty ? candidates.first:nil)
        let label:String
        if let saved {label="项目草稿已写 "+String(saved.completed)+" / "+String(saved.total)+" 项 · 原文未改动"}
        else if let source {label="从「"+source.title+"」建立草稿，保留原件"}
        else {label=candidates.isEmpty ? "按项目要求检查，自动保存草稿":"点开一份核对记录，可从那份原文开始写"}
        return HStack(spacing:14){
            Image(systemName:"square.and.pencil").font(.title2).foregroundStyle(pine)
            VStack(alignment:.leading,spacing:5){
                Text(skill.name).font(.headline).lineLimit(1)
                Text(label).font(.callout).foregroundStyle(muted).lineLimit(2).truncationMode(.middle).help(label)
            }
            Spacer()
            Button(source != nil ? "接着原文写":saved==nil ? "开始写作":"继续写作"){
                launch(skill.id==Skill.standardPlan.id ? "plan":skill.id.uuidString,source)
            }.controlSize(.large).fixedSize()
        }.padding(17).background(pine.opacity(0.065),in:RoundedRectangle(cornerRadius:12))
    }
    private func submitTask(){
        guard let result=center.captureTask(newTask,quick:true,project:center.selection) else{return}
        response=result
        if center.message.isEmpty {newTask=""}
    }
    private var taskCapture:some View {
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:12){
                Image(systemName:"plus.circle").foregroundStyle(pine).font(.title2)
                TextField("例如，明天下午三点提醒我补交检测记录",text:$newTask)
                    .textFieldStyle(.plain).font(.system(size:14)).accessibilityLabel("快速记待办").onSubmit(submitTask)
                Button("记下",action:submitTask).buttonStyle(.borderedProminent)
                    .disabled(newTask.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || newTask.count>600)
            }
            if newTask.count>600 {Text("请将待办控制在 600 字以内。").foregroundStyle(amber)}
            else if !response.isEmpty && newTask.isEmpty {
                Text(response.replacingOccurrences(of:"\n",with:" · ")).font(.caption).foregroundStyle(muted)
            }
        }.padding(14).background(pine.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
    }
    @ViewBuilder private func reviewed(_ r:WorkReport,expanded:Bool=false)->some View {
        let current=expanded && center.noteSummary(r)==nil && center.isCurrentReview(r.id) && center.hasInput(r.id)
        reportRow(r,expanded:current)
        if center.hasInput(r.id) && r.sceneID.isEmpty && !center.missing.contains(r.id) {
            ReviewMenu(center:center,report:r)
        }
        if current && !r.sceneID.isEmpty {
            OpenReview(center:center,report:center.ledger.compared(r),details:{sheet = .review(r)})
                .id(r.id)
        }
        if let name=center.suggestedPlanTitle(r) {
            HStack{
                Text("用「"+name+"」作为项目名称").lineLimit(2).truncationMode(.middle)
                Spacer()
                Button("建项目并续写"){launch(r.sceneID,r)}.fixedSize()
            }.padding(12).background(pine.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
        }
        Divider()
    }
    @ViewBuilder private var content:some View {
        if section==0 {
            let rows=reports
            let count=query.isEmpty ? rows.prefix{center.openedKeys.contains($0.id)}.count:0
            if showExample && !center.loading {FirstReview()}
            if count>0 {
                title(count==1 ? "本次核对":"本次核对 · "+String(count)+" 份")
                ForEach(rows.prefix(count)){r in reviewed(r,expanded:count==1)}
            }
            if let source=center.noteSource,query.isEmpty,rows.contains(where:{$0.id==source.id}){
                NoteSuggestions(center:center,report:source)
            }
            if let item=todo.first(where:{!$0.done && !center.waiting($0) && $0.sourceMissing != true}) {
                HStack{title("下一件事");Spacer();Button("全部待办"){section=1}.buttonStyle(.plain).foregroundStyle(pine)}
                taskLine(item)
                Divider()
            }
            HStack{
                if rows.count>count || !query.isEmpty {title(count==0 ? "最近核对":"其他记录")}
                Spacer()
                if rows.count>4 || !query.isEmpty {
                    TextField("搜索文件或场景",text:$query).textFieldStyle(.roundedBorder).frame(width:160)
                }
            }
            if rows.isEmpty && (selected != nil || !query.isEmpty) {
                Text(query.isEmpty ? "拖入 Word、PDF、文本或截图开始核对。":"没有匹配的核对记录。")
                    .foregroundStyle(muted).padding(.top,6)
            }
            if count==0,let first=rows.first {reviewed(first)}
            if let selected,query.isEmpty {
                ForEach(center.writing){skill in
                    let scene=skill.id==Skill.standardPlan.id ? "plan":skill.id.uuidString
                    if rows.prefix(count==0 ? rows.count:count).contains(where:{$0.sceneID==scene}) ||
                        (count==0 && center.ledger.draft(selected.id,skill.id) != nil) {
                        documentRow(skill,project:selected)
                    }else if count==0 {
                        Button{
                            launch(scene,nil)
                        }label:{Label("撰写"+skill.name,systemImage:"square.and.pencil")}
                        .buttonStyle(.plain).foregroundStyle(pine).padding(.vertical,6)
                    }
                }
            }
            ForEach(rows.dropFirst(max(count,1))){r in reportRow(r);Divider()}
            if selected==nil && query.isEmpty {
                DisclosureGroup("浏览全部场景",isExpanded:$showScenes){
                    ForEach(center.scenes){ s in
                        HStack{
                            Image(systemName:"checklist").foregroundStyle(pine)
                            Text(s.name).lineLimit(1)
                            Spacer()
                            Text("\(s.checks.count) 项要求").foregroundStyle(muted)
                            let writing=s.id=="plan" || center.writing.contains{$0.id.uuidString==s.id}
                            Button(writing ? "开始写作":"开始指导"){launch(s.id,nil)}
                        }.frame(minHeight:32)
                    }
                }.padding(.top,10).foregroundStyle(muted)
            }
        }else if section==1 {
            HStack{
                title("待办 · \(todo.filter{!$0.done}.count) 项未完成")
                Spacer()
                Button("添加待办"){sheet = .task(WorkTodo(project:center.selection ?? WorkTodo.personal,title:""))}
            }
            taskCapture
            if todo.isEmpty {Text("也可以按 ⌥ 空格，输入或说「十分钟后提醒我检查版本」。").foregroundStyle(muted)}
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
                        Text([center.projectName(e.project),e.source].filter{!$0.isEmpty}.joined(separator:" · "))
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
                WorkNotice(center:center)
                if !center.message.isEmpty {
                    ScrollView{Text(center.message).foregroundStyle(amber).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)}
                        .scrollBounceBehavior(.basedOnSize).frame(height:min(80,CGFloat(center.message.components(separatedBy:"\n").count)*22+6))
                        .padding(.horizontal,26).padding(.top,8)
                }
                if let alert=center.alert {
                    HStack {
                        Button{sheet = .task(alert)}label:{
                            Label((center.alertEarly ? "即将到期 · ":"已到期 · ")+alert.title,systemImage:"bell.fill").lineLimit(1)
                        }.buttonStyle(.plain)
                        Spacer()
                        if center.alertCount>1 {Text("共 "+String(center.alertCount)+" 项").font(.caption)}
                        if !center.alertEarly {Button("一小时后提醒"){center.acknowledge(alert,delay:true)}}
                        Button(center.alertEarly ? "到期再提醒":"知道了"){center.acknowledge(alert)}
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
                    FollowButton(follow:center.follow)
                }.padding(.horizontal,26)
                Divider()
                FollowBar(center:center,follow:center.follow)
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:7){content}.padding(.horizontal,26).padding(.vertical,17)
                }.id(center.intakeRequest)
            }.background(paper)
        }.frame(minWidth:820,minHeight:540).tint(pine)
        .overlay{
            if dropping {
                RoundedRectangle(cornerRadius:12).fill(pine.opacity(0.06)).strokeBorder(pine,style:StrokeStyle(lineWidth:2,dash:[7]))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .dropDestination(for:URL.self){urls,_ in
            guard !urls.isEmpty,urls.allSatisfy({$0.isFileURL}) else{return false}
            center.read(urls);return true
        } isTargeted:{dropping=$0}
        .onChange(of:center.intakeRequest){_,_ in query="";section=0}
        .onChange(of:center.selection){_,_ in query="";response="";section=0}
        .onChange(of:center.taskListRequest){_,_ in section=1}
        .onChange(of:center.alert?.id){_,_ in response=""}
        .onChange(of:section){_,_ in response=""}
        .task(id:response){
            guard !response.isEmpty else{return}
            try? await Task.sleep(nanoseconds:5_000_000_000)
            if !Task.isCancelled {response=""}
        }
        .sheet(item:$sheet,onDismiss:{
            if let source=copyAfterDismiss {
                copyAfterDismiss=nil
                launch(source.sceneID,source)
            }
        }){page in
            switch page{
            case .project(let p):ProjectForm(center:center,draft:p)
            case .task(let t):TaskForm(center:center,task:t)
            case .review(let r):ReportDetail(center:center,original:r,onDraft:{copyAfterDismiss=$0})
            }
        }
    }
}

// Show the result of a deliberate open next to the original evidence.
// Background refreshes update these rows without moving the user's selection.
private struct ReviewMenu:View {
    @ObservedObject var center:WorkCenter
    let report:WorkReport
    var body:some View {
        Menu(report.sceneID.isEmpty ? "选择核对标准":"换个标准"){
            ForEach(center.scenes){item in
                Button(item.name){center.checkOnce(report.id,scene:item.id)}
            }
        }.fixedSize().help("只核对这份材料，不归入项目")
    }
}
private struct CopyReview:View {
    let report:WorkReport
    @ViewState private var copied=false
    var body:some View {
        Button(copied ? "已复制":"复制清单"){
            NSPasteboard.general.clearContents()
            copied=NSPasteboard.general.setString(report.shareSummary,forType:.string)
        }.onChange(of:report.date){_,_ in copied=false}
    }
}
private struct OpenReview:View {
    @ObservedObject var center:WorkCenter
    let report:WorkReport
    let details:()->Void
    @ViewState private var expanded:String?
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            if report.checked>0 && report.issues.isEmpty {
                Label(report.partial ? "可见字段未发现问题":"已核对的字段未发现问题",systemImage:"checkmark.circle")
                    .foregroundStyle(pine)
            }
            ForEach(report.issues.prefix(3)){issue in
                VStack(alignment:.leading,spacing:6){
                    HStack(alignment:.firstTextBaseline,spacing:9){
                        Image(systemName:"exclamationmark.circle").foregroundStyle(amber)
                        Text(issue.field).fontWeight(.semibold)
                        Text(issue.kind == .empty ? "请补充这一项":issue.message)
                            .fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:0)
                    }
                    if let row=issue.line,let body=center.sampleText(report.id) {
                        Button{
                            expanded=expanded==issue.id ? nil:issue.id
                        }label:{
                            HStack{
                                Text(expanded==issue.id ? "收起上下文":issue.evidence)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                Image(systemName:expanded==issue.id ? "chevron.up":"chevron.down").font(.caption2)
                            }
                        }.buttonStyle(.plain).foregroundStyle(muted).padding(.leading,24)
                        if expanded==issue.id {SourceLines(source:body,line:row)}
                    }
                    if issue.kind == .conflict {
                        Text(issue.source).foregroundStyle(muted).textSelection(.enabled).padding(.leading,24)
                    }
                }.padding(.vertical,4)
            }
            HStack(spacing:14){
                Button(report.issues.count>3 ? "查看全部 "+String(report.issues.count)+" 项":"查看核对依据",action:details)
                    .foregroundStyle(pine)
                if report.checked>0 {CopyReview(report:report)}
                if center.isFollowing(report.id) {
                    Spacer()
                    Label("保存原件后自动复查",systemImage:"arrow.triangle.2.circlepath").foregroundStyle(muted)
                    Menu{
                        Button("在访达中显示"){center.revealSource(report.id)}
                        Button("停止复查"){center.stopFollowing(report.id)}
                    }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize()
                        .accessibilityLabel("原件与复查")
                }
            }.buttonStyle(.plain).font(.callout).padding(.vertical,4)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,5)
        .onChange(of:report.date){_,_ in expanded=nil}
    }
}

private struct FirstReview:View {
    @ViewState private var revised=false
    @ViewState private var expanded=false
    private func exampleRow(_ example:WorkExample,_ n:Int)->some View {
        let issue=example.report.issues.first{$0.line==n}
        return HStack(alignment:.top,spacing:12){
            Image(systemName:issue==nil ? "checkmark.circle.fill":"exclamationmark.circle")
                .font(.title3).foregroundStyle(issue==nil ? pine:amber).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4){
                Text(example.rows[n-1]).fontWeight(.medium)
                if let issue {
                    Text(issue.message).font(.callout).foregroundStyle(amber)
                }
            }
            Spacer()
            Text("第 "+String(n)+" 行").font(.caption).foregroundStyle(muted)
        }.frame(minHeight:37,alignment:.top)
    }
    private func disclosure(_ example:WorkExample)->some View {
        let review=example.report
        let status=review.issues.isEmpty ? "已核对 "+String(review.checked)+" 项":String(review.issues.count)+" 项待核对"
        let label=status+(expanded ? " · 收起全文":" · 查看全文")
        return DisclosureGroup(isExpanded:$expanded){
            Text(example.rows.joined(separator:"\n")).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,6)
        }label:{Text(label).foregroundStyle(pine)}
    }
    var body:some View {
        let example=WorkExample(revised:revised)
        VStack(alignment:.leading,spacing:20){
            VStack(spacing:9){
                Image(systemName:"doc.text.magnifyingglass").font(.system(size:33,weight:.regular)).foregroundStyle(pine)
                    .accessibilityHidden(true)
                Text("拖入文档，检查遗漏").font(.system(size:20,weight:.semibold))
                Text("按 ⌘V 粘贴截图做核对，或粘贴纪要提取待办。")
                    .foregroundStyle(muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            }.padding(.vertical,15).frame(maxWidth:.infinity)
            VStack(alignment:.leading,spacing:13){
                HStack{
                    Text("示例 · 温度记录仪测试").font(.headline)
                    Spacer()
                    Picker("示例版本",selection:$revised){
                        Text("原稿").tag(false)
                        Text("修改稿").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:154)
                }
                Divider()
                ForEach([5,6],id:\.self){n in
                    exampleRow(example,n)
                }
                disclosure(example)
            }.padding(18).background(pine.opacity(0.045),in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).stroke(line))
        }.padding(.bottom,4)
    }
}

private struct NoteSuggestions:View {
    @ObservedObject var center:WorkCenter
    let report:WorkReport
    var body:some View {
        let items=center.suggestedTasks(for:report)
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:10){
                Text("可跟进的事项").font(.headline)
                ForEach(items,id:\.line){action in
                    HStack(spacing:12){
                        VStack(alignment:.leading,spacing:4){
                            Text(action.title).fixedSize(horizontal:false,vertical:true)
                            let date=WorkLedger.parseDate(action.deadline).map{WorkTodo.timeLabel($0)} ?? (action.deadline.isEmpty ? "未设提醒":action.deadline+" · 未设提醒")
                            Text([action.owner,date,"第 "+String(action.line)+" 行"].filter{!$0.isEmpty}.joined(separator:" · "))
                                .foregroundStyle(muted).font(.caption)
                        }
                        Spacer()
                        Button(report.project==nil ? "记到个人待办":"记到项目待办"){center.keepNote(report,action)}
                            .help("单独记录这件事，之后可在待办中修改或移除。")
                    }
                }
            }.padding(15).background(pine.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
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
    @ViewState private var showRules=false
    private var editing:Bool {center.ledger.projects.contains{$0.id==draft.id}}
    var body:some View{
        VStack(alignment:.leading,spacing:15){
            Text(editing ? "项目要求":"新建项目").font(.title2.bold())
            TextField("项目名称，例如 星河兼容性测试",text:$draft.name).accessibilityLabel("项目名称")
            DisclosureGroup("编号与核对要求（可选）",isExpanded:$showRules){
                VStack(alignment:.leading,spacing:10){
                    TextField("项目编号，例如 XM-001",text:$draft.code).accessibilityLabel("项目编号")
                    Text("需要指定字段值时，每行写一条，例如「软件版本：v2.1」。").foregroundStyle(muted)
                    TextEditor(text:$rules).font(.body).padding(8).frame(height:108)
                        .overlay(RoundedRectangle(cornerRadius:7).stroke(line)).accessibilityLabel("项目字段要求")
                }.padding(.top,8)
            }
            if !error.isEmpty {Text(error).foregroundStyle(amber)}
            HStack{
                if editing {
                    Button("删除项目",role:.destructive){deleting=true}
                    .confirmationDialog("同时清除该项目的草稿、待办和核对记录，原始文件会保留。",isPresented:$deleting){
                        Button("删除项目和记录",role:.destructive){
                            if center.removeProject(draft.id){dismiss()}else{error=center.message}
                        }
                    }
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(editing ? "更新要求":"开始跟进"){save()}.keyboardShortcut(.defaultAction)
            }
        }.controlSize(.large).padding(25).frame(width:500).onAppear{
            showRules=editing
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
    private var existing:WorkTodo? {center.ledger.todos.first{$0.id==task.id}}
    private var exists:Bool {existing != nil}
    @ViewState private var warn=true
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("跟进待办").font(.title2.bold())
            Picker("所属项目",selection:$task.project){
                Text("个人待办").tag(WorkTodo.personal)
                ForEach(center.ledger.projects){p in Text(p.name).tag(p.id)}
            }.disabled(task.source != nil)
            if !task.evidence.isEmpty {Text(task.evidence).foregroundStyle(muted).textSelection(.enabled)}
            if center.waiting(task) {Text("原件暂时无法核对，提醒已暂停。手动保存后会按此处的时间提醒。").foregroundStyle(amber)}
            if task.sourceMissing==true {Text("原文已变化。保存后将作为手动待办继续提醒。").foregroundStyle(amber)}
            TextField("要跟进什么？",text:$task.title)
            TextField("负责人（选填）",text:$task.owner)
            Toggle("到期提醒",isOn:Binding(get:{task.due != nil},set:{task.due=$0 ? Date().addingTimeInterval(3600):nil}))
            if let due=task.due{
                DatePicker("截止时间",selection:Binding(get:{task.due ?? due},set:{task.due=$0}))
                Toggle("提前 30 分钟再提醒一次",isOn:$warn).disabled(due.timeIntervalSinceNow<=1800)
                Text("桐木运行时提醒，错过的提醒在下次启动时显示。").font(.caption).foregroundStyle(muted)
            }
            if !center.message.isEmpty {Text(center.message).foregroundStyle(amber).font(.callout)}
            HStack {
                if exists {Button("移除",role:.destructive){if center.removeTask(task){dismiss()}}}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    if existing?.due != task.due || (existing?.early != nil) != warn || task.sourceMissing==true {
                        task.reschedule(task.due,warn:warn)
                    }
                    task.sourceMissing=nil;task.timeUnclear=nil
                    if exists {task.manual=true}
                    if center.change({$0.changeTask(task)}) {dismiss()}
                }.keyboardShortcut(.defaultAction).disabled(task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).controlSize(.large).frame(width:455)
         .onAppear{if let existing {warn=existing.early != nil}}
    }
}

private struct ReportDetail:View {
    @ObservedObject var center:WorkCenter
    let original:WorkReport
    let onDraft:(WorkReport)->Void
    @ViewState private var contextLine:Int?
    @ViewState private var project:UUID?
    @ViewState private var scene=""
    @ViewState private var editing=false
    @ViewState private var adding=false
    @ViewState private var correcting=false
    @Environment(\.dismiss) private var dismiss
    private var report:WorkReport {
        center.ledger.compared(center.inbox.first{$0.id==original.id} ?? center.ledger.reports.first{$0.id==original.id} ?? original)
    }
    private var ready:Bool {center.hasInput(original.id)}
    @ViewBuilder private var assignment:some View {
        if center.missing.contains(report.id) {
            Text("暂时读不到原件。恢复后会自动复查，关联提醒已暂停。").foregroundStyle(amber)
        }else if ready && !correcting && center.inbox.contains(where:{$0.id==report.id}) {
            HStack {
                ReviewMenu(center:center,report:report)
                Text(report.reference ? "参考资料":"仅本次核对，不归档").foregroundStyle(muted)
                Spacer()
                if !report.reference {Button("归入项目…"){correcting=true}}
            }
        }else if report.reference {
            Label("参考资料，仅查看检查结果，不写入项目。",systemImage:"book").foregroundStyle(muted)
        }else if !correcting,let title=center.suggestedPlanTitle(report) {
            HStack{
                Text("用「"+title+"」作为项目名称").lineLimit(2).truncationMode(.middle)
                Spacer()
                Button("选已有项目"){correcting=true}
            }
        }else if ready && !correcting && !center.inbox.contains(where:{$0.id==report.id}) {
            HStack{
                Text(report.project.map(center.projectName) ?? "未归类").fontWeight(.medium)
                Text(report.reason).foregroundStyle(muted)
                Spacer()
                Button("更正归属"){correcting=true}
            }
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
                Button("取消"){correcting=false}
                Button("应用"){
                    center.classify(report.id,project:project,scene:scene)
                    if center.message.isEmpty {correcting=false}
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
                Text(current.title).font(.title2.bold()).lineLimit(1).truncationMode(.middle).help(current.title)
                Spacer()
                if !correcting && center.writing.contains(where:{center.canDraft(current,with:$0)}){
                    Button(current.project==nil ? "建项目并续写":"接着原文写"){onDraft(current);dismiss()}.help("带入这份材料中可用的内容，另存为项目草稿")
                }
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction)
            }
            if let note=center.noteSummary(current) {
                Text(note).foregroundStyle(pine)
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:16){
                        NoteSuggestions(center:center,report:current)
                        Text("原文").font(.headline)
                        Text(center.sampleText(current.id) ?? "").textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }else{
                Text((center.isCurrentReview(current.id) ? "原文 · ":"上次结果 · ")+current.scene+"   ·   "+current.summary).foregroundStyle(pine)
                assignment
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:12){
                        NoteSuggestions(center:center,report:current)
                        if current.partial {
                            HStack{
                                Text("仅检查可见字段。").foregroundStyle(muted)
                                if ready && current.id.hasPrefix("paste:"){
                                    Button("按完整文档查漏"){
                                        if center.inbox.contains(where:{$0.id==current.id}) && !current.sceneID.isEmpty {
                                            center.checkOnce(current.id,scene:current.sceneID,whole:true)
                                        }else{center.checkAsDocument(current.id)}
                                    }
                                }
                            }
                        }
                        if let actions=current.actions,!actions.isEmpty {
                            Text("识别到 "+String(actions.count)+" 条待办").font(.headline)
                            ForEach(actions,id:\.line){action in
                                VStack(alignment:.leading,spacing:4){
                                    Text(action.title)
                                    Text(["第 "+String(action.line)+" 行",action.owner.isEmpty ? "负责人待补":action.owner,action.deadline.isEmpty ? "日期待补":action.deadline].joined(separator:" · ")).font(.caption).foregroundStyle(muted)
                                }
                            }
                        }
                        if current.issues.isEmpty{
                            Text(current.checked==0 ? "请检查场景和字段格式。":"这些字段未发现规则内问题，仍需核对原件和专业结论。")
                                .padding(.vertical,14)
                        }
                        ForEach(current.issues){issue in
                            VStack(alignment:.leading,spacing:7) {
                                Label(issue.field+" · "+issue.message,systemImage:"exclamationmark.circle.fill")
                                    .foregroundStyle(amber).fontWeight(.medium)
                                if let row=issue.line,let body=center.sampleText(current.id),center.isCurrentReview(current.id) {
                                    Button{
                                        contextLine=contextLine==row ? nil:row
                                    }label:{
                                        Label(contextLine==row ? "收起上下文":"查看第 "+String(row)+" 行",systemImage:contextLine==row ? "chevron.down":"chevron.right")
                                    }.buttonStyle(.plain).foregroundStyle(pine)
                                    if contextLine==row {SourceLines(source:body,line:row)}
                                    else {Text(issue.evidence).textSelection(.enabled)}
                                }else{Text(issue.evidence).textSelection(.enabled)}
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
            }
            Divider()
            if !center.message.isEmpty && !correcting {Text(center.message).foregroundStyle(amber).font(.caption)}
            HStack{
                if center.isFollowing(current.id) {
                    if center.missing.contains(current.id) {
                        if center.ledger.files?[current.id] != nil {
                            Button("重新定位原件…"){dismiss();center.chooseFiles(replacing:current.id)}
                        }else{
                            Text("原件恢复后自动重试").foregroundStyle(muted)
                        }
                    }else{
                        let local=center.ledger.files?[current.id] != nil
                        Button("在访达中显示"){center.revealSource(current.id)}
                        Label(local ? "重启后继续复查":"本次打开期间自动复查",systemImage:"arrow.triangle.2.circlepath").foregroundStyle(pine)
                    }
                    Button("停止复查"){center.stopFollowing(current.id)}
                }
                Spacer()
                if current.checked>0 && center.isCurrentReview(current.id) {CopyReview(report:current)}
                Button("移除记录"){if center.forget(current.id){dismiss()}}
            }.font(.caption)
        }.padding(24).frame(width:660,height:520)
        .onAppear{project=current.project;scene=current.sceneID}
        .onChange(of:current.date){_,_ in contextLine=nil;scene=current.sceneID;project=current.project}
        .sheet(isPresented:$adding,onDismiss:{project=center.selection}){
            ProjectForm(center:center,draft:WorkProject(name:"",code:""))
        }
    }
}

private struct FollowButton:View {
    @ObservedObject var follow:WorkFollow
    var body:some View {
        if !follow.enabled {
            Button{follow.request(web:false)}label:{
                Label("跟随文档",systemImage:"eye")
            }.buttonStyle(.plain).foregroundStyle(pine)
            .help("在本机检查前台文档窗口，只记录核对统计，不保存画面。可随时停止。")
            Button{follow.request(web:true)}label:{
                Label("跟随网页",systemImage:"globe")
            }.buttonStyle(.plain).foregroundStyle(pine)
            .help("只在本机核对下一个前台浏览器窗口。切走或标题变化时停止。")
        }
    }
}

private struct FollowBar:View {
    @ObservedObject var center:WorkCenter
    @ObservedObject var follow:WorkFollow
    @ViewState private var details=false
    var body:some View {
        if follow.enabled || follow.denied || !follow.status.isEmpty {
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
                        Text(!follow.enabled ? "可随时重新开启。":follow.web ? "支持 Safari、Chrome、Edge、Firefox、Brave 和 Arc。离开窗口或标题变化即停止，不保存网页内容。":"只看前台的 Word、WPS、Pages、文本编辑、预览和 Notion。仅记录核对统计，不保存画面。")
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
                Button(follow.enabled ? "停止跟随":follow.denied ? "重试":"知道了"){
                    if follow.denied{follow.request(web:follow.web)}else{follow.stop()}
                }.foregroundStyle(pine)
            }.padding(.horizontal,26).padding(.vertical,11).background(pine.opacity(0.055))
            .sheet(isPresented:$details){
                if let snap=follow.snapshot {WindowReview(center:center,follow:follow,key:snap.window.key)}
            }
            .onChange(of:follow.snapshot?.window.key){_,_ in details=false}
        }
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

private struct WorkNotice:View {
    @ObservedObject var center:WorkCenter
    var body:some View {
        if let problem=center.storageProblem {
            HStack {
                Label(problem,systemImage:"exclamationmark.triangle")
                Spacer()
                Button("打开记录文件夹"){center.showStorage()}
            }.padding(12).background(amber.opacity(0.1))
        }else if !center.recoveryNotice.isEmpty {
            HStack {
                Label(center.recoveryNotice,systemImage:"checkmark.circle")
                Spacer()
                Button("知道了"){center.recoveryNotice=""}
            }.padding(12).background(pine.opacity(0.08))
        }
        if !center.undoTitle.isEmpty || !center.restoredTitle.isEmpty {
            HStack(spacing:16){
                VStack(alignment:.leading,spacing:4){
                    if !center.restoredTitle.isEmpty {
                        Label("已恢复"+center.restoredTitle,systemImage:"checkmark.circle").foregroundStyle(pine)
                    }
                    if !center.undoTitle.isEmpty {Text("已移除"+center.undoTitle)}
                }.lineLimit(1).truncationMode(.middle)
                Spacer()
                if !center.undoTitle.isEmpty {
                    Button("撤销"){center.undoRemoval()}.help("恢复"+center.undoTitle+" (⌘Z)")
                }
                Button{center.dismissUndo()}label:{Image(systemName:"xmark")}
                    .buttonStyle(.plain).accessibilityLabel("关闭撤销提示")
            }.padding(.horizontal,16).padding(.vertical,10).background(pine.opacity(0.08))
        }
    }
}

private struct SourceLines:View {
    let source:String
    let line:Int
    var rows:[String] {source.components(separatedBy:"\n")}
    var body:some View {
        let lines=rows
        return VStack(alignment:.leading,spacing:2){
            ForEach(lines.indices.filter{abs($0+1-line)<=2},id:\.self){i in
                HStack(alignment:.firstTextBaseline,spacing:10){
                    Text(String(i+1)).font(.caption.monospacedDigit()).foregroundStyle(muted).frame(width:38,alignment:.trailing)
                    Text(verbatim:lines[i].replacingOccurrences(of:"\t",with:"  ·  ")).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                }.padding(.vertical,5).padding(.trailing,8)
                 .background(i+1==line ? amber.opacity(0.13):Color.clear,in:RoundedRectangle(cornerRadius:5))
            }
        }
    }
}
