import Foundation
import Accelerate
import CoreVideo

// Adapted from Open Skydive's src/capture.rs (MIT). Compare a small luma
// signature before encoding. Localized changes also count for small form edits.
struct ScreenPrint {
    static let width = 384, height = 240
    let luma: [UInt8]

    init(luma: [UInt8]) { self.luma = luma }

    init?(pixel: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixel, .readOnly) == kCVReturnSuccess else {return nil}
        defer {CVPixelBufferUnlockBaseAddress(pixel, .readOnly)}
        guard let base = CVPixelBufferGetBaseAddress(pixel) else {return nil}
        var source = vImage_Buffer(data: base, height: UInt(CVPixelBufferGetHeight(pixel)),
            width: UInt(CVPixelBufferGetWidth(pixel)), rowBytes: CVPixelBufferGetBytesPerRow(pixel))
        let w = Self.width, h = Self.height
        var bytes = [UInt8](repeating: 0, count: w*h*4)
        let err = bytes.withUnsafeMutableBytes { raw in
            var dest = vImage_Buffer(data: raw.baseAddress, height: UInt(h), width: UInt(w), rowBytes: w*4)
            return vImageScale_ARGB8888(&source, &dest, nil, vImage_Flags(kvImageNoFlags))
        }
        guard err == kvImageNoError else {return nil}
        var gray = [UInt8](repeating: 0, count: w*h)
        for i in gray.indices {
            let j = i*4
            gray[i] = UInt8((Int(bytes[j])+6*Int(bytes[j+1])+3*Int(bytes[j+2]))/10)
        }
        luma = gray
    }

    func differs(from other: ScreenPrint) -> Bool {
        guard !luma.isEmpty, luma.count == other.luma.count else {return true}
        var sum = 0, edited = 0, peak = 0
        for i in luma.indices {
            let d = abs(Int(luma[i])-Int(other.luma[i]))
            sum += d
            if d >= 18 {edited += 1}
            peak=max(peak,d)
            // A narrow blinking caret tends to produce a few low-contrast pixels.
            if edited >= 16 || (edited >= 4 && peak >= 56) {return true}
        }
        return sum*2 >= 3*luma.count
    }
}

// Marigold's SalienceGate (MIT), adapted for a single opt-in window.
// No system-wide input event monitor, clipboard reader, or fixed polling loop.
struct WatchPolicy {
    static let settle: TimeInterval = 0.7
    static let minFireGap: TimeInterval = 3
    private var observed: ScreenPrint?
    private var processed: ScreenPrint?
    private var lastFireAt: TimeInterval = -.infinity
    private(set) var due: TimeInterval?

    mutating func change(_ frame: ScreenPrint, at now: TimeInterval) -> Bool {
        if let observed, !frame.differs(from: observed) {return false}
        observed = frame
        if let processed, !frame.differs(from: processed) {
            due = nil
        } else {
            due = max(now + Self.settle, lastFireAt + Self.minFireGap)
        }
        return true
    }

    mutating func fire(at now: TimeInterval) -> Bool {
        guard let due, now >= due else {return false}
        self.due = nil
        lastFireAt = now
        return true
    }

    mutating func acknowledge() {processed = observed}
}

struct HintBudget {
    private var recent: [(id:String, time:TimeInterval)] = []
    mutating func allow(_ id:String, at now:TimeInterval) -> Bool {
        recent.removeAll{now - $0.time >= 60}
        guard recent.count < 4, !recent.contains(where:{$0.id == id}) else {return false}
        recent.append((id,now))
        return true
    }
}
