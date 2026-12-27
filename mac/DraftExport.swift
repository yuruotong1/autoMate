import AppKit

enum DraftFormat:String {case word="docx",markdown="md"}
enum DraftExportFailure:Error {case original}

extension WritingDraft {
    func export(_ format:DraftFormat,to url:URL)throws {
        guard url.isFileURL,!isOriginal(url) else{throw DraftExportFailure.original}
        let data=format == .word ? try wordDocument():Data(markdown.utf8)
        try data.write(to:url,options:.atomic)
    }

    // Create a new document solely from the draft's public fields. The source
    // package, tracked changes, examples, notes and attachment paths stay out.
    private func wordDocument()throws->Data {
        let document=NSMutableAttributedString()
        let ink=NSColor(srgbRed:0.13,green:0.18,blue:0.18,alpha:1)
        let accent=NSColor(srgbRed:0.03,green:0.36,blue:0.3,alpha:1)
        let pending=NSColor(srgbRed:0.65,green:0.25,blue:0.06,alpha:1)
        func paragraph(_ text:String,size:CGFloat=12,bold:Bool=false,color:NSColor,
                       centered:Bool=false,before:CGFloat=0,after:CGFloat=7) {
            let style=NSMutableParagraphStyle()
            style.alignment=centered ? .center:.left
            style.paragraphSpacingBefore=before;style.paragraphSpacing=after
            style.lineSpacing=3
            let font=NSFont(name:bold ? "PingFangSC-Semibold":"PingFangSC-Regular",size:size)
                ?? NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            document.append(NSAttributedString(string:text+"\n",attributes:[
                .font:font,.foregroundColor:color,.paragraphStyle:style
            ]))
        }
        paragraph(documentTitle,size:19,bold:true,color:ink,centered:true,after:14)
        if let project {
            paragraph("项目名称："+project.name,color:ink)
            if !project.code.isEmpty {paragraph("项目编号："+project.code,color:ink)}
        }
        for (i,step) in skill.steps.enumerated() {
            let name=step.name.trimmingCharacters(in:.whitespacesAndNewlines)
            paragraph(name.isEmpty ? "第"+String(i+1)+"章":name,size:15,bold:true,color:accent,before:10)
            for field in step.writing ?? [] {
                let value=text(step,field).trimmingCharacters(in:.whitespacesAndNewlines)
                let body=value.isEmpty ? "待补充":value
                let prefix=field.label+"："
                let start=document.length
                paragraph(prefix+body,color:value.isEmpty ? pending:ink,before:4,after:9)
                let emphasis=NSFont(name:"PingFangSC-Semibold",size:12) ?? NSFont.boldSystemFont(ofSize:12)
                document.addAttributes([.font:emphasis,.foregroundColor:ink],
                                       range:NSRange(location:start,length:prefix.utf16.count))
            }
        }
        return try document.data(from:NSRange(location:0,length:document.length),documentAttributes:[
            .documentType:NSAttributedString.DocumentType.officeOpenXML,
            .paperSize:NSSize(width:595,height:842),.leftMargin:58,.rightMargin:58,.topMargin:54,.bottomMargin:54
        ])
    }
}
