import AppKit

func installDeliveryProbe(_ desk:Desk) {
    guard let id=Bundle.main.bundleIdentifier,id.hasPrefix("local.tongmu.test.") else{exit(1)}
    let root=Bundle.main.bundleURL.deletingLastPathComponent()
    desk.center=WorkCenter(model:desk.model,store:root.appendingPathComponent("test.json"))
    UserDefaults.standard.register(defaults:["seen-workspace-v1":true])
    var cold=true
    let timeout=Date().addingTimeInterval(28)
    Timer.scheduledTimer(withTimeInterval:0.2,repeats:true){ timer in
        if Date()>timeout {exit(1)}
        let center=desk.center
        guard !center.busy,let window=desk.home,window.isVisible,let view=window.contentView,
              center.ledger.projects.count==1,center.ledger.projects.first?.code=="FA-808",
              let report=center.ledger.reports.first(where:{$0.title=="测试记录.docx"}),report.issues.count==2 else{return}
        if cold {
            guard center.intakeRequest==1,center.selection==report.project else{return}
            view.layoutSubtreeIfNeeded()
            guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{exit(1)}
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("window.png"))
            cold=false
            window.orderOut(nil)
            try! Data().write(to:root.appendingPathComponent("cold"))
        }else if center.intakeRequest==3,center.openedKeys.count==2,center.ledger.todos.count==1,
                center.ledger.reports.count==2,center.ledger.todos[0].title=="补交记录" {
            timer.invalidate()
            try! Data().write(to:root.appendingPathComponent("warm"))
            UserDefaults.standard.removePersistentDomain(forName:id)
            NSApp.terminate(nil)
        }
    }
}
