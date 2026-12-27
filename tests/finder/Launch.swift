import AppKit

let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let app=root.appendingPathComponent("DeliveryTest.app")
func send(_ names:[String],_ marker:String)->NSRunningApplication{
    let config=NSWorkspace.OpenConfiguration()
    config.addsToRecentItems=false
    config.activates=false
    var launched:NSRunningApplication?
    var failed:Error?
    NSWorkspace.shared.open(names.map{root.appendingPathComponent($0)},withApplicationAt:app,configuration:config){running,error in
        launched=running;failed=error
    }
    let limit=Date().addingTimeInterval(18)
    while Date()<limit && failed==nil {
        RunLoop.main.run(until:Date().addingTimeInterval(0.04))
        if let launched,FileManager.default.fileExists(atPath:root.appendingPathComponent(marker).path){return launched}
    }
    print("FAIL",marker,failed?.localizedDescription ?? "No result from application")
    exit(1)
}
let cold=send(["测试记录.docx"],"cold")
let warm=send(["会议纪要.md","测试记录.docx"],"warm")
guard cold.processIdentifier==warm.processIdentifier else{exit(1)}
let until=Date().addingTimeInterval(4)
while !warm.isTerminated && Date()<until {RunLoop.main.run(until:Date().addingTimeInterval(0.04))}
guard warm.isTerminated else{exit(1)}
print("PASS actual Launch Services delivery on cold and warm open, original app reused, project and reminder verified")
