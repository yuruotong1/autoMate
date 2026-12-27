import SwiftUI
import UniformTypeIdentifiers

// A writing session edits a separate document. Source notes and example
// answers are visible alongside the draft but never copied into its body.
struct WritingView:View {
    @ObservedObject var draft:WritingDraft
    let external:()->Void
    var back:(()->Void)?=nil
    @StateObject private var review=SkillQuestion()
    @FocusState private var focus:String?
    private final class Display:ObservableObject {
        @Published var note=""
        @Published var last:String?
        @Published var links=[NotionReference]()
    }
    @StateObject private var ui=Display()
    private let green=Color(red:0.04,green:0.43,blue:0.33)
    private let rust=Color(red:0.73,green:0.27,blue:0.14)
    private var step:Step {draft.skill.steps[draft.index]}
    private var fields:[WritingField] {step.writing ?? []}
    private var active:WritingField? {
        fields.first{$0.label==(focus ?? ui.last)} ?? fields.first{draft.advice(step,$0) != nil} ?? fields.first
    }
    private func select(_ position:Int){
        guard draft.skill.steps.indices.contains(position) else{return}
        focus=nil;ui.last=nil;ui.note="";review.clear()
        draft.index=position
    }
    private func export(_ format:DraftFormat){
        let file=NSSavePanel()
        let prefix=draft.project.map{($0.code.isEmpty ? $0.name:$0.code)+" "} ?? ""
        let name=(prefix+draft.skill.name).replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-")
        file.nameFieldStringValue=String(name.prefix(64))+" 草稿."+format.rawValue
        if let type=UTType(filenameExtension:format.rawValue) {file.allowedContentTypes=[type]}
        file.allowsOtherFileTypes=false
        file.canCreateDirectories=true
        guard file.runModal() == .OK,let url=file.url else{return}
        do{
            try draft.export(format,to:url)
            ui.note="已导出 "+format.rawValue.uppercased()
        }catch DraftExportFailure.original{ui.note="请选择新文件名，保留原件"}
        catch{ui.note="未能导出，请重试"}
    }
    private func ask(){
        review.question="只检查「"+step.name+"」中的本次草稿。括号内是写作要点，并非已写内容。优先指出一个缺漏，问作者一个能补足该缺漏的具体问题。直接用两句中文回答，不要开场、复述或代写，不添加任何未经提供的事实和结论。"
        review.ask(draft.reviewSkill())
    }
    private var toolbar:some View {
        HStack(spacing:14){
            if let back {
                Button(action:back){Image(systemName:"chevron.left")}.accessibilityLabel("返回工作台").help("返回工作台")
            }
            Text(verbatim:draft.skill.name).font(.system(size:18,weight:.semibold)).lineLimit(1)
            Text(ui.note.isEmpty ? draft.saveStatus:ui.note).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(action:external){Label("在其他应用写",systemImage:"rectangle.on.rectangle")}
                .help("开始看屏指导，在 Word 或 Notion 中按同名字段撰写。需要录屏权限。")
            Divider().frame(height:16)
            Button("复制全文"){
                NSPasteboard.general.clearContents()
                ui.note=NSPasteboard.general.setString(draft.markdown,forType:.string) ? "已复制":"未能复制"
            }
            Menu("导出草稿"){
                Button("Word 文档 (.docx)"){export(.word)}
                Button("Markdown (.md)"){export(.markdown)}
            }.fixedSize().menuStyle(.borderlessButton).foregroundStyle(green)
        }.padding(.horizontal,24).frame(height:62)
    }
    private var chapters:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:8){
                ForEach(Array(draft.skill.steps.enumerated()),id:\.element.id){index,item in
                    let selected=index==draft.index
                    Button{select(index)}label:{
                        Text(verbatim:item.name).font(.system(size:13,weight:selected ? .semibold:.regular))
                            .foregroundStyle(selected ? green:Color.secondary)
                            .padding(.horizontal,12).frame(height:31)
                            .background(selected ? green.opacity(0.10):.clear,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    private func fieldEditor(_ item:Step,_ field:WritingField)->some View {
        let value=Binding<String>(get:{draft.text(item,field)},set:{text in
            draft.edit(text,step:item,field:field)
            ui.note=""
            if review.busy || !review.answer.isEmpty || !review.warning.isEmpty {review.clear()}
        })
        let picked=active?.label==field.label
        let empty=value.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let short=field.label=="方法名称"
        return VStack(alignment:.leading,spacing:7){
            HStack(spacing:7){
                Text(verbatim:field.label).font(.system(size:14,weight:.semibold))
                if draft.origin(item,field) != nil {
                    Text("已带入").font(.caption).foregroundStyle(green)
                }
                if !empty {
                    if draft.advice(item,field)==nil {
                        Image(systemName:"pencil.line").foregroundStyle(green).help("已写入草稿")
                    }else{Text("建议补充").font(.caption).foregroundStyle(rust)}
                }
            }
            ZStack(alignment:.topLeading){
                if empty {
                    Text(short ? "填写本项目的方法全称":"在这里写"+field.label+"…")
                        .font(.system(size:14)).foregroundStyle(.tertiary)
                        .padding(.horizontal,13).padding(.top,10).allowsHitTesting(false)
                }
                TextEditor(text:value).font(.system(size:14)).lineSpacing(3)
                    .scrollContentBackground(.hidden).padding(.horizontal,8).padding(.vertical,8)
                    .accessibilityLabel(field.label).focused($focus,equals:field.label)
            }.frame(height:short ? 50:108)
                .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(picked ? green.opacity(0.8):Color.secondary.opacity(0.23),lineWidth:picked ? 1.5:1).allowsHitTesting(false))
        }
    }
    private var paper:some View {
        VStack(alignment:.leading,spacing:14){
            chapters
            ScrollViewReader{reader in
              ScrollView {
                VStack(alignment:.leading,spacing:19){
                    if draft.copiedCount>0 {
                        Label("已从原文带入 "+String(draft.copiedCount)+" 项，编辑只改项目草稿",systemImage:"doc.on.doc")
                            .font(.callout).foregroundStyle(green)
                    }
                    Text(verbatim:step.desc).foregroundStyle(.secondary).lineSpacing(3)
                        .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                    ForEach(fields,id:\.label){field in fieldEditor(step,field).id(field.label)}
                }.padding(.trailing,8)
              }.id(step.id)
               .onChange(of:focus){_,label in
                    if let label {reader.scrollTo(label,anchor:.center)}
               }
            }
            HStack(spacing:12){
                Text("已写 \(draft.completed) / \(draft.total) 项").font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary).help("只统计初步填入的内容，不代表通过审核")
                Spacer()
                if draft.index>0 {Button("上一章"){select(draft.index-1)}}
                if draft.index+1<draft.skill.steps.count {
                    Button("下一章 →"){select(draft.index+1)}.tint(green)
                }else if draft.completed<draft.total {
                    Button("查看待补项"){
                        for (i,item) in draft.skill.steps.enumerated(){
                            if let field=item.writing?.first(where:{draft.advice(item,$0) != nil}){
                                select(i);ui.last=field.label
                                DispatchQueue.main.async {focus=field.label}
                                break
                            }
                        }
                    }
                }
            }.padding(.trailing,8)
        }.padding(.leading,26).padding(.trailing,18).padding(.vertical,20)
    }
    private var coach:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                Label("写作提示",systemImage:"lightbulb").foregroundStyle(green).font(.system(size:14,weight:.semibold))
                if let field=active {
                    VStack(alignment:.leading,spacing:8){
                        Text(verbatim:field.label).font(.system(size:18,weight:.semibold))
                        if let source=draft.origin(step,field) {
                            Text("来自 "+source).font(.callout).foregroundStyle(green).textSelection(.enabled)
                        }else if let rule=draft.requirement(field),draft.advice(step,field)?.contains(rule.expected) != true {
                            Text("项目要求 · "+rule.expected).font(.callout).foregroundStyle(green).textSelection(.enabled)
                        }
                        let advice=draft.advice(step,field)
                        if let conflict=draft.discrepancy(step,field),conflict != advice {
                            Text(verbatim:conflict).foregroundStyle(rust).textSelection(.enabled)
                        }
                        Text(verbatim:advice ?? field.prompt).lineSpacing(4)
                            .foregroundStyle(advice != nil && !draft.text(step,field).isEmpty ? rust:Color.primary)
                    }
                    if let sample=field.example,!sample.isEmpty {
                        VStack(alignment:.leading,spacing:7){
                            Text("往期示例 · 仅供参考").font(.caption).foregroundStyle(green)
                            Text(verbatim:sample).lineSpacing(3)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(13)
                        .background(green.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                    }
                }
                if !step.files.isEmpty {
                    VStack(alignment:.leading,spacing:3){
                        Text("参考资料").foregroundStyle(.secondary).font(.caption)
                        ForEach(step.files,id:\.self){path in
                            StepMaterial(url:URL(fileURLWithPath:path),remove:nil)
                        }
                    }
                }
                if !ui.links.isEmpty {
                    VStack(alignment:.leading,spacing:7){
                        Text("Notion 原文").foregroundStyle(.secondary).font(.caption)
                        ForEach(ui.links){link in
                            Link(destination:link.url){
                                HStack(alignment:.firstTextBaseline,spacing:6){
                                    Image(systemName:"arrow.up.right").font(.caption)
                                    Text(verbatim:link.title).lineLimit(2).multilineTextAlignment(.leading)
                                }
                            }.help(link.title)
                        }
                    }
                }
                Divider()
                if LocalChecker.hasModel {
                    if review.busy {
                        HStack{ProgressView().controlSize(.small);Text("正在本机检查…");Spacer();Button("停止"){review.cancel()}}
                    }else{
                        Button(action:ask){Label("帮我看看这一章",systemImage:"sparkles")}
                            .disabled(!fields.contains{!draft.text(step,$0).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty})
                    }
                    if !review.answer.isEmpty {Text(verbatim:review.answer).lineSpacing(3).textSelection(.enabled)}
                    if !review.warning.isEmpty {Text(verbatim:review.warning).foregroundStyle(rust)}
                    Text("只检查本章草稿和写作要点。旧案例不参与检查。").font(.caption).foregroundStyle(.secondary)
                }else{
                    let pending=fields.filter{draft.advice(step,$0) != nil}
                    Text(pending.isEmpty ? "本章已初步填写":"本章待补充 · "+String(pending.count)+" 项").font(.headline)
                    ForEach(pending,id:\.label){field in
                        Button(field.label){focus=field.label;ui.last=field.label}
                    }
                    Text("按字段要求检查，请自行复核专业结论。").font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(22)
        }.frame(width:286).background(Color(nsColor:.windowBackgroundColor))
    }
    var body:some View {
        VStack(spacing:0){
            toolbar
            Divider()
            HStack(spacing:0){paper;Divider();coach}
        }.tint(green).background(Color(nsColor:.textBackgroundColor))
         .onAppear{
            if let field=draft.initialFocus {
                ui.last=field
                DispatchQueue.main.async{focus=field}
            }
         }
         .task(id:step.id){
            let current=step
            ui.links=[]
            let links=await Task.detached{NotionReference.links(in:current)}.value
            if !Task.isCancelled {ui.links=links}
         }
         .onChange(of:focus){_,label in if let label {ui.last=label}}
         .onDisappear{review.clear();draft.flush()}
    }
}
