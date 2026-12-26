import Foundation
import NaturalLanguage
import Accelerate

// Standalone probe. No asset requests and no network fallback.
struct Request:Decodable {
    let profiles:[[String]]
    let texts:[String]
    let repeats:Int
}
struct Response:Encodable {
    let encoder:String
    let dimension:Int
    let setupMs:Double
    let firstMs:Double
    let scores:[[Double]]
    let warmMs:[[Double]]
}
func tickMs()->Double {ProcessInfo.processInfo.systemUptime*1000}
func unit(_ x:[Double])->[Double] {
    let norm=sqrt(vDSP.sumOfSquares(x))
    return norm>0 ? vDSP.divide(x,norm) : x
}
func score(_ v:[Double],_ profiles:[[[Double]]])->[Double] {
    profiles.map { group in
        let top=group.map{vDSP.dot(v,$0)}.sorted(by:>).prefix(2)
        return top.reduce(0,+)/Double(top.count)
    }
}
struct Missing: Error {}
func run(_ req:Request,context:Bool)throws->Response {
    let start=tickMs()
    let vector:(String)throws->[Double]
    let label:String
    let dim:Int
    if context {
        guard let model=NLContextualEmbedding(language:.simplifiedChinese),model.hasAvailableAssets else{throw Missing()}
        try model.load()
        label="NLContextualEmbedding mean zh \(model.revision)"
        dim=model.dimension
        vector={ text in
            let result=try model.embeddingResult(for:text,language:.simplifiedChinese)
            var sum=[Double](repeating:0,count:dim)
            result.enumerateTokenVectors(in:text.startIndex..<text.endIndex){v,_ in
                vDSP.add(sum,v,result:&sum)
                return true
            }
            return unit(sum)
        }
    }else{
        guard let model=NLEmbedding.sentenceEmbedding(for:.simplifiedChinese) else{throw Missing()}
        label="NLEmbedding zh \(model.revision)"
        dim=model.dimension
        vector={ text in
            guard let v=model.vector(for:text) else{throw Missing()}
            return unit(v)
        }
    }
    let seeds=try req.profiles.map{try $0.map(vector)}
    let flat=seeds.flatMap{$0}
    let center=vDSP.divide(flat.reduce([Double](repeating:0,count:dim)){vDSP.add($0,$1)},Double(flat.count))
    func adjust(_ x:[Double])->[Double]{unit(vDSP.subtract(x,center))}
    let profiles=seeds.map{$0.map(adjust)}
    let setup=tickMs()-start
    var scores=[[Double]](),warm=[[Double]](),first=0.0
    for i in 0...req.repeats {
        var times=[Double]()
        for (j,text) in req.texts.enumerated(){
            let t=tickMs()
            let values=try autoreleasepool{score(adjust(try vector(text)),profiles)}
            let elapsed=tickMs()-t
            if i==0 {
                if j==0 {first=elapsed}
                scores.append(values)
            } else {
                precondition(abs(values[0]-scores[j][0])<0.01)
                times.append(elapsed)
            }
        }
        if i>0 {warm.append(times)}
    }
    return Response(encoder:label,dimension:dim,setupMs:setup,firstMs:first,scores:scores,warmMs:warm)
}
do {
    let request=try JSONDecoder().decode(Request.self,from:FileHandle.standardInput.readDataToEndOfFile())
    let response=try run(request,context:CommandLine.arguments.contains("--context"))
    FileHandle.standardOutput.write(try JSONEncoder().encode(response))
} catch {
    FileHandle.standardError.write(Data("Local model unavailable: \(error)\n".utf8))
    exit(1)
}
