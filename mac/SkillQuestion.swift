import SwiftUI

// Keep draft questions out of conversation history and screen observation.
@MainActor final class SkillQuestion:ObservableObject {
    @Published var visible=false
    @Published var question=""
    @Published var busy=false
    @Published var answer=""
    @Published var warning=""
    private var ticket=UUID()
    private var reader:Task<SkillContext,Error>?
    private var checker:LocalChecker?
    func cancel(){
        ticket=UUID()
        reader?.cancel();reader=nil
        checker?.interruptReply();checker?.close();checker=nil
        busy=false
    }
    func clear(){
        cancel();answer="";warning=""
    }
    func ask(_ draft:Skill){
        clear()
        let skill=draft.prepared(),id=ticket
        let text=question.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.count<=500 else{warning="问题请控制在 500 字以内";return}
        busy=true
        let job=Task.detached(priority:.userInitiated){try SkillContext.read(skill)}
        reader=job
        Task { [weak self] in
            do {
                let doc=try await job.value
                guard let self,self.ticket==id else{return}
                self.reader=nil
                let prompt=text.isEmpty ? "按顺序简述各步骤要做什么，结合附件指出关键内容和注意事项。":text
                let payload=try doc.payload(question:prompt)
                self.warning=doc.warnings.joined(separator:" · ")
                let worker=LocalChecker(requestTimeout:70)
                self.checker=worker
                worker.submit(payload){ [weak self] result in
                    worker.close()
                    guard let self,self.ticket==id else{return}
                    self.checker=nil;self.busy=false
                    self.answer=result?.answer ?? "未能读取技能，请检查本地模型或缩短资料后重试。"
                }
            }catch{
                guard let self,self.ticket==id else{return}
                self.busy=false;self.warning=error.localizedDescription
            }
        }
    }
}

struct SkillQuestionView:View {
    @ObservedObject var ai:SkillQuestion
    let draft:Skill
    @FocusState private var focused:Bool
    private var response:AttributedString {
        var result=(try? AttributedString(markdown:ai.answer,
            options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(ai.answer)
        // Model output may contain untrusted file or web links.
        result.link=nil
        return result
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            HStack(spacing:10){
                Image(systemName:"sparkles").foregroundStyle(.secondary)
                TextField("问当前技能和附件，留空可总结全部步骤",text:$ai.question)
                    .textFieldStyle(.plain).focused($focused).onSubmit{if !ai.busy {ai.ask(draft)}}
                if ai.busy {
                    ProgressView().controlSize(.small)
                    Button("停止"){ai.cancel()}
                }else{
                    Button(ai.question.isEmpty ? "总结":"提问"){ai.ask(draft)}
                        .disabled(draft.prepared().steps.isEmpty)
                }
                Button{ai.clear();ai.visible=false}label:{Image(systemName:"xmark")}
                    .buttonStyle(.plain).accessibilityLabel("关闭技能问答")
            }
            if !ai.answer.isEmpty || !ai.warning.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:7){
                        if !ai.answer.isEmpty {Text(response).lineSpacing(4)}
                        if !ai.warning.isEmpty {Text(verbatim:ai.warning).font(.caption).foregroundStyle(.secondary)}
                    }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:150)
            }else{
                Text(ai.busy ? "正在本机解读步骤和附件…":"仅在提问时读取当前技能，资料留在本机。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(14).background(Color.accentColor.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
         .padding(.horizontal,24).padding(.top,12)
         .onAppear{focused=true}
    }
}
