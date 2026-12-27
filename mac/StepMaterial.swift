import SwiftUI
import QuickLook
import ImageIO
import UniformTypeIdentifiers

enum MaterialImage {
    static func thumbnail(_ url:URL,limit:Int)->CGImage? {
        guard let type=UTType(filenameExtension:url.pathExtension),type.conforms(to:.image),
              let src=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(src,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:limit
        ] as CFDictionary)
    }
}

struct StepMaterial:View {
    let url:URL
    let remove:(()->Void)?
    private final class Display:ObservableObject {
        @Published var image:CGImage?
        @Published var missing=false
        @Published var preview:URL?
        @Published var hover=false
    }
    @StateObject private var display=Display()
    private var name:String {url.lastPathComponent}
    var body:some View {
        Button{display.preview=url} label:{
            if let image=display.image {
                Image(decorative:image,scale:1).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:440,alignment:.leading)
                    .clipShape(RoundedRectangle(cornerRadius:6))
                    .overlay(RoundedRectangle(cornerRadius:6).stroke(.primary.opacity(0.09)))
                    .overlay(alignment:.topLeading){
                        if display.hover {Image(systemName:"arrow.up.left.and.arrow.down.right")
                            .padding(7).background(.regularMaterial,in:RoundedRectangle(cornerRadius:6)).padding(7)}
                    }
            }else{
                HStack(alignment:.firstTextBaseline,spacing:8){
                    Image(systemName:display.missing ? "exclamationmark.triangle":"doc")
                    Text(verbatim:name).underline().fontWeight(.medium)
                        .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    if display.missing {Text("文件不可用").font(.caption)}
                }.font(.system(size:14)).foregroundStyle(display.missing ? Color.secondary:Color.primary)
                    .padding(.vertical,6).padding(.trailing,remove==nil ? 0:32)
            }
        }.buttonStyle(.plain).disabled(display.missing)
         .accessibilityLabel("预览 "+name).help(display.missing ? "文件不可用":name+" · 点击预览")
         .frame(maxWidth:.infinity,alignment:.leading)
         .overlay(alignment:.topTrailing){
            if let remove {
                Button(action:remove){
                    Image(systemName:"xmark").font(.system(size:11,weight:.medium)).frame(width:24,height:24)
                        .background(.regularMaterial,in:Circle())
                }.buttonStyle(.plain).padding(4).help("移除引用").accessibilityLabel("移除 "+name)
            }
         }
         .onHover{display.hover=$0}
         .contextMenu{
            Button("快速查看"){display.preview=url}.disabled(display.missing)
            Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([url])}
            if let remove {Button("移除引用",role:.destructive,action:remove)}
         }
         .quickLookPreview($display.preview)
         .task(id:url){
            let file=url
            let result=await Task.detached(priority:.utility){
                (FileManager.default.isReadableFile(atPath:file.path),MaterialImage.thumbnail(file,limit:1800))
            }.value
            guard !Task.isCancelled else{return}
            display.missing = !result.0;display.image=result.1
         }
    }
}
