import Foundation

extension WorkReview {
    // Strip outline markers only for known field names, never for the value.
    private static let outline=try! NSRegularExpression(
        pattern:#"^(?:#{1,6}\s*|\*{2}|[-•>]\s*)*(?:[（(][一二三四五六七八九十百0-9]+[)）]|[一二三四五六七八九十百]+[、.．]|[0-9]{1,3}(?:[.．][0-9]{1,3}){0,4}(?:[、)）]|[.．](?![0-9])|\s+))?\s*"#)
    private static let trimLabel=CharacterSet.whitespaces.union(CharacterSet(charactersIn:"：:*"))
    private static let trimBody=CharacterSet.whitespaces.union(CharacterSet(charactersIn:"*"))
    static let planLabels=Set(WorkScene.plan.checks.map{clean($0.label)})

    static func entries(_ lines:[String],scenes:[WorkScene],extra:[WorkCheck]=[],
                        sections:Bool=true)->[String:[Entry]] {
        let known=Set((scenes.flatMap(\.checks)+extra).map{clean($0.label)})
            .union(["项目编号","项目号","项目名称"]).union(WorkMinutes.labels)
        var result=[String:[Entry]]()
        func field(_ raw:String)->String? {
            guard raw.utf8.count<=400 else{return nil}
            let value=raw.trimmingCharacters(in:trimLabel)
            let plain=clean(value)
            if known.contains(plain) {return plain}
            let key=clean(outline.stringByReplacingMatches(in:value,range:NSRange(value.startIndex...,in:value),withTemplate:""))
            return !key.isEmpty && known.contains(key) ? key:nil
        }
        func add(_ name:String,_ value:String,_ line:Int){
            result[name,default:[]].append(Entry(line:line,value:value.trimmingCharacters(in:trimBody)))
        }

        // Only narrative plan sections can take text from another line.
        // Never attach a nearby paragraph to an identifier or meeting row.
        var heading:(label:String,line:Int)?
        var body=[String](),firstLine=0
        func flush(){
            if let heading {
                add(heading.label,body.joined(separator:"\n"),body.isEmpty ? heading.line:firstLine)
            }
            heading=nil;body.removeAll()
        }
        for (i,raw) in lines.enumerated() {
            let row=raw.trimmingCharacters(in:.whitespaces.subtracting(CharacterSet(charactersIn:"\t")))
            if row.isEmpty {
                if !body.isEmpty {flush()}
                continue
            }
            if row.first=="|" || row.contains("\t") {
                flush()
                let cells:[String]
                if row.first=="|" {
                    var inner=row.dropFirst()
                    if inner.last=="|" {inner=inner.dropLast()}
                    cells=inner.components(separatedBy:"|")
                }else{cells=row.components(separatedBy:"\t")}
                // Never truncate a malformed row into a plausible project ID.
                // Meeting matrices are processed separately by WorkMinutes.
                guard cells.count>=2,cells.count.isMultiple(of:2) else{continue}
                let names=stride(from:0,to:cells.count,by:2).compactMap{field(cells[$0])}
                guard names.count*2==cells.count else{continue}
                if cells.allSatisfy({field($0) != nil}) {continue}
                for (index,name) in names.enumerated(){add(name,cells[index*2+1],i+1)}
                continue
            }
            let sep=row.firstIndex{":：".contains($0)}
            let title=sep.map{String(row[..<$0])} ?? row
            if let label=field(title) {
                let value=sep.map{String(row[row.index(after:$0)...]).trimmingCharacters(in:trimBody)} ?? ""
                let standalone=sections && planLabels.contains(label) && value.isEmpty
                guard sep != nil || standalone else{flush();continue}
                flush()
                if standalone {heading=(label,i+1)}
                else{add(label,value,i+1)}
                continue
            }
            guard heading != nil else{continue}
            // Do not swallow a subsequent, unrecognized heading.
            let prefix=String(row.prefix(80))
            let marker=outline.firstMatch(in:prefix,range:NSRange(prefix.startIndex...,in:prefix))
            if row.hasPrefix("#") || row.hasPrefix("```") ||
                ((marker?.range.length ?? 0)>0 && !row.hasPrefix("**") && !row.hasPrefix("-") &&
                 prefix.range(of:#"^[0-9]+[.．][0-9]+\s*(?:mm|cm|μm|m|℃|°|%|±|毫米|厘米|秒|分贝)"#,options:.regularExpression)==nil) ||
                (sep != nil && title.count<=24) {
                flush();continue
            }
            if body.isEmpty {firstLine=i+1}
            body.append(row)
        }
        flush()
        return result
    }
}
