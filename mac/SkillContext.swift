import AppKit
import PDFKit
import Vision

// Explicit skill questions and active runs use this reader. The bridge
// receives a self-contained document, never a local path to resolve.
struct SkillContext {
    let markdown:String
    let jpeg:Data?
    let warnings:[String]
    enum Failure:LocalizedError {
        case tooLarge
        var errorDescription:String? {"步骤或附件太多，请拆成几个技能后再问。"}
    }
    static func ocr(_ image:CGImage)->String {
        let request=VNRecognizeTextRequest()
        request.recognitionLanguages=["zh-Hans","en-US"]
        request.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage:image).perform([request])
        return (request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
    }
    // NSAttributedString.string flattens Word cells into separate paragraphs.
    // Preserve unmerged rows and empty columns using AppKit's original indices.
    static func paragraphs(_ content:NSAttributedString)->String {
        let text=content.string as NSString
        var output="",table:NSTextTable?,row = -1,cells=[String]()
        func flush(){
            guard !cells.isEmpty else{return}
            output+=cells.joined(separator:"\t")+"\n"
            cells.removeAll();row = -1;table=nil
        }
        content.enumerateAttribute(.paragraphStyle,in:NSRange(location:0,length:content.length)){value,range,_ in
            let raw=text.substring(with:range)
            guard let style=value as? NSParagraphStyle,style.textBlocks.count==1,
                  let block=style.textBlocks.first as? NSTextTableBlock,
                  (1...128).contains(block.table.numberOfColumns),block.columnSpan==1,block.rowSpan==1,
                  (0..<block.table.numberOfColumns).contains(block.startingColumn) else{
                flush();output+=raw;return
            }
            if table !== block.table || row != block.startingRow {
                flush();table=block.table;row=block.startingRow
                cells=Array(repeating:"",count:block.table.numberOfColumns)
            }
            let column=block.startingColumn
            let body=raw.components(separatedBy:.whitespacesAndNewlines).filter{!$0.isEmpty}.joined(separator:" ")
            if !body.isEmpty {
                if !cells[column].isEmpty {cells[column]+=" "}
                cells[column]+=body
            }
        }
        flush()
        return output
    }
    static func document(_ url:URL,limit:Int)->(String,Bool)? {
        switch url.pathExtension.lowercased(){
        case "pdf":
            guard let pdf=PDFDocument(url:url),!pdf.isLocked else{return nil}
            var text=""
            for i in 0..<pdf.pageCount {
                if i>=12 || text.count>limit {return (text,true)}
                guard let page=pdf.page(at:i) else{continue}
                var pageText=page.string?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
                if pageText.isEmpty,let image=page.thumbnail(of:NSSize(width:1100,height:1450),for:.mediaBox)
                    .cgImage(forProposedRect:nil,context:nil,hints:nil){pageText=ocr(image)}
                text+=pageText+"\n"
            }
            return (text,false)
        case "docx","doc","rtf":
            let types:[String:NSAttributedString.DocumentType]=["docx":.officeOpenXML,"doc":.docFormat,"rtf":.rtf]
            guard let type=types[url.pathExtension.lowercased()],let data=try? Data(contentsOf:url),
                  let content=try? NSAttributedString(data:data,options:[.documentType:type],documentAttributes:nil) else{return nil}
            return (paragraphs(content),false)
        case "txt","md","markdown","csv","tsv","json","xml","yaml","yml","log","swift","py","js","mjs","html":
            guard let handle=try? FileHandle(forReadingFrom:url) else{return nil}
            defer {try? handle.close()}
            guard let data=try? handle.read(upToCount:65536) else{return nil}
            let string=data.starts(with:[255,254]) || data.starts(with:[254,255]) ?
                String(data:data,encoding:.utf16) : String(decoding:data,as:UTF8.self)
            guard let string,!string.contains("\0") else{return nil}
            return (string,data.count==65536)
        default:return nil
        }
    }
    // A single LiteRT vision message can include a contact sheet. Keep the
    // original order and include OCR separately for small labels.
    private static func sheet(_ images:[CGImage])->Data? {
        guard let first=images.first else{return nil}
        let cols=images.count==1 ? 1:2,rows=(images.count+cols-1)/cols
        let w=images.count==1 ? first.width:768,h=images.count==1 ? first.height:720
        guard let ctx=CGContext(data:nil,width:w*cols,height:h*rows,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{return nil}
        ctx.setFillColor(gray:1,alpha:1);ctx.fill(CGRect(x:0,y:0,width:w*cols,height:h*rows))
        for (i,img) in images.enumerated(){
            let scale=min(CGFloat(w)/CGFloat(img.width),CGFloat(h)/CGFloat(img.height))
            let width=CGFloat(img.width)*scale,height=CGFloat(img.height)*scale
            ctx.draw(img,in:CGRect(x:CGFloat(i%cols*w)+(CGFloat(w)-width)/2,
                y:CGFloat((rows-1-i/cols)*h)+(CGFloat(h)-height)/2,width:width,height:height))
        }
        guard let image=ctx.makeImage() else{return nil}
        return NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.85])
    }
    struct References {
        let markdown:String
        let images:[CGImage]
        let warnings:[String]
        func frame(_ data:Data)throws->Data {
            if images.isEmpty {return data}
            guard let source=CGImageSourceCreateWithData(data as CFData,nil),
                  let screen=CGImageSourceCreateImageAtIndex(source,0,nil),
                  let result=SkillContext.sheet([screen]+images) else{throw CocoaError(.fileReadCorruptFile)}
            return result
        }
    }
    static func references(_ skill:Skill,screen:Data?=nil,reserveScreen:Bool=false)throws->References {
        var images=[CGImage](),warnings=[String]()
        var fragments=[(label:String,text:String)]()
        if let screen {
            guard let source=CGImageSourceCreateWithData(screen as CFData,nil),
                  let image=CGImageSourceCreateImageAtIndex(source,0,nil) else{throw CocoaError(.fileReadCorruptFile)}
            images.append(image)
            fragments.append(("图1是用户当前画面，其余图片仅为步骤参考。当前画面识别文字",ocr(image)))
        }
        let count=skill.steps.reduce(0){$0+$1.files.count}
        guard count<=32,skill.steps.count<=80 else{throw Failure.tooLarge}
        var n=0
        for (i,step) in skill.steps.enumerated(){
            let paragraphs=step.paragraphs
            fragments.append(("## 步骤 "+String(i+1),paragraphs[0]))
            for (j,path) in step.files.enumerated(){
                try Task.checkCancellation()
                n+=1
                let url=URL(fileURLWithPath:path)
                let name=String(url.lastPathComponent.prefix(96)).replacingOccurrences(of:"\n",with:" ")
                var reference="[\(name)](attachment:\(n))"
                let attrs=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
                var text=""
                if attrs?.isRegularFile != true || attrs?.isSymbolicLink==true {
                    warnings.append(name+" 无法读取")
                }else if (attrs?.fileSize ?? 0)>32*1024*1024 {
                    warnings.append(name+" 超过 32 MB")
                }else if let img=MaterialImage.thumbnail(url,limit:1500){
                    reference="!"+reference
                    text=ocr(img)
                    if images.count<(reserveScreen ? 3:4) {
                        images.append(img);reference+=" 图"+String(images.count+(reserveScreen ? 1:0))
                    }else {warnings.append(name+" 仅提取图片文字")}
                }else if let (contents,partial)=document(url,limit:4800),!contents.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    text=contents
                    if partial {warnings.append(name+" 仅读取部分内容")}
                }else {warnings.append(name+" 仅提供文件名")}
                fragments.append((reference,text))
                if !paragraphs[j+1].isEmpty {fragments.append(("正文续",paragraphs[j+1]))}
            }
        }
        // Reserve space for every reference before sharing remaining space
        // among the bodies. A long first document must not hide later steps.
        var md="# "+String(skill.name.prefix(100))+"\n"
        var left=4800-md.count-fragments.reduce(0){$0+$1.label.count+4}
        guard left>=fragments.count*16 else{throw Failure.tooLarge}
        var limits=Array(repeating:0,count:fragments.count)
        let sizes=fragments.map{$0.text.count}
        for (rank,i) in sizes.indices.sorted(by:{sizes[$0]<sizes[$1]}).enumerated(){
            limits[i]=min(sizes[i],left/(sizes.count-rank));left-=limits[i]
        }
        for (i,part) in fragments.enumerated(){
            md+=part.label+"\n"+part.text.prefix(limits[i])
            if sizes[i]>limits[i] {md+="…";warnings.append(part.label+" 已截取")}
            md+="\n\n"
        }
        return References(markdown:md,images:images,warnings:warnings)
    }
    static func read(_ skill:Skill,screen:Data?=nil)throws->SkillContext {
        let refs=try references(skill,screen:screen)
        let md=refs.markdown,images=refs.images
        var warnings=refs.warnings
        let image=sheet(images)
        if !images.isEmpty && image==nil {warnings.append("图片拼合失败，仅提供识别文字")}
        return SkillContext(markdown:md,jpeg:image,warnings:warnings)
    }
    func payload(question:String)throws->Data {
        var req:[String:Any]=["manual":true,"skillDocument":markdown,"text":question]
        if let jpeg {req["jpeg"]=jpeg.base64EncodedString()}
        return try JSONSerialization.data(withJSONObject:req)
    }
}
