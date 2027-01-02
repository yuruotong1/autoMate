// Adapted from OpenQuack RecordingOverlay.swift (MIT, see vendor/OpenQuack).
import AppKit
import SwiftUI

final class FloatPanel:NSPanel {
    override var canBecomeMain:Bool {false}
    private weak var assistant:Assistant?
    #if SKYCUA_DIRECT
    // Only the input field needs the keyboard. Guides and the icon are passive.
    override var canBecomeKey:Bool {assistant?.compact==false && assistant?.panelRun==nil}

    func showPassively(){
        // Let AppKit return keyboard ownership before putting the icon back.
        // Calling resignKey() directly only runs the resignation callbacks.
        if isKeyWindow {orderOut(nil)}
        orderFrontRegardless()
    }
    #else
    // A collapsed icon must not take the keyboard after a document sheet closes.
    override var canBecomeKey:Bool {assistant?.compact==false}
    #endif

    var contextMenuAction:(()->Void)?
    override func sendEvent(_ event:NSEvent){
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)){
            contextMenuAction?()
            return
        }
        super.sendEvent(event)
    }
    static func make(model:Assistant,showMenu:@escaping()->Void)->FloatPanel {
        let host=NSHostingView(rootView:Mini(model:model,showMenu:showMenu))
        host.sizingOptions=[]
        host.frame=NSRect(origin:.zero,size:model.miniSize)
        let panel=FloatPanel(contentRect:host.frame,styleMask:[.borderless,.nonactivatingPanel],
                             backing:.buffered,defer:false)
        panel.assistant=model
        panel.contentView=host
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.hasShadow=true
        panel.level = .floating
        panel.isFloatingPanel=true
        panel.hidesOnDeactivate=false
        panel.isReleasedWhenClosed=false
        panel.collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.isMovableByWindowBackground=true
        let cursor=NSEvent.mouseLocation
        if let visible=(NSScreen.screens.first{$0.frame.contains(cursor)} ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x:visible.midX-panel.frame.width/2,y:visible.maxY-panel.frame.height-12))
        }
        return panel
    }
}
