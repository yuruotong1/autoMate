import Foundation

struct Finding:Decodable {let state:String;var completed:Bool?,evidence:String?,i:Int?,at:Int?,key:String?,note:String?,answer:String?,via:String?,box:[Double]?,others:[[Double]]?}


// A single JSONL session per observation. All I/O and idle cleanup are serialized.
// Manual commands have their own short-lived sessions and never queue behind OCR.
final class LocalChecker {
    static let hasModel:Bool = {
        guard let binary=Bundle.main.executableURL,let resources=Bundle.main.resourceURL else{return false}
        let bin=binary.deletingLastPathComponent()
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first
        let model="gemma-4-E2B-it.litertlm"
        let locations=[resources,Bundle.main.bundleURL.deletingLastPathComponent(),support?.appendingPathComponent("桐木/Models")]
        return FileManager.default.isExecutableFile(atPath:bin.appendingPathComponent("LocalChat").path) &&
            locations.compactMap{$0}.contains{FileManager.default.isReadableFile(atPath:$0.appendingPathComponent(model).path)}
    }()
    private let queue = DispatchQueue(label:"studio.local-checker",qos:.utility)
    // The serial I/O queue may be blocked in a read. Signal only this instance's
    // active bridge, which cancels its current inference and remains reusable.
    private let lock=NSLock()
    private var active:Process?
    func interruptReply(){
        lock.lock();defer{lock.unlock()}
        if let child=active,child.isRunning {child.interrupt()}
    }
    private let idleTimeout:TimeInterval
    private let requestTimeout:TimeInterval
    init(idleTimeout:TimeInterval=45,requestTimeout:TimeInterval=25){
        self.idleTimeout=idleTimeout;self.requestTimeout=requestTimeout
    }
    private var process: Process?
    private var writer: FileHandle?
    private var reader: FileHandle?
    private var expiry: DispatchWorkItem?
    private(set) var launches = 0

    func submit(_ data:Data, completion:@escaping(Finding?)->Void) {
        queue.async {
            let result=self.exchange(data)
            DispatchQueue.main.async {completion(result)}
        }
    }

    func close() {queue.async {self.shutdown()}}

    static func once(_ data:Data)->Finding? {
        let checker=LocalChecker()
        return checker.queue.sync {
            defer {checker.shutdown()}
            return checker.exchange(data)
        }
    }

    private func shutdown(){
        expiry?.cancel()
        expiry=nil
        try? writer?.close() // EOF lets desktop.mjs close both stdio MCP servers.
        writer=nil
        try? reader?.close()
        reader=nil
        if let child=process {
            DispatchQueue.global().asyncAfter(deadline:.now()+2) {
                if child.isRunning {child.terminate()}
            }
        }
        process=nil
    }

    private func launch() throws {
        guard let resources=Bundle.main.resourceURL,let app=Bundle.main.executableURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        let child=Process(), stdin=Pipe(), stdout=Pipe()
        child.executableURL=app.deletingLastPathComponent().appendingPathComponent("node")
        child.arguments=[resources.appendingPathComponent("assist/desktop.mjs").path]
        child.currentDirectoryURL=resources
        child.standardInput=stdin
        child.standardOutput=stdout
        child.standardError=FileHandle.nullDevice
        child.environment=["PATH":"/usr/bin:/bin","HOME":NSHomeDirectory(),"TMPDIR":NSTemporaryDirectory()]
        guard fcntl(stdin.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1) != -1 else {
            throw CocoaError(.fileWriteUnknown)
        }
        try child.run()
        launches+=1
        process=child
        writer=stdin.fileHandleForWriting
        reader=stdout.fileHandleForReading
    }

    private func exchange(_ data:Data)->Finding? {
        expiry?.cancel()
        do {
            if process?.isRunning != true {shutdown();try launch()}
            guard let child=process,let writer,let reader else{return nil}
            lock.lock();active=child;lock.unlock()
            defer {lock.lock();active=nil;lock.unlock()}
            let watchdog=DispatchWorkItem{if child.isRunning {child.terminate()}}
            DispatchQueue.global().asyncAfter(deadline:.now()+requestTimeout,execute:watchdog)
            defer {watchdog.cancel()}
            try writer.write(contentsOf:data+Data([10]))
            var bytes=Data()
            while bytes.last != 10 {
                let part=reader.availableData
                guard !part.isEmpty,bytes.count+part.count<=1_000_000 else{throw CocoaError(.fileReadCorruptFile)}
                bytes.append(part)
            }
            let finding=try JSONDecoder().decode(Finding.self,from:bytes)
            if finding.state=="failed" {shutdown();return finding}
            let task=DispatchWorkItem{[weak self] in self?.shutdown()}
            expiry=task
            queue.asyncAfter(deadline:.now()+idleTimeout,execute:task)
            return finding
        } catch {
            shutdown()
            return nil
        }
    }
}
