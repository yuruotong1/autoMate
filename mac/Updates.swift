#if canImport(Sparkle)
import AppKit
import Sparkle

// Sparkle owns downloading, signature verification, replacement and relaunch.
// A source build without a release key remains usable without starting a broken updater.
@MainActor final class AppUpdates:NSObject,SPUStandardUserDriverDelegate {
    private var controller:SPUStandardUpdaterController?
    var reminderChanged:(()->Void)?
    private(set) var hasReminder=false {
        didSet {if oldValue != hasReminder {reminderChanged?()}}
    }
    private let automaticItems=NSHashTable<NSMenuItem>.weakObjects()
    private var automaticObservation:NSKeyValueObservation?
    override init(){
        super.init()
        let key=Bundle.main.object(forInfoDictionaryKey:"SUPublicEDKey") as? String ?? ""
        guard Data(base64Encoded:key)?.count == 32 else{return}
        controller=SPUStandardUpdaterController(startingUpdater:false,updaterDelegate:nil,userDriverDelegate:self)
        automaticObservation=controller?.updater.observe(\.automaticallyChecksForUpdates,options:[.new]){[weak self] _,change in
            let enabled=change.newValue ?? false
            MainActor.assumeIsolated {
                self?.automaticItems.allObjects.forEach{$0.state=enabled ? .on:.off}
            }
        }
    }
    func start(){controller?.startUpdater()}
    // Scheduled alerts normally open behind other windows for a dockless app.
    var supportsGentleScheduledUpdateReminders:Bool {true}
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate:Bool,forUpdate update:SUAppcastItem,state:SPUUserUpdateState){
        hasReminder = !state.userInitiated
    }
    func standardUserDriverDidReceiveUserAttention(forUpdate update:SUAppcastItem){hasReminder=false}
    func standardUserDriverWillFinishUpdateSession(){hasReminder=false}
    func showPendingUpdate()->Bool {
        guard hasReminder,let controller,controller.updater.canCheckForUpdates else{return false}
        controller.checkForUpdates(nil)
        return true
    }
    func testReleaseConfiguration(){
        guard let controller else{preconditionFailure("Missing update signing key")}
        let info=Bundle.main.infoDictionary!
        precondition(info["SUEnableAutomaticChecks"] as? Bool == true)
        precondition(info["SUAllowsAutomaticUpdates"] as? Bool == false)
        precondition(info["SUAutomaticallyUpdate"] as? Bool == false)
        precondition(info["SURequireSignedFeed"] as? Bool == true)
        precondition(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
        let menu=NSMenu();menu.autoenablesItems=false;addItems(to:menu)
        precondition(menu.items.count==3 && menu.items[1].target === controller)
        precondition(menu.items[1].action == #selector(SPUStandardUpdaterController.checkForUpdates(_:)))
        let otherMenu=NSMenu();otherMenu.autoenablesItems=false;addItems(to:otherMenu)
        let defaults=UserDefaults.standard
        let saved=defaults.persistentDomain(forName:Bundle.main.bundleIdentifier!)?["SUEnableAutomaticChecks"]
        let before=controller.updater.automaticallyChecksForUpdates
        menu.performActionForItem(at:2)
        let changed=controller.updater.automaticallyChecksForUpdates == !before
            && menu.items[2].state == (before ? .off:.on)
            && otherMenu.items[2].state == menu.items[2].state
        otherMenu.performActionForItem(at:2)
        let restored=controller.updater.automaticallyChecksForUpdates == before
            && menu.items[2].state == (before ? .on:.off)
            && otherMenu.items[2].state == menu.items[2].state
        if let saved {defaults.set(saved,forKey:"SUEnableAutomaticChecks")}
        else{defaults.removeObject(forKey:"SUEnableAutomaticChecks")}
        precondition(changed && restored)
        controller.startUpdater()
        precondition(controller.updater.canCheckForUpdates)
        precondition(!controller.updater.allowsAutomaticUpdates)
        var changes=[Bool]()
        reminderChanged={ [weak self] in changes.append(self?.hasReminder ?? false) }
        hasReminder=true
        standardUserDriverWillFinishUpdateSession()
        precondition(changes == [true,false] && !showPendingUpdate())
        print("PASS Sparkle configuration, both menu toggles, manual installation and startup")
        // No run loop: do not perform a network request.
    }
    func addItems(to menu:NSMenu){
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""
        let label=menu.addItem(withTitle:"桐木 \(version) · \(build)",action:nil,keyEquivalent:"")
        label.isEnabled=false
        let check=menu.addItem(withTitle:"检查更新…",action:#selector(checkForUpdates),keyEquivalent:"")
        check.target=self
        if let controller {
            check.target=controller
            check.action=#selector(SPUStandardUpdaterController.checkForUpdates(_:))
            // The floating panel's menu disables AppKit's automatic validation.
            check.bind(.enabled,to:controller.updater,withKeyPath:"canCheckForUpdates",options:nil)
            let automatic=menu.addItem(withTitle:"自动检查更新",action:#selector(toggleAutomaticChecks),keyEquivalent:"")
            automatic.target=self
            // A writable value binding would toggle again after the action.
            automatic.state=controller.updater.automaticallyChecksForUpdates ? .on:.off
            automaticItems.add(automatic)
        }
    }
    @objc private func checkForUpdates(){
        let alert=NSAlert()
        alert.messageText="这个构建还没有配置更新"
        alert.informativeText="请安装已发布的试用版，之后就能在这里检查并安装更新。"
        alert.addButton(withTitle:"知道了")
        NSApp.activate(ignoringOtherApps:true);alert.runModal()
    }
    @objc private func toggleAutomaticChecks(){
        guard let updater=controller?.updater else{return}
        updater.automaticallyChecksForUpdates.toggle()
    }
}

#else
import AppKit
// Standalone builds and test targets don't require an updater framework.
@MainActor final class AppUpdates {
    var reminderChanged:(()->Void)?
    let hasReminder=false
    func showPendingUpdate()->Bool {false}
    func addItems(to menu:NSMenu){}
    func start(){}
    func testReleaseConfiguration(){preconditionFailure("Sparkle missing from update build")}
}
#endif
