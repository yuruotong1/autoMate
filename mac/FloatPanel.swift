// Adapted from OpenQuack RecordingOverlay.swift (MIT, see vendor/OpenQuack).
import AppKit
import SwiftUI

final class FloatPanel:NSPanel {
    override var canBecomeMain:Bool {false}
    override var canBecomeKey:Bool {true}

    var openMenu:(()->Void)?
    override func sendEvent(_ event:NSEvent){
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)){
            openMenu?()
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
        panel.openMenu=showMenu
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
