import AppKit

// Finder draws both icons and their localized labels. This background only
// carries the installation instruction. All geometry is in logical points.
let size=NSSize(width:620,height:350)
let path=URL(fileURLWithPath:CommandLine.arguments[1])
let beta=CommandLine.arguments[2]=="beta"
let version=CommandLine.arguments[3]
let ink=NSColor(srgbRed:0.1,green:0.16,blue:0.15,alpha:1)
let pine=NSColor(srgbRed:0.035,green:0.42,blue:0.33,alpha:1)
let muted=NSColor(srgbRed:0.33,green:0.39,blue:0.38,alpha:1)
func render(_ scale:Int)->NSBitmapImageRep {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width)*scale,pixelsHigh:Int(size.height)*scale,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
        bytesPerRow:0,bitsPerPixel:0)!
    rep.size=size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    defer {NSGraphicsContext.restoreGraphicsState()}
    NSColor.white.setFill()
    NSRect(origin:.zero,size:size).fill()
    func text(_ value:String,y:CGFloat,font:NSFont,color:NSColor){
        let str=NSAttributedString(string:value,attributes:[.font:font,.foregroundColor:color])
        str.draw(at:NSPoint(x:round((size.width-str.size().width)/2),y:round(size.height-y-str.size().height/2)))
    }
    text("安装桐木",y:45,font:.systemFont(ofSize:25,weight:.semibold),color:ink)
    text("将桐木拖到右侧的「应用程序」文件夹",y:82,font:.systemFont(ofSize:15),color:muted)
    let arrow=NSBezierPath()
    arrow.move(to:NSPoint(x:280,y:168));arrow.line(to:NSPoint(x:340,y:168))
    arrow.move(to:NSPoint(x:328,y:180));arrow.line(to:NSPoint(x:340,y:168));arrow.line(to:NSPoint(x:328,y:156))
    pine.setStroke();arrow.lineWidth=3;arrow.lineJoinStyle = .round;arrow.lineCapStyle = .round;arrow.stroke()
    text((beta ? "内测版 ":"版本 ")+version+"    ·    Apple 芯片    ·    macOS 14 或更高版本",
        y:316,font:.systemFont(ofSize:12),color:muted)
    NSGraphicsContext.current?.flushGraphics()
    return rep
}
let reps=[render(1),render(2)]
try NSBitmapImageRep.representationOfImageReps(in:reps,using:.tiff,properties:[.compressionMethod:NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to:path)
if CommandLine.arguments.count>4 {
    try reps[1].representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[4]))
}
