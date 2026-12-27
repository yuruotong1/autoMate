import Foundation

// Same packed n-gram classifier as the Windows client. Only the weights
// ship with the app. Screen text never becomes training data.
struct PageAdvice:Decodable {
    struct Label:Decodable {
        let scene:String,field:String,hint:String,require:String,exclude:String,nearby:String
    }
    let classes:[Label],weights:[String:[Double]]
    let prompts:[String:String]
    let skip:String
    let threshold:Double,margin:Double
    static let local:PageAdvice? = {
        guard let url=Bundle.main.url(forResource:"live-model",withExtension:"json"),
              let data=try? Data(contentsOf:url) else{return nil}
        return try? JSONDecoder().decode(Self.self,from:data)
    }()
    static func sensitive(_ text:String)->Bool {
        WorkReview.clean(text).range(of:"登录|密码|口令|验证码|解锁|password|signin|login|passcode|两步验证|二次验证|私钥|密钥|2fa",options:.regularExpression) != nil
    }

    func predict(_ line:String)->Label? {
        let text=line.precomposedStringWithCompatibilityMapping.replacingOccurrences(
            of:"[^一-鿿㐀-䶿0-9]",with:"",options:.regularExpression)
        let chars=Array(text)
        guard (3...180).contains(chars.count),
              line.trimmingCharacters(in:.whitespacesAndNewlines).range(of:skip,options:.regularExpression)==nil else{return nil}
        var seen=Set<String>(),scores=Array(repeating:0.0,count:classes.count)
        for i in chars.indices {
            for size in 2...3 where i+size<=chars.count {
                let token=String(chars[i..<(i+size)])
                guard let values=weights[token],values.count==scores.count,seen.insert(token).inserted else{continue}
                for k in scores.indices {scores[k]+=values[k]}
            }
        }
        let norm=sqrt(Double(seen.count))
        guard seen.count>=2,let best=scores.max(),let k=scores.firstIndex(of:best),k>0,
              best>=threshold*norm else{return nil}
        scores.remove(at:k)
        let label=classes[k]
        guard let second=scores.max(),best-second>=margin*norm,
              text.range(of:label.require,options:.regularExpression) != nil,
              text.range(of:label.exclude,options:.regularExpression)==nil else{return nil}
        return label
    }

    func suggest(_ lines:[ScreenLine],scenes:[WorkScene],report:inout WorkReport) {
        guard !report.reference else{return}
        if !report.issues.isEmpty {
            for i in report.issues.indices where report.issues[i].kind == .empty {
                if let prompt=prompts[report.issues[i].field] {report.issues[i].message=prompt}
            }
            return
        }
        for (offset,line) in lines.prefix(120).enumerated() {
            guard let label=predict(line.text) else{continue}
            let context=lines[max(0,offset-2)..<min(lines.count,offset+3)]
            if context.contains(where:{WorkReview.clean($0.text).range(of:label.nearby,options:.regularExpression) != nil}) {continue}
            let matches=scenes.filter { scene in
                (report.sceneID.isEmpty || scene.id==report.sceneID) &&
                scene.checks.contains{$0.label==label.field}
            }
            guard matches.count==1,let scene=matches.first else{continue}
            let n=offset+1
            report.sceneID=scene.id;report.scene=scene.name
            if report.lines[label.field] != n {report.checked+=1}
            report.issues.append(WorkIssue(field:label.field,kind:.weak,line:n,message:label.hint,
                evidence:"第 \(n) 行 · "+String(line.text.prefix(100)),source:"本机识别 · "+scene.name,advice:label.hint))
            return
        }
    }
}
