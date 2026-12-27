import Foundation

// A self-contained, fictional record. The two versions go through the same
// inspection path as an import, without entering the inbox, projects or history.
struct WorkExample {
    let report:WorkReport
    let rows:[String]
    init(revised:Bool) {
        let scene=WorkScene(id:"example",name:"测试记录",keywords:[],checks:[
            "产品名称","软件版本","测试环境","预期结果","实际结果","证据编号"
        ].map{WorkCheck(label:$0,source:"示例要求",advice:"")})
        let body=[
            "产品名称：温度记录仪","软件版本：v2.1","测试环境：室温 23 ℃","预期结果：偏差小于 1 ℃",
            revised ? "实际结果：测得偏差 0.2 ℃":"实际结果：通过",
            revised ? "证据编号：E-017":"证据编号：待补充"
        ]
        let input=WorkInput(key:"example",title:"示例 · 测试记录",text:body.joined(separator:"\n"),historical:true)
        report=WorkReview.inspect(input,scenes:[scene],projects:[])
        rows=body
    }
}
