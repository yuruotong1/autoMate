// Render synthetic OCR fixtures, without accessing any user's screen.
import Foundation
import CoreText
import ImageIO
let input=try JSONDecoder().decode([String].self,from:FileHandle.standardInput.readDataToEndOfFile())
let font=CTFontCreateWithName("PingFangSC-Regular" as CFString,32,nil)
for (i,document) in input.enumerated(){
    let lines=document.components(separatedBy:"\n")
    let width=1200,height=max(480,lines.count*68+120)
    let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(gray:1,alpha:1)
    c.fill(CGRect(x:0,y:0,width:width,height:height))
    c.setFillColor(gray:0,alpha:1)
    for (j,line) in lines.enumerated(){
        c.textPosition=CGPoint(x:60,y:height-80-j*68)
        let attr=NSAttributedString(string:line,attributes:[.init(kCTFontAttributeName as String):font])
        CTLineDraw(CTLineCreateWithAttributedString(attr),c)
    }
    let out=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("sample-\(i).jpg")
    let dest=CGImageDestinationCreateWithURL(out as CFURL,"public.jpeg" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,[kCGImageDestinationLossyCompressionQuality:0.84] as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
}
