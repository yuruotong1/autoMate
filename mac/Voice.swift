import AVFoundation
import Speech

// The microphone stays live across turns. Replace only the per-utterance recognizer.
private final class AudioFeed {
    private let lock=NSLock()
    private var sink:SFSpeechAudioBufferRecognitionRequest?
    private var recent=0.0,lastFrame=0.0,lastSignal=0.0
    private var energy:Float=0
    var levels:(frame:Double,signal:Double,energy:Float){
        lock.lock();defer{lock.unlock()}
        return (lastFrame,lastSignal,energy)
    }
    func replace(_ next:SFSpeechAudioBufferRecognitionRequest?){
        lock.lock()
        let old=sink
        sink=next;recent=0
        lock.unlock()
        old?.endAudio()
    }
    func append(_ buffer:AVAudioPCMBuffer){
        var power:Float=0
        let n=Int(buffer.frameLength)
        if let samples=buffer.floatChannelData?[0],n>0 {
            for i in stride(from:0,to:n,by:8){power+=samples[i]*samples[i]}
        }
        lock.lock()
        guard let sink,n>0 else{lock.unlock();return}
        let rms=sqrt(power/Float((n+7)/8))
        let now=ProcessInfo.processInfo.systemUptime
        lastFrame=now;energy=max(rms,energy*0.80)
        if rms>0.0015 {lastSignal=now}
        if rms>0.007 {recent=now}
        lock.unlock()
        sink.append(buffer)
    }
    var active:Bool {
        lock.lock();defer{lock.unlock()}
        return ProcessInfo.processInfo.systemUptime-recent < 0.36
    }
}

final class Voice:NSObject, AVSpeechSynthesizerDelegate {
    private var microphone:Microphone?
    private var monitor:Timer?
    var meter:((Float,String)->Void)?
    private var signalSince:Double?
    private var warned=false
    private var speaker:AVSpeechSynthesizer?
    private var sample:AVSpeechSynthesizer?
    private var probe:AVSpeechSynthesizer?
    private var recognizer:SFSpeechRecognizer?
    private var task:SFSpeechRecognitionTask?
    private var nextRequest:SFSpeechAudioBufferRecognitionRequest?
    private var finalWait:DispatchWorkItem?
    private var token=0,turn=0
    private var feed=AudioFeed()
    private var draft="",spoken=""
    private var echoUntil=0.0
    private var silence:DispatchWorkItem?,idle:DispatchWorkItem?
    private var canSpeak=false
    var preparing:((String)->Void)?
    var partial:((String)->Void)?
    var submit:((String)->Void)?
    var ended:((String)->Void)?
    private func clean(_ s:String)->String {
        let digits:[Character:Character]=["零":"0","一":"1","二":"2","三":"3","四":"4","五":"5","六":"6","七":"7","八":"8","九":"9","+":"加"]
        return String(s.lowercased().replacingOccurrences(of:"=",with:"等于").map{digits[$0] ?? $0}.filter{$0.isLetter || $0.isNumber})
    }
    private var now:Double {ProcessInfo.processInfo.systemUptime}
    func stop(){
        token+=1;turn+=1
        idle?.cancel();silence?.cancel();idle=nil;silence=nil
        finalWait?.cancel();finalWait=nil;nextRequest=nil
        speaker?.stopSpeaking(at:.immediate);speaker=nil
        sample?.stopSpeaking(at:.immediate);sample=nil
        probe?.stopSpeaking(at:.immediate);probe=nil
        monitor?.invalidate();monitor=nil
        microphone?.stop();microphone=nil;feed.replace(nil)
        feed=AudioFeed();signalSince=nil;warned=false
        task?.cancel();task=nil;recognizer=nil
        draft="";spoken="";echoUntil=0;canSpeak=false
    }
    private func finish(_ message:String){stop();ended?(message)}
    private func armIdle(){
        idle?.cancel()
        let work=DispatchWorkItem{[weak self] in self?.finish("两分钟没有说话，已停止语音")}
        idle=work
        DispatchQueue.main.asyncAfter(deadline:.now()+120,execute:work)
    }
    func speak(_ text:String){
        guard canSpeak,microphone != nil,!text.isEmpty,
              let voice=AVSpeechSynthesisVoice(language:"zh-CN") else{return}
        let phrase=AVSpeechUtterance(string:String(text.prefix(160)))
        phrase.voice=voice
        if speaker==nil {speaker=AVSpeechSynthesizer();speaker?.delegate=self}
        speaker?.stopSpeaking(at:.immediate)
        spoken=clean(phrase.speechString)
        echoUntil=now+1
        speaker?.speak(phrase)
    }
    func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance:AVSpeechUtterance){
        DispatchQueue.main.async { [weak self] in
            guard let self,self.speaker === synthesizer else{return}
            self.echoUntil=self.now+0.8
        }
    }
    func begin(started:@escaping(Bool)->Void){
        stop();let key=token
        func pending(_ label:String){
            preparing?(label)
            DispatchQueue.main.asyncAfter(deadline:.now()+20){[weak self] in
                guard let self,self.token==key,self.microphone==nil else{return}
                self.finish("请在系统弹窗中确认语音和麦克风权限")
            }
        }
        func microphone(){
            guard self.token==key else{return}
            switch AVCaptureDevice.authorizationStatus(for:.audio) {
            case .authorized: self.openInput(started:started)
            case .notDetermined:
                pending("请允许麦克风访问…")
                AVCaptureDevice.requestAccess(for:.audio){ok in DispatchQueue.main.async{
                    guard self.token==key else{return}
                    if ok {self.openInput(started:started)}else{self.finish("未开启麦克风")}
                }}
            default:self.finish("系统隐私设置中未允许麦克风")
            }
        }
        switch SFSpeechRecognizer.authorizationStatus(){
        case .authorized:microphone()
        case .notDetermined:
            pending("请允许语音识别…")
            SFSpeechRecognizer.requestAuthorization{state in DispatchQueue.main.async{
                guard self.token==key else{return}
                if state == .authorized {microphone()}else{self.finish("未开启语音识别")}
            }}
        default:finish("系统隐私设置中未允许语音识别")
        }
    }
    // Render a fixed phrase into memory for the same recognizer, without opening a mic.
    func checkRecognition(){
        stop()
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else{
            finish("请先点麦克风授权语音识别");return
        }
        guard let r=SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")),r.supportsOnDeviceRecognition,r.isAvailable,
              let reader=AVSpeechSynthesisVoice(language:"zh-CN") else{
            finish("本机中文语音暂不可用");return
        }
        recognizer=r
        listen()
        let key=token,id=turn
        let test=AVSpeechSynthesizer()
        sample=test
        let prompt=AVSpeechUtterance(string:"请问三加五等于几")
        prompt.voice=reader;prompt.rate=0.44
        test.write(prompt){[weak self] buffer in
            guard let audio=buffer as? AVAudioPCMBuffer else{return}
            DispatchQueue.main.async {
                guard let self,self.token==key,self.turn==id else{return}
                if audio.frameLength>0 {
                    self.feed.append(audio)
                }else{
                    // A rendered clip, unlike live input, has no room tone at its end.
                    let frames=AVAudioFrameCount(audio.format.sampleRate*0.75)
                    if let tail=AVAudioPCMBuffer(pcmFormat:audio.format,frameCapacity:frames){
                        tail.frameLength=frames
                        for data in UnsafeMutableAudioBufferListPointer(tail.mutableAudioBufferList){
                            if let bytes=data.mData {memset(bytes,0,Int(data.mDataByteSize))}
                        }
                        self.feed.append(tail)
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12){[weak self] in
            guard let self,self.token==key,self.turn==id else{return}
            self.finish("语音自检未收到识别结果")
        }
    }
    // Optional acoustic test. Only submit the fixed question when both operands
    // were heard. Never expose unrelated room audio or change output volume.
    func testMicrophone(){
        begin{[weak self] _ in
            guard let self,let reader=AVSpeechSynthesisVoice(language:"zh-CN") else{return}
            let key=self.token
            let synth=AVSpeechSynthesizer()
            self.probe=synth
            let prompt=AVSpeechUtterance(string:"请问三加五等于多少")
            prompt.voice=reader;prompt.rate=0.43;prompt.volume=0.65
            synth.speak(prompt)
            DispatchQueue.main.asyncAfter(deadline:.now()+9){
                guard self.token==key else{return}
                self.finish(self.feed.levels.signal==0 ? "麦克风没收到测试声，请检查输入和外放":"有声音，但没识别出测试句")
            }
        }
    }
    private func openInput(started:@escaping(Bool)->Void){
        let key=token
        preparing?("正在连接麦克风…")
        guard let r=SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")),r.supportsOnDeviceRecognition,r.isAvailable else{self.finish("本机中文语音识别暂不可用");return}
        let feed=self.feed
        let mic=Microphone(audio:{feed.append($0)},error:{[weak self] message in
            DispatchQueue.main.async {
                guard let self,self.token==key else{return}
                self.finish(message)
            }
        })
        self.microphone=mic;recognizer=r
        canSpeak=AVSpeechSynthesisVoice(language:"zh-CN") != nil
        listen()
        let start=now
        var notified=false
        armIdle()
        mic.start()
        monitor=Timer.scheduledTimer(withTimeInterval:0.15,repeats:true){[weak self] timer in
            guard let self,self.token==key else{timer.invalidate();return}
            let level=feed.levels,t=self.now
            if t-max(start,level.frame)>4 {self.finish("没收到音频，请检查系统输入设备");return}
            guard level.frame>0 else{return}
            if !notified {started(self.canSpeak);notified=true}
            let audible=t-level.signal<0.4
            let quietFor=t-max(start,level.signal)
            let hint:String
            if self.speaker?.isSpeaking==true {
                self.signalSince=nil;hint="正在回答，可打断"
            }else if !self.draft.isEmpty {
                self.signalSince=nil;hint="正在识别…"
            }else if audible || self.signalSince != nil {
                if self.signalSince==nil {self.signalSince=t}
                let waiting=t-(self.signalSince ?? t)
                hint=waiting>3 ? "有声音，未识别出字":"收到声音，识别中…"
                if waiting>5 && !self.warned {
                    self.warned=true;self.signalSince=nil;self.listen()
                }else if waiting>8 {
                    self.finish("有声音但没识别出文字，请检查输入源");return
                }
            }else if quietFor>4 {
                hint="没听到声音，请检查输入"
            }else{
                hint="麦克风已连接"
            }
            self.meter?(level.energy,hint)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+600){
            if self.token==key {self.finish("本次语音已满 10 分钟")}
        }
    }
    private func makeRequest()->SFSpeechAudioBufferRecognitionRequest{
        let req=SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition=true;req.shouldReportPartialResults=true
        return req
    }
    private func listen(){
        guard let recognizer else{return}
        let req=nextRequest ?? makeRequest()
        if nextRequest==nil {feed.replace(req)}
        nextRequest=nil
        turn+=1
        let id=turn,start=now
        task?.cancel()
        task=recognizer.recognitionTask(with:req){[weak self] res,err in
            DispatchQueue.main.async{
                guard let self,self.turn==id else{return}
                if let res {self.hear(res.bestTranscription.formattedString)}
                if res?.isFinal==true && (!self.draft.isEmpty || self.now-start>0.5) {self.commit()}
                else if let err {
                    if self.nextRequest != nil || ((err as NSError).code==1110 && self.now-start>2) {self.commit()}
                    else {self.finish("识别中断，请重新点麦克风")}
                }
            }
        }
    }
    // Apple's partial results replace the whole utterance. Never append them.
    func hear(_ text:String){
        let words=clean(text)
        guard !words.isEmpty,text != draft else{return}
        let playing=speaker?.isSpeaking==true
        if playing {echoUntil=now+0.9}
        if (playing || now<echoUntil) && spoken.contains(words){return}
        if playing {speaker?.stopSpeaking(at:.immediate)}
        signalSince=nil;warned=false
        armIdle()
        draft=text
        if probe==nil {partial?(text)}
        silence?.cancel()
        if nextRequest==nil {settle(by:now+2.2,after:0.85)}
    }
    private func settle(by limit:Double,after delay:Double){
        let id=turn
        let job=DispatchWorkItem{[weak self] in
            guard let self,id==self.turn,!self.draft.isEmpty else{return}
            if self.feed.active && self.now<limit {self.settle(by:limit,after:0.12)}
            else {self.finishUtterance()}
        }
        silence=job
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
    }
    private func finishUtterance(){
        guard recognizer != nil else{commit();return}
        // Collect the next utterance while the previous task finalizes its last word.
        let req=makeRequest(),id=turn
        nextRequest=req
        feed.replace(req)
        let job=DispatchWorkItem{[weak self] in
            guard let self,self.turn==id,self.nextRequest != nil else{return}
            self.commit()
        }
        finalWait=job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:job)
    }
    private func commit(){
        silence?.cancel();silence=nil
        finalWait?.cancel();finalWait=nil
        let text=draft
        draft=""
        if ["停止监听","停止语音","结束对话","退出语音","停止对话"].contains(clean(text)){
            finish("语音已停止");return
        }
        if probe != nil {
            guard text.range(of:"[三3]\\s*[加＋+]\\s*[五5]",options:.regularExpression) != nil else{
                listen();return
            }
            stop()
            submit?(text)
            ended?("麦克风已识别测试算式")
        }else if sample != nil {
            if text.isEmpty {finish("语音自检未识别到文字");return}
            stop()
            submit?(text)
            ended?("自检识别到「"+text+"」")
        }else{
            listen()
            if !text.isEmpty {submit?(text)}
        }
    }
}
