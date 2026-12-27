import AppKit
import Vision

// Keep text and its location together. Coordinates are normalized from the
// top left of the captured window, including the title bar.
struct ScreenLine {
    let text:String
    let rect:CGRect
    var box:[Double] {[rect.minX,rect.minY,rect.width,rect.height]}
}

enum WorkScreen {
    static func read(_ data:Data,labels:Set<String>) throws -> [ScreenLine] {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages=["zh-Hans","en-US"]
        request.usesLanguageCorrection=false
        request.customWords=Array(labels.prefix(150))
        try VNImageRequestHandler(data:data,options:[:]).perform([request])
        let parts=(request.results ?? []).compactMap { result -> ScreenLine? in
            guard let candidate=result.topCandidates(1).first,candidate.confidence>=0.3 else{return nil}
            let b=result.boundingBox
            let rect=CGRect(x:b.minX,y:1-b.maxY,width:b.width,height:b.height)
                .intersection(CGRect(x:0,y:0,width:1,height:1))
            guard !rect.isEmpty else{return nil}
            return ScreenLine(text:candidate.string,rect:rect)
        }
        return arrange(parts,labels:labels)
    }

    static func arrange(_ parts:[ScreenLine],labels:Set<String>)->[ScreenLine] {
        let known=Set(labels.map(WorkReview.clean))
        var rows=[[ScreenLine]]()
        for part in parts.sorted(by:{$0.rect.midY<$1.rect.midY}) {
            if let last=rows.last?.first,
               abs(last.rect.midY-part.rect.midY)<min(last.rect.height,part.rect.height)*0.5 {
                rows[rows.count-1].append(part)
            }else{rows.append([part])}
        }
        var output=[ScreenLine]()
        let delimiter=CharacterSet(charactersIn:"：:").union(.whitespaces)
        for row in rows {
            let cells=row.sorted{$0.rect.minX<$1.rect.minX}
            var index=0
            while index<cells.count {
                let cell=cells[index]; index+=1
                let label=cell.text.trimmingCharacters(in:delimiter)
                guard known.contains(WorkReview.clean(label)) else{output.append(cell);continue}
                if index<cells.count {
                    let other=cells[index], gap=other.rect.minX-cell.rect.maxX
                    if gap>=0 && gap<0.20 && !other.text.contains("：") && !other.text.contains(":") &&
                        !known.contains(WorkReview.clean(other.text)) {
                        output.append(ScreenLine(text:label+"："+other.text,rect:cell.rect.union(other.rect)))
                        index+=1;continue
                    }
                }
                // A bare heading without a colon is not an empty form field.
                output.append(cell)
            }
        }
        return output
    }
}

struct WorkWindow:Equatable {
    let app:String
    let pid:pid_t
    let id:CGWindowID
    let title:String
    let frame:CGRect
    var key:String { "window:"+WorkInput.fingerprint("\(app)|\(pid)|\(id)|\(title)") }
    static let apps=["com.microsoft.Word","com.apple.TextEdit","com.apple.iWork.Pages","com.apple.Pages",
                     "com.apple.Preview","notion.id","com.kingsoft.wpsoffice.mac"]
    static let browsers=["com.apple.Safari","com.google.Chrome","com.microsoft.edgemac","org.mozilla.firefox",
                         "com.brave.Browser","company.thebrowser.Browser"]
    static func current()->WorkWindow? {current(in:apps)}
    static func browser()->WorkWindow? {current(in:browsers)}
    private static func current(in apps:[String])->WorkWindow? {
        guard let active=NSWorkspace.shared.frontmostApplication,let app=active.bundleIdentifier,
              apps.contains(app),
              let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],
              let info=list.first(where:{($0[kCGWindowLayer as String] as? Int)==0 &&
                   ($0[kCGWindowOwnerPID as String] as? pid_t) != ProcessInfo.processInfo.processIdentifier}),
              info[kCGWindowOwnerPID as String] as? pid_t == active.processIdentifier,
              let id=info[kCGWindowNumber as String] as? CGWindowID,
              let data=info[kCGWindowBounds as String] as? NSDictionary,
              let frame=CGRect(dictionaryRepresentation:data),frame.width>=350,frame.height>=240,
              let title=info[kCGWindowName as String] as? String,!title.isEmpty,
              !PageAdvice.sensitive(title)
              else{return nil}
        return WorkWindow(app:app,pid:active.processIdentifier,id:id,title:title,frame:frame)
    }
}

// Screen evidence is transient, separate from the user's chosen source files.
// Never serialize a frame, OCR text, window title or a partial review here.
struct WorkSnapshot {
    let window:WorkWindow
    let lines:[ScreenLine]
    let report:WorkReport
    var firstBox:[Double]? {
        guard let line=report.issues.first?.line,lines.indices.contains(line-1) else{return nil}
        return lines[line-1].box
    }
    static func inspect(_ window:WorkWindow,lines:[ScreenLine],center:WorkCenter,binding:WorkBinding?)->Self {
        let text=lines.map(\.text).joined(separator:"\n")
        let input=WorkInput(key:window.key,title:window.title,text:text,partial:true)
        let base=WorkReview.inspect(input,scenes:center.scenes,projects:center.ledger.projects,binding:binding)
        var report=center.ledger.compared(base)
        PageAdvice.local?.suggest(lines,scenes:center.scenes,report:&report)
        return Self(window:window,lines:lines,report:report)
    }
}
