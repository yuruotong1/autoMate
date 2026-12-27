import Foundation
import Darwin
import CryptoKit

// One local mirror, not a history. Never revive an old file association
// after a user has removed it or stopped watching the document.
final class WorkStore {
    let file:URL
    private var mirror:URL {file.appendingPathExtension("recovery")}
    private var seal:URL {file.appendingPathExtension("sha256")}
    private var expected:Data?
    private(set) var recovered=false
    private(set) var unprotected=false
    init(_ url:URL){file=url}

    enum Failure:String,LocalizedError {
        case busy="工作台正在保存，请稍后再试。"
        case changed="本机记录已变化，本次修改未保存。请退出其他版本后重新打开桐木。"
        case invalid="记录不完整，未覆盖原有数据。"
        var errorDescription:String? {rawValue}
    }
    private func locked<T>(_ body:() throws->T)throws->T {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,
                                                 attributes:[.posixPermissions:0o700])
        let fd=open(file.appendingPathExtension("lock").path,O_RDWR|O_CREAT|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw CocoaError(.fileWriteNoPermission)}
        defer{close(fd)}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{throw Failure.busy}
        return try body()
    }
    private func read(_ url:URL)throws->Data? {
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        if fd<0 && errno==ENOENT {return nil}
        guard fd>=0 else{throw CocoaError(.fileReadNoPermission)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? handle.close()}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG else{throw Failure.invalid}
        return try handle.readToEnd() ?? Data()
    }
    private func write(_ data:Data,_ url:URL)throws {
        let temp=url.deletingLastPathComponent().appendingPathComponent(".write-"+UUID().uuidString)
        let fd=open(temp.path,O_WRONLY|O_CREAT|O_EXCL,0o600)
        guard fd>=0 else{throw CocoaError(.fileWriteNoPermission)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? FileManager.default.removeItem(at:temp)}
        try handle.write(contentsOf:data)
        try handle.synchronize()
        try handle.close()
        guard rename(temp.path,url.path)==0 else{throw CocoaError(.fileWriteUnknown)}
    }
    private func valid(_ state:WorkLedger)->Bool {
        let ids=Set(state.projects.map(\.id))
        return ids.count==state.projects.count && !ids.contains(WorkTodo.personal)
            && Set(state.todos.map(\.id)).count==state.todos.count
            && Set(state.reports.map(\.id)).count==state.reports.count
            && state.todos.allSatisfy{$0.project==WorkTodo.personal || ids.contains($0.project)}
            && state.reports.allSatisfy{$0.project.map(ids.contains)==true}
            && (state.drafts ?? [:]).allSatisfy{$0.key==$0.value.key && ids.contains($0.value.project)}
            && (state.files ?? [:]).allSatisfy{key,link in state.reports.contains{$0.id==key && $0.project==link.project}}
    }
    private func decode(_ data:Data)->WorkLedger? {
        guard let state=try? JSONDecoder().decode(WorkLedger.self,from:data),valid(state) else{return nil}
        return state
    }
    private func digest(_ data:Data)->Data {Data(SHA256.hash(data:data))}
    func load()throws->WorkLedger {
        try locked {
            let raw=try read(file)
            if let raw,let state=decode(raw) {
                expected=raw
                do {
                    if try read(mirror) != raw {try write(raw,mirror)}
                    if try read(seal) != digest(raw) {try write(digest(raw),seal)}
                } catch {unprotected=true}
                return state
            }
            let copy=try read(mirror),checksum=try read(seal)
            if raw==nil && copy==nil && checksum==nil {return WorkLedger()}
            guard let copy,digest(copy)==checksum,let state=decode(copy) else{throw WorkLedger.Error.damaged}
            if let raw {try write(raw,file.appendingPathExtension("damaged-"+UUID().uuidString))}
            try write(copy,file)
            recovered=true
            expected=copy
            return state
        }
    }
    func save(_ state:WorkLedger)throws {
        guard valid(state) else{throw Failure.invalid}
        let raw=try JSONEncoder().encode(state)
        try locked {
            guard try read(file)==expected else{throw Failure.changed}
            // Stage the mirror first. Only a committed mirror can recover an
            // unreadable primary. A healthy primary repairs interrupted writes.
            try write(raw,mirror)
            do {try write(raw,file)}
            catch {unprotected=true;throw error}
            expected=raw
            do {try write(digest(raw),seal);unprotected=false}
            catch {unprotected=true}
        }
    }
}
