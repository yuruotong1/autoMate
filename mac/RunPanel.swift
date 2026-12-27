import SwiftUI

struct RunPanel:View {
    @ObservedObject var run:SkillRun
    let stop:()->Void
    let paste:()->Void
    static let size=CGSize(width:350,height:192)
    private let green=Color(red:0.04,green:0.43,blue:0.33)
    private var finished:Bool {run.phase == .finished}
    private var statusColor:Color {
        run.phase.active || finished ? green:Color(red:0.64,green:0.34,blue:0.04)
    }
    private var header:some View {
        HStack(spacing:7){
            Image(systemName:finished ? "checkmark.circle.fill":run.demo ? "graduationcap.fill":run.capturing ? "eye.fill":"square.stack.fill")
                .foregroundStyle(statusColor)
            Text(verbatim:run.skill.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
            Spacer(minLength:3)
            Text("\(run.index+1) / \(run.skill.steps.count)").font(.system(size:12,weight:.medium).monospacedDigit()).foregroundStyle(.secondary)
            if run.phase.active {
                Button{run.pause()}label:{Image(systemName:"pause.fill").frame(width:22,height:23)}
                    .help("暂停指导  ⌥ 空格").accessibilityLabel("暂停")
            }
            Button(action:stop){
                Image(systemName:"xmark").frame(width:23,height:23)
                    .background(.quaternary,in:Circle())
            }.help("结束指导并停止看屏").accessibilityLabel("结束指导")
        }.frame(height:26)
    }
    private var footer:some View {
        HStack(spacing:10){
            if run.phase == .thinking {ProgressView().controlSize(.mini)}
            else{Circle().fill(statusColor).frame(width:6,height:6)}
            Text(run.demo && run.phase == .watching ? "跟着红圈操作":run.phase.label).foregroundStyle(statusColor)
            if run.partial {Image(systemName:"doc.badge.ellipsis").help("部分附件内容未读取")}
            Spacer(minLength:0)
            if finished {Button("完成",action:stop)}
            else if run.phase == .paused {Button("继续"){run.resume()}}
            else if !run.demo {
                if run.phase == .screenAccess || run.phase == .failed {
                    if run.phase == .screenAccess {Button("去设置"){run.openSettings()}}
                    Button(action:paste){Image(systemName:"doc.on.clipboard")}.help("粘贴截图核对").accessibilityLabel("粘贴截图核对")
                    Button("重试"){run.resume()}
                }
                if run.index>0 {Button("上一步"){run.previous()}.foregroundStyle(.secondary)}
                if run.phase != .advancing {
                    Button(run.index+1==run.skill.steps.count ? "完成":"下一步"){run.next()}
                        .help("手动切换步骤")
                }
            }
        }.font(.system(size:12,weight:.medium)).foregroundStyle(green).frame(height:24)
    }
    private var instructions:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:5){
                let step=run.step
                Text(verbatim:finished ? "全部步骤已结束":step.name.isEmpty ? "查看本步附件":step.name)
                    .font(.system(size:16,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                if !run.hint.isEmpty {
                    Text(verbatim:run.hint).lineSpacing(2).foregroundStyle(statusColor)
                        .fixedSize(horizontal:false,vertical:true)
                }
                if !finished {
                    if !step.desc.isEmpty && step.desc != run.hint {
                        Text(verbatim:step.desc).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    ForEach(Array(step.files.enumerated()),id:\.offset){index,path in
                        StepMaterial(url:URL(fileURLWithPath:path),remove:nil).id(path)
                        let after=step.paragraphs[index+1]
                        if !after.isEmpty {Text(verbatim:after).fixedSize(horizontal:false,vertical:true)}
                    }
                }
            }.font(.system(size:13)).frame(maxWidth:.infinity,alignment:.leading)
        }.id(finished ? -1:run.index)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            header
            GeometryReader{box in
                let ratio=CGFloat(run.index+(finished || run.phase == .advancing ? 1:0))/CGFloat(run.skill.steps.count)
                Capsule().fill(.quaternary).overlay(alignment:.leading){
                    Capsule().fill(green).frame(width:box.size.width*ratio)
                }
            }.frame(height:3).padding(.vertical,9)
            instructions.padding(.bottom,5)
            footer
        }.padding(.horizontal,16).padding(.vertical,12)
         .frame(width:Self.size.width,height:Self.size.height)
         .background(.white.opacity(0.98),in:RoundedRectangle(cornerRadius:18))
         .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.black.opacity(0.10)))
    }
}
