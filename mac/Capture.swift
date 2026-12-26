import AppKit
import ScreenCaptureKit
import CoreImage
import Speech
import AVFoundation

final class WindowReader: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private lazy var picker = SCContentSharingPicker.shared
    private var waiting = false
    private lazy var ci = CIContext(options:[.useSoftwareRenderer:true])
    private let queue = DispatchQueue(label:"studio.ocr")
    private var lastData: Data?
    var frame: ((Data)->Void)?
    var status: ((Bool,String)->Void)?
    func select() {
        if stream != nil || waiting { stop(); return }
        waiting = true
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "local.tongmu.mini"]
        config.allowsChangingSelectedContent = false
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        picker.present()
    }
    func stop(_ message:String = "") {
        let old = stream
        stream = nil; waiting = false
        old?.stopCapture { _ in }
        picker.remove(self); picker.isActive = false
        queue.async { self.lastData=nil }
        status?(false,message)
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { if self.waiting { self.stop() } }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { self.stop("未能打开窗口选择器") }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async {
            guard self.waiting, filter.style == .window else { self.stop();return }
            self.waiting=false
            let c = SCStreamConfiguration(), r=filter.contentRect
            let ratio = min(2,1600/max(1,r.width),1400/max(1,r.height))
            c.width=max(2,Int(r.width*ratio)/2*2); c.height=max(2,Int(r.height*ratio)/2*2)
            c.capturesAudio=false; c.showsCursor=false; c.queueDepth=3
            c.minimumFrameInterval=CMTime(value:2,timescale:1)
            c.pixelFormat=kCVPixelFormatType_32BGRA
            let s=SCStream(filter:filter,configuration:c,delegate:self)
            self.stream=s
            do {
                try s.addStreamOutput(self,type:.screen,sampleHandlerQueue:self.queue)
                s.startCapture { error in DispatchQueue.main.async {
                    guard self.stream === s else { return }
                    if error != nil { self.stop("无法读取所选窗口");return }
                    self.status?(true,"")
                }}
            } catch { self.stop("窗口观察未开启") }
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if self.stream === stream {self.stop("窗口观察已停止")} }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pixel=sampleBuffer.imageBuffer else{return}
        let img=CIImage(cvPixelBuffer:pixel)
        guard let cg=ci.createCGImage(img,from:img.extent),
              let data=NSBitmapImageRep(cgImage:cg).representation(using:.jpeg,properties:[.compressionFactor:0.84]),
              data != lastData else{return}
        lastData=data
        DispatchQueue.main.async { if self.stream === stream {self.frame?(data)} }
    }
}
final class Voice {
    private lazy var engine=AVAudioEngine()
    private var task:SFSpeechRecognitionTask?
    private var installed=false
    private var token=0
    func stop(){
        token+=1
        if installed {engine.stop();engine.inputNode.removeTap(onBus:0);installed=false}
        task?.cancel();task=nil
    }
    func begin(started:@escaping()->Void,_ result:@escaping(String,Bool)->Void){
        stop();let key=token
        SFSpeechRecognizer.requestAuthorization { state in
            DispatchQueue.main.async {
                guard key==self.token else{return}
                guard state == .authorized else{result("未开启语音识别",true);return}
                AVCaptureDevice.requestAccess(for:.audio) { ok in DispatchQueue.main.async {
                    guard self.token==key else{return}
                    guard ok, let r=SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")),r.supportsOnDeviceRecognition,r.isAvailable else{result("本机中文听写暂不可用",true);return}
                    self.engine=AVAudioEngine()
                    let input=self.engine.inputNode,fmt=input.outputFormat(forBus:0)
                    guard fmt.sampleRate>0,fmt.channelCount>0 else{result("未检测到麦克风",true);return}
                    let req=SFSpeechAudioBufferRecognitionRequest()
                    req.requiresOnDeviceRecognition=true; req.shouldReportPartialResults=true
                    input.installTap(onBus:0,bufferSize:1024,format:fmt){buffer,_ in req.append(buffer)}
                    self.installed=true
                    do{try self.engine.start()}catch{self.stop();result("听写启动失败",true);return}
                    started()
                    self.task=r.recognitionTask(with:req){res,err in DispatchQueue.main.async{
                        guard key==self.token else{return}
                        if let res=res{result(res.bestTranscription.formattedString,false)}
                        if err != nil || res?.isFinal == true {self.stop();result("",true)}
                    }}
                    DispatchQueue.main.asyncAfter(deadline:.now()+45){if self.token==key{self.stop();result("",true)}}
                }}
            }
        }
    }
}
