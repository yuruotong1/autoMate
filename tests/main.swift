// Synthetic frames only. No screen, microphone, keyboard or accessibility access.
import AppKit
import CoreText
import CoreVideo
import Foundation

setbuf(stdout,nil)
func image(_ lines:[String], offset:Int=0, size:CGFloat=34, caret:Bool=false, width:Int=900,height:Int=640)->CVPixelBuffer {
    var out:CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil,width,height,kCVPixelFormatType_32BGRA,nil,&out)==kCVReturnSuccess)
    let buffer=out!
    CVPixelBufferLockBaseAddress(buffer,[])
    defer {CVPixelBufferUnlockBaseAddress(buffer,[])}
    let c=CGContext(data:CVPixelBufferGetBaseAddress(buffer),width:width,height:height,bitsPerComponent:8,
        bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:CGColorSpaceCreateDeviceRGB(),
        bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.setFillColor(gray:1,alpha:1);c.fill(CGRect(x:0,y:0,width:width,height:height))
    c.setFillColor(gray:0,alpha:1)
    let font=CTFontCreateWithName("PingFangSC-Regular" as CFString,size,nil)
    for (i,line) in lines.enumerated(){
        c.textPosition=CGPoint(x:48,y:height-90-i*80+offset)
        let text=NSAttributedString(string:line,attributes:[.init(kCTFontAttributeName as String):font])
        CTLineDraw(CTLineCreateWithAttributedString(text),c)
    }
    if caret {c.fill(CGRect(x:450,y:140,width:1,height:18))}
    return buffer
}
func jpeg(_ pixel:CVPixelBuffer)->Data {WindowSampler.jpeg(pixel)!}
let lines=["会议纪要","会议时间：星期五","参会人员：小明","会议议题：项目讨论","负责人：小红"]
var gate=WatchPolicy()
var previous:Data?
var before=0
var triggers=[Double]()
func advance(_ t:Double){
    if let due=gate.due,due<=t {
        precondition(gate.fire(at:due))
        gate.acknowledge()
        triggers.append(due)
    }
}
for tick in 0..<120 {
    autoreleasepool{
        let t=Double(tick)/2
        advance(t)
        // One minute: read, scroll for 12 seconds, read, type for 16 seconds, read.
        let scroll=max(0,min(tick-9,24))
        let typed=max(0,min(tick-49,32))
        let content=lines+["备注："+String(repeating:"字",count:typed)]
        let frame=image(content,offset:scroll*3,size:22,width:1100)
        if tick%4==0 {
            let data=jpeg(frame)
            if data != previous {before+=1;previous=data}
        }
        _=gate.change(ScreenPrint(pixel:frame)!,at:t)
    }
}
advance(60)
print("60s replay, old OCR candidates:",before,"new:",triggers.count,"times:",triggers)
precondition(before>10 && triggers.count==3)
let a=ScreenPrint(pixel:image(lines))!
let b=ScreenPrint(pixel:image(lines+["截止日期：今天"]))!
var throttle=WatchPolicy()
precondition(throttle.change(a,at:0) && !throttle.fire(at:0.69) && throttle.fire(at:0.7))
throttle.acknowledge()
precondition(throttle.change(b,at:0.9) && !throttle.fire(at:2))
precondition(throttle.change(a,at:2.1) && throttle.due==nil)
precondition(throttle.change(b,at:2.2) && throttle.fire(at:3.7))
// A bright blinking caret in a small window used to defer OCR forever.
var blink=WatchPolicy()
var strokes=a.luma
for y in 10...20 {strokes[ScreenPrint.width*y+5] = 0}
let bar=ScreenPrint(luma:strokes)
precondition(blink.change(a,at:0) && blink.change(bar,at:0.4))
precondition(!blink.change(a,at:0.8) && blink.fire(at:1.2))
blink.acknowledge()
precondition(!blink.change(bar,at:1.5) && !blink.change(a,at:2.0))
precondition(blink.change(b,at:2.5) && blink.fire(at:4.3))
print("PASS blinking caret does not starve recognition or hide later edits")
var hints=HintBudget()
precondition(hints.allow("A",at:0) && !hints.allow("A",at:15))
for (i,key) in ["B","C","D"].enumerated(){precondition(hints.allow(key,at:Double(i+16)))}
precondition(!hints.allow("E",at:30) && hints.allow("A",at:60))
print("PASS debounce, return to previous frame, rate limits, dedup")
let sizeTests=[14,18,24,32]
for size in sizeTests {
    func variant(_ str:String,_ caret:Bool=false)->ScreenPrint {
        ScreenPrint(pixel:image(["编号："+str],size:CGFloat(size),caret:caret,width:1600,height:1000))!
    }
    let blank=variant("")
    precondition(blank.differs(from:variant("1")))
    precondition(variant("1").differs(from:variant("2")))
    precondition(!blank.differs(from:variant("",true)))
    print("font",size,"empty -> 1:",blank.differs(from:variant("1")),
          "1 -> 2:",variant("1").differs(from:variant("2")),"cursor:",blank.differs(from:variant("",true)))
}
let contentTest=CGContext(data:nil,width:96,height:64,bitsPerComponent:8,bytesPerRow:96,
                          space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
contentTest.setFillColor(gray:1,alpha:1);contentTest.fill(CGRect(x:0,y:0,width:96,height:64))
precondition(!WindowSampler.hasContent(contentTest.makeImage()!))
contentTest.setFillColor(gray:0,alpha:1);contentTest.fill(CGRect(x:10,y:12,width:60,height:4))
precondition(WindowSampler.hasContent(contentTest.makeImage()!))
print("PASS uniform first frame rejected, visible content accepted")
let testFrame=image(lines)
let sampler=WindowSampler()
let ready=DispatchSemaphore(value:0)
var captured:Data?
sampler.output={_,data in captured=data;ready.signal()}
sampler.queue.sync {sampler.accept(testFrame)}
precondition(ready.wait(timeout:.now()+4) == .success)
sampler.stop()
print("PASS single static frame delivered via timer")
// The live guide hides stale rings on motion, before the next OCR pass.
// Returning to a previous page still needs a frame to restore its ring.
do {
    let desktop=WindowSampler(desktop:true)
    let sent=DispatchSemaphore(value:0)
    var changes=0,frames=[Data]()
    desktop.changing={changes+=1}
    desktop.output={_,data in frames.append(data);sent.signal()}
    desktop.queue.sync {desktop.seed(testFrame)}
    precondition(sent.wait(timeout:.now()+4) == .success)
    let moved=image(lines,offset:30)
    desktop.queue.sync {
        desktop.accept(testFrame)
        precondition(changes==0)
        desktop.accept(moved)
        precondition(changes==1)
        desktop.accept(testFrame)
    }
    precondition(sent.wait(timeout:.now()+5) == .success)
    desktop.queue.sync {
        precondition(frames.count==2 && frames[0]==frames[1])
        desktop.accept(moved)
    }
    desktop.stop()
    desktop.queue.sync {precondition(changes==2)}
    precondition(sent.wait(timeout:.now()+3.3) == .timedOut)
    print("PASS display seed, immediate ring invalidation, redraw and cancel")
}
let session=LocalChecker(idleTimeout:0.5)
let samples=try! Data(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("samples.json"))
let flows=try! JSONSerialization.jsonObject(with:samples)
for (i,data) in [captured!,jpeg(image(lines+["截止日期：今天"])),jpeg(image(lines+["截止日期：待填"])),jpeg(image(lines+["截止日期：待填","截止日期：待填"]))].enumerated(){
    let request=try! JSONSerialization.data(withJSONObject:["flows":flows,"jpeg":data.base64EncodedString()])
    let started=ProcessInfo.processInfo.systemUptime
    var done=false
    session.submit(request){result in
        let ms=Int((ProcessInfo.processInfo.systemUptime-started)*1000)
        print("OCR run",i+1,"ms",ms,"missing",result?.key ?? "none")
        precondition(result?.key==(i==1 ? "待办事项":"截止日期") && result?.i==1)
        if i==2 {
            print("field box",result?.box ?? [])
            let projected=MarkTarget.project(result?.box ?? [],in:CGRect(x:-900,y:120,width:900,height:640),top:1000)
            precondition(projected != nil && abs(projected!.minX+852)<12 && abs(projected!.minY-390)<12)
        }else{precondition(result?.box==nil)}
        done=true
    }
    while !done {RunLoop.main.run(until:Date().addingTimeInterval(0.01))}
}
precondition(session.launches==1)
print("PASS four OCR checks, unique field only, one bridge launch")
Thread.sleep(forTimeInterval:0.8)
let textData=try! JSONSerialization.data(withJSONObject:["flows":flows,"text":"会议纪要"])
var resumed=false
session.submit(textData){result in
    precondition(result?.key=="会议时间" && session.launches==2)
    resumed=true
}
while !resumed {RunLoop.main.run(until:Date().addingTimeInterval(0.01))}
print("PASS idle release and restart with shortened test timeout")
session.close()
