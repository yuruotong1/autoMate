import SwiftUI
import AppKit

// Keep Finder URLs, screenshots and PDFs separate from text. Each pasteboard
// item can offer several representations of the same source.
final class StepClipboard {
    static let shared=StepClipboard()
    private let directory=FileManager.default.temporaryDirectory
        .appendingPathComponent("Tongmu-Paste-"+UUID().uuidString,isDirectory:true)
    private var number=0
    func clean(){try? FileManager.default.removeItem(at:directory)}
    deinit {clean()}
    func files(from items:[NSPasteboardItem])throws->[URL]{
        var result=[URL]()
        for item in items {
            if let path=item.string(forType:.fileURL),let file=URL(string:path),file.isFileURL {
                guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                result.append(file);continue
            }
            let formats:[(NSPasteboard.PasteboardType,String)]=[
                (.png,"png"),(.init("public.jpeg"),"jpg"),(.tiff,"tiff"),(.pdf,"pdf")]
            guard let (type,ext)=formats.first(where:{item.types.contains($0.0)}),
                  let bytes=item.data(forType:type),!bytes.isEmpty else{continue}
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            number+=1
            let url=directory.appendingPathComponent("粘贴-"+String(number)+"."+ext)
            try bytes.write(to:url,options:.atomic)
            result.append(url)
        }
        return result
    }
}

// Maintain insertion point, undo history and Chinese IME while expanding.
final class StepTextView:NSTextView {
    var onText:((String)->Void)?
    var onFiles:(([URL],NSRange)->Void)?
    var focusID:UUID?
    var onError:(()->Void)?
    private let edits=UndoManager()
    override var undoManager:UndoManager? {edits}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func didChangeText(){
        super.didChangeText()
        onText?(string)
        invalidateIntrinsicContentSize()
    }
    override func paste(_ sender:Any?){
        do {
            let urls=try StepClipboard.shared.files(from:NSPasteboard.general.pasteboardItems ?? [])
            if urls.isEmpty {super.paste(sender);return}
            onFiles?(urls,selectedRange())
        }catch{onError?()}
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        let flags=event.modifierFlags.intersection([.command,.control,.option,.shift])
        if window?.firstResponder===self,event.keyCode==9,flags == .command || flags == .control {
            paste(nil);return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent){
        if event.keyCode==9 && event.modifierFlags.intersection([.command,.control,.option,.shift]) == .control {
            paste(nil);return
        }
        super.keyDown(with:event)
    }
    override func validateUserInterfaceItem(_ item:NSValidatedUserInterfaceItem)->Bool {
        if item.action == #selector(paste(_:)),NSPasteboard.general.availableType(from:[.fileURL,.png,.tiff,.pdf,.init("public.jpeg")]) != nil {return true}
        return super.validateUserInterfaceItem(item)
    }
}

struct StepText:NSViewRepresentable {
    @Environment(\.isEnabled) private var enabled
    let label:String
    @Binding var text:String
    let attach:([URL],NSRange)->Void
    let error:()->Void
    var focusID:UUID?=nil
    var caret:Int?=nil
    func makeNSView(context:Context)->StepTextView{
        let view=StepTextView(frame:NSRect(x:0,y:0,width:360,height:30))
        view.isRichText=false;view.importsGraphics=false
        view.drawsBackground=false;view.textColor = .labelColor
        view.font = .systemFont(ofSize:15)
        view.isAutomaticQuoteSubstitutionEnabled=false;view.isAutomaticDashSubstitutionEnabled=false
        view.isAutomaticTextReplacementEnabled=false;view.isAutomaticSpellingCorrectionEnabled=false
        view.allowsUndo=true;view.isHorizontallyResizable=false;view.isVerticallyResizable=false
        view.textContainerInset=NSSize(width:0,height:5)
        view.textContainer?.heightTracksTextView=false
        view.textContainer?.lineFragmentPadding=0
        view.textContainer?.containerSize=NSSize(width:360,height:CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView=true
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return view
    }
    func updateNSView(_ view:StepTextView,context:Context){
        let opening=focusID != nil && focusID != view.focusID
        view.focusID=focusID
        view.isEditable=enabled
        view.setAccessibilityLabel(label)
        view.onFiles=attach;view.onError=error
        view.onText={value in if text != value {text=value}}
        if !view.hasMarkedText(),view.string != text {
            view.string=text;view.undoManager?.removeAllActions()
        }
        if opening {
            DispatchQueue.main.async { [weak view] in
                guard let view,view.isEditable,view.focusID==focusID,let w=view.window else{return}
                if w.makeFirstResponder(view) {
                    let end=(view.string as NSString).range(of:"\n").location
                    view.setSelectedRange(NSRange(location:min(caret ?? end,view.string.utf16.count),length:0))
                    view.scrollRangeToVisible(view.selectedRange())
                }
            }
        }
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView view:StepTextView,context:Context)->CGSize?{
        guard let width=proposal.width,width.isFinite,width>0 else{return nil}
        // Reserve the insertion line after a trailing Return.
        let content=text+(text.hasSuffix("\n") ? " ":"")
        let measured=(content as NSString).boundingRect(
            with:CGSize(width:max(floor(width),1),height:.greatestFiniteMagnitude),
            options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:view.font ?? .systemFont(ofSize:15)])
        let height=ceil(measured.height)+2*view.textContainerInset.height+3
        return CGSize(width:width,height:max(29,height))
    }
}
