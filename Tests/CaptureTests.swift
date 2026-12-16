import Foundation
import AVFoundation

// No device access, actual recording or TCC prompts. Build separately with
// -D CAPTURE_TESTS or call CaptureTests.run() from the project's test entry point.
enum CaptureTests {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    static func run() throws {
        func check(_ ok: Bool, _ message: String) throws {
            if !ok { throw Failure(message) }
        }

        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2),
              let input = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 480),
              let samples = input.floatChannelData else { throw Failure("Unable to allocate stereo PCM") }
        try check(CapturePCM.owned(input) == nil, "Empty buffers must be skipped")
        input.frameLength = 480
        for i in 0..<480 {
            samples[0][i] = 0
            samples[1][i] = 0
        }
        try check(CapturePCM.level(input) == 0, "Silence should be zero")
        for i in 0..<480 { samples[1][i] = 0.1 }
        try check(abs(CapturePCM.level(input) - 2.0 / 3) < 0.001, "Meter must see the right channel")
        guard let output = CapturePCM.owned(input) else { throw Failure("PCM copy failed") }
        samples[1][0] = 2.0
        try check(output.floatChannelData?[1][0] == 0.1, "Tap buffer must be copied before reuse")
        try check(output.frameLength == 480 && output.format == stereo, "Copy must preserve format and frame count")
        for i in 0..<480 { samples[1][i] = 2.0 }
        try check(CapturePCM.level(input) == 1, "Overload should clamp to 1")

        guard let mono = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
              let raw = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 960),
              let planes = raw.floatChannelData else { throw Failure("Unable to allocate mono PCM") }
        raw.frameLength = 960
        for i in 0..<960 { planes[0][i] = i % 2 == 0 ? Float(0.5) : -0.5 }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                       presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sampleSize = Int(mono.streamDescription.pointee.mBytesPerFrame)
        let status = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: mono.formatDescription,
            sampleCount: 960, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sample
        )
        guard status == noErr, let sample else { throw Failure("Sample creation failed: \(status)") }
        let filled = CMSampleBufferSetDataBufferFromAudioBufferList(
            sample, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: raw.audioBufferList
        )
        guard filled == noErr, let system = CapturePCM.owned(sample) else {
            throw Failure("Core Media buffer copy failed: \(filled)")
        }
        try check(system.frameLength == 960 && system.format.sampleRate == 48_000, "Wrong system sample format")
        try check(system.floatChannelData?[0][0] == 0.5 && system.floatChannelData?[0][959] == -0.5,
                  "System PCM was truncated or reordered")
        try check(abs(CapturePCM.level(system) - 0.899657) < 0.001, "Unexpected system level")
        print("PASS CapturePCM: stereo tap ownership, mono Core Media conversion, level and clipping")
    }
}

#if CAPTURE_TESTS
@main
struct CaptureTestsEntry {
    static func main() throws { try CaptureTests.run() }
}
#endif
