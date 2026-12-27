import Foundation

@main
struct WorkspaceTests {
    static func main() throws {
        let now=WorkLedger.parseDate("2027-03-01 10:10")!
        for (text,title,when) in [
            ("明天下午三点提醒我交报告","交报告","2027-03-02 15:00"),
            ("帮我记一下，明天上午九点半核对项目","核对项目","2027-03-02 09:30"),
            ("请提醒我十分钟后关掉烘箱","关掉烘箱","2027-03-01 10:20"),
            ("半小时后提醒我联系小周","联系小周","2027-03-01 10:40"),
            ("提醒我下周二下午三点一刻核对附件","核对附件","2027-03-09 15:15"),
            ("2027-03-25 14:30提醒我补件","补件","2027-03-25 14:30"),
            ("提醒我 2027年3月4日 16：30 审核","审核","2027-03-04 16:30"),
            ("明天提醒我发申请","发申请","2027-03-02 17:00"),
            ("提醒我后天晚上八点复核","复核","2027-03-03 20:00"),
            ("提醒我今天下午2点20分看记录","看记录","2027-03-01 14:20")
        ]{
            let request=TaskIntent.parse(text,now:now)
            precondition(request?.title==title && request?.due==WorkLedger.parseDate(when),"\(text) -> \(String(describing:request))")
        }
        precondition(TaskIntent.parse("20 秒后提醒我测试",now:now)?.due==now.addingTimeInterval(20))
        precondition(TaskIntent.parse("20秒后提醒我测试",now:now)?.due==now.addingTimeInterval(20))
        precondition(TaskIntent.parse("明天提醒我",now:now)?.title.isEmpty==true)
        for text in ["不要提醒我明天开会","怎么提醒我提交报告","有人提醒我明天上班","看看当前页面"]{
            precondition(TaskIntent.parse(text,now:now)==nil)
        }
        for text in ["提醒我昨天交材料","提醒我今天九点开会","提醒我明天下午打电话","提醒我明天25点开会","提醒我明天12:95提交","提醒我每天三点开会","提醒我2027-02-31复核"]{
            let r=TaskIntent.parse(text,now:now)
            precondition(r?.due==nil && r?.needsTime==true,text)
        }
        print("PASS personal task grammar, relative time, weekdays, ambiguous dates and negations")
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("work.json")
        defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        var ledger=try WorkLedger.load(url)
        let a=WorkProject(name:"柏木试验",code:"PR-12",rules:[
            WorkCheck(label:"软件版本",source:"送检单第 3 项",advice:"以送检单为准",expected:"v2")
        ])
        let b=WorkProject(name:"海棠评估",code:"PR-123")
        try ledger.setProject(a);try ledger.setProject(b)
        do { try ledger.setProject(WorkProject(name:"其他项目",code:"pr-12"));fatalError() } catch WorkLedger.Error.duplicate {}
        func required(_ fields:[String])->[WorkCheck] {
            fields.map{WorkCheck(label:$0,source:"检查单 · "+$0,advice:"请查看原件")}
        }
        let scenes=[WorkScene.plan,
                    WorkScene(id:"test",name:"测试记录预审",keywords:["测试记录"],checks:required(["产品名称","软件版本","实际结果","证据编号"])),
                    WorkScene(id:"meeting",name:"会议纪要",keywords:[],checks:required(["待办事项","负责人","截止日期"]))]
        func audit(_ title:String,_ body:String,partial:Bool=false) -> WorkReport {
            WorkReview.inspect(WorkInput(key:title,title:title,text:body,partial:partial),scenes:scenes,projects:ledger.projects,binding:ledger.bindings[title])
        }
        let input="**产品名称**：测试设备\n软件版本：v1\n实际结果：通过\n证据编号：待补充"
        let r=audit("PR-12 测试记录",input)
        precondition(r.project==a.id && r.issues.map(\.kind)==[.mismatch,.weak,.empty])
        precondition(r.issues[0].source=="送检单第 3 项" && r.issues[0].line==2)
        precondition(ledger.record(r) && !ledger.record(r))
        let second=audit("PR-123 测试记录",input)
        precondition(second.project==b.id && second.issues.count==2)
        precondition(audit("PR-12 记录","项目编号：PR-123\n"+input).project==nil)
        precondition(audit("PR-123 历史样例",input).canRecord==false)
        let partial=audit("PR-12 测试记录","实际结果：",partial:true)
        precondition(partial.checked==1 && partial.issues[0].kind == .empty)
        precondition(audit("PR-12 测试记录","",partial:true).canRecord==false)
        precondition(audit("文字","负责人：小明").sceneID=="")
        precondition(audit("PR-12","方法名称：方法甲\n需求与缺口：现状\n适用范围：").sceneID=="plan")
        let form=audit("记录","项目编号\tPR-123\t项目名称\t海棠评估\n| 产品名称 | 试验机 | 软件版本 | v3 |\n实际结果\t通过\t证据编号\t【待补充】")
        precondition(form.project==b.id && form.fields["软件版本"]=="v3" && form.issues.map(\.line)==[3,3])
        let sections=audit("方法开发计划书","## 1.1 方法名称\n样品测量\n\n二、检测参数\n1.5 mm，使用量具\n（三）验证设计\n\n四、其他\n未知内容")
        precondition(sections.fields["方法名称"]=="样品测量" && sections.lines["方法名称"]==2)
        precondition(!sections.issues.contains{$0.field=="检测参数"} && sections.issues.contains{$0.field=="验证设计" && $0.line==6})
        let split=audit("方法开发计划书","方法名称\n另一列文本",partial:true)
        precondition(split.checked==0)
        print("PASS numbered plan headings, decimal values, empty sections, four-column form rows and OCR isolation")
        let unknown=audit("计划书","方法名称：方法甲\n适用范围：范围")
        precondition(unknown.project==nil && !ledger.record(unknown))
        ledger.assign(unknown.id,to:WorkBinding(project:a.id,scene:"plan"))
        let first=audit("计划书","方法名称：方法甲\n适用范围：范围")
        precondition(first.project==a.id && ledger.record(first))
        precondition(audit("计划书","项目编号：PR-123\n方法名称：另一项目").project==nil)
        let other=audit("PR-123 方法开发计划书","方法名称：方法乙")
        precondition(ledger.record(other))
        precondition(!ledger.compared(first).issues.contains{$0.kind == .conflict})
        let variant=audit("PR-12 方法开发计划书","| 方法名称 | 方法丙 |")
        precondition(ledger.record(variant))
        precondition(ledger.compared(first).issues.contains{$0.kind == .conflict})
        let fixed=audit(variant.title,"方法名称：方法甲")
        precondition(ledger.record(fixed))
        precondition(!ledger.compared(first).issues.contains{$0.kind == .conflict})
        print("PASS 3 scenes, overlapping IDs, reference isolation, corrections, source lines, partial scope, cross-check")
        let minutes=audit("会议纪要","项目名称：海棠评估\n负责人：小周\n待办事项：提交材料\n截止日期：2024年10月1日")
        precondition(minutes.project==b.id && ledger.record(minutes))
        precondition(ledger.todos.count==1 && ledger.todos.first!.needsAlert(Date()))
        precondition(WorkLedger.parseDate("2024-02-30")==nil && WorkLedger.parseDate("下周四")==nil)
        try ledger.save(url)
        ledger=try WorkLedger.load(url)
        precondition(ledger.projects==[a,b] && ledger.reports.count==5 && ledger.todos[0].owner=="小周")
        precondition(audit("计划书","方法名称：方法甲").project==a.id)
        var todo=ledger.todos[0];todo.done=true;ledger.changeTask(todo)
        precondition(!ledger.record(minutes) && !ledger.todos[0].needsAlert(Date()))
        let lines="| 待办事项 | 负责人 | 截止日期 |\n|---|---|---|\n| 核对印章 | 小陈 | 2027-03-04 |\n| 交材料 | 小李 | 2027-03-03 |"
        let blank=audit("PR-123 会议纪要空表","| 待办事项 | 负责人 | 截止日期 |\n| --- | --- | --- |")
        precondition(blank.actions==nil && blank.fields["待办事项"]==nil)
        let multi=audit("PR-123 会议纪要表格",lines)
        precondition(multi.actions?.count==2 && multi.issues.isEmpty && multi.checked==6)
        precondition(ledger.record(multi) && ledger.todos.count==3)
        var manual=ledger.todos.first{$0.title=="交材料"}!
        manual.manual=true;manual.sourceTitle=manual.title;manual.title="手动名称";ledger.changeTask(manual)
        let changed=audit(multi.title,lines.replacingOccurrences(of:"2027-03-04",with:"2027-03-09").replacingOccurrences(of:"小李",with:"小刘"))
        precondition(ledger.record(changed) && ledger.todos.count==3)
        precondition(ledger.todos.first{$0.title=="核对印章"}?.due==WorkLedger.parseDate("2027-03-09"))
        precondition(ledger.todos.first{$0.title=="手动名称"}?.owner=="小李")
        let removed=ledger.todos.first{$0.title=="核对印章"}!
        ledger.removeTask(removed)
        try ledger.save(url);ledger=try WorkLedger.load(url)
        precondition(ledger.record(multi) && ledger.todos.count==2)
        let repetitive="待办事项：汇报\n负责人：小周\n截止日期：2027-03-05\n待办事项：复核\n截止日期：下周二"
        let groups=audit("PR-123 会议纪要分组",repetitive)
        precondition(groups.actions?.count==2 && groups.issues.count==2 && groups.actions?[1].owner=="")
        precondition(ledger.record(groups) && !ledger.record(groups))
        let missing=audit(groups.title,"待办事项：汇报\n负责人：小陈\n截止日期：")
        precondition(ledger.record(missing))
        precondition(ledger.todos.first{$0.title=="汇报"}?.owner=="小陈" && ledger.todos.first{$0.title=="汇报"}?.due==nil)
        precondition(ledger.todos.first{$0.title=="复核"}?.sourceMissing==true)
        let ambiguous=audit("PR-123 会议纪要歧义",repetitive.replacingOccurrences(of:"复核",with:"汇报"))
        precondition(ambiguous.actions?.isEmpty==true)
        let duplicateOwner=audit("PR-123 会议纪要多负责人","待办事项：审核\n负责人：甲\n负责人：乙")
        precondition(duplicateOwner.actions==nil)
        let partialMulti=audit("PR-123 会议纪要片段",lines,partial:true)
        precondition(ledger.record(partialMulti) && !ledger.todos.contains{$0.source==partialMulti.id})
        print("PASS task rows, multiple owners, date changes, missing data, manual renames, suppression and partial scope")
        ledger.remove(b.id)
        precondition(ledger.todos.isEmpty && !ledger.events.contains{$0.project==b.id})
        try Data("broken".utf8).write(to:url)
        do{ _=try WorkLedger.load(url); fatalError() }catch WorkLedger.Error.damaged{}
        print("PASS persistent projects, tasks, deadlines, no duplicate reminders, corrupt store guard")
    }
}
