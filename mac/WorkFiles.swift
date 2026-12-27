import Foundation
import Darwin

// Remember exactly the local file that was imported. An editor may save by
// replacing the inode, but a link must not redirect a check to another folder.
struct WorkFile {
    let url:URL
    let key:String
    let parent:String
    let revision=UUID()
    init(_ url:URL,parent:String?=nil) {
        self.url=url.standardizedFileURL
        key=WorkInput.fingerprint(self.url.path)
        self.parent=parent ?? Self.directoryID(self.url)
    }
    private static func directoryID(_ url:URL)->String {
        WorkInput.fingerprint(url.deletingLastPathComponent().resolvingSymlinksInPath().path)
    }

    struct Stamp:Equatable {
        let inode:ino_t
        let size:off_t
        let seconds:Int
        let nanos:Int
        init(_ url:URL)throws{
            var info=stat()
            guard lstat(url.path,&info)==0,info.st_mode & S_IFMT == S_IFREG,
                  info.st_size>0,info.st_size<=32*1024*1024 else{throw WorkInput.ReadFailure.invalid}
            inode=info.st_ino;size=info.st_size
            seconds=info.st_ctimespec.tv_sec;nanos=info.st_ctimespec.tv_nsec
        }
    }
    struct Snapshot {
        var input:WorkInput
        let stamp:Stamp
    }
    func unchanged(since stamp:Stamp?)->Bool {
        guard let stamp,Self.directoryID(url)==parent,let current=try? Stamp(url) else{return false}
        return current==stamp
    }
    func read(after previous:Stamp?=nil)throws->Snapshot? {
        guard url.isFileURL,Self.directoryID(url)==parent else{throw WorkInput.ReadFailure.invalid}
        let before=try Stamp(url)
        if previous==before {return nil}
        let input=try WorkInput.file(URL(fileURLWithPath:url.path))
        guard try Stamp(url)==before,Self.directoryID(url)==parent else{throw WorkInput.ReadFailure.noText}
        return Snapshot(input:input,stamp:before)
    }
}
