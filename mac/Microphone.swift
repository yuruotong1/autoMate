import AVFoundation

// One session per explicit start. Use the system's default input without
// changing the device, gain, permissions or system-wide voice processing.
final class Microphone:NSObject,AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session=AVCaptureSession()
    private let queue=DispatchQueue(label:"local.tongmu.microphone",qos:.userInitiated)
    private let callback:(AVAudioPCMBuffer)->Void
    private let fail:(String)->Void
    private var stopped=false
    private static let rate=16000.0
    private let format=AVAudioFormat(standardFormatWithSampleRate:Microphone.rate,channels:1)!
    init(audio:@escaping(AVAudioPCMBuffer)->Void,error:@escaping(String)->Void) {
        callback=audio;fail=error
    }
    func start(){
        queue.async{
            guard !self.stopped else{return}
            guard let device=AVCaptureDevice.default(for:.audio),
                  let input=try? AVCaptureDeviceInput(device:device),self.session.canAddInput(input)
            else{self.fail("系统默认麦克风不可用");return}
            self.session.addInput(input)
            let output=AVCaptureAudioDataOutput()
            output.audioSettings=[AVFormatIDKey:kAudioFormatLinearPCM,
                                  AVSampleRateKey:Self.rate,AVNumberOfChannelsKey:1,
                                  AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,
                                  AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
            output.setSampleBufferDelegate(self,queue:self.queue)
            guard self.session.canAddOutput(output) else{self.fail("无法连接麦克风输出");return}
            self.session.addOutput(output)
            self.session.startRunning()
            if !self.session.isRunning {self.fail("麦克风启动失败")}
        }
    }
    func stop(){
        queue.async{
            self.stopped=true
            for case let output as AVCaptureAudioDataOutput in self.session.outputs {
                output.setSampleBufferDelegate(nil,queue:nil)
            }
            if self.session.isRunning {self.session.stopRunning()}
        }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection){
        guard !stopped,sampleBuffer.isValid,let data=sampleBuffer.dataBuffer,
              let description=sampleBuffer.formatDescription,
              let spec=CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else{return}
        let n=sampleBuffer.numSamples
        guard n>0,n<=16000 else{return}
        guard spec.mSampleRate==Self.rate,spec.mChannelsPerFrame==1,spec.mBitsPerChannel==32,
              spec.mFormatFlags & kAudioFormatFlagIsFloat != 0 else{
            stopped=true;fail("麦克风格式不支持，请检查输入设备");return
        }
        guard let pcm=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n)),
              let dst=pcm.floatChannelData?[0] else{return}
        pcm.frameLength=AVAudioFrameCount(n)
        guard CMBlockBufferCopyDataBytes(data,atOffset:0,dataLength:n*4,destination:dst)==noErr else{return}
        callback(pcm)
    }
}
