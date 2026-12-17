import Foundation
import Accelerate
import CoreMedia
import AVFoundation
import ScreenCaptureKit
import os

private enum CaptureFailure: LocalizedError {
    case noSource, microphonePermission, missingMicrophone, microphoneStart
    case displayPermission, missingDisplay, systemStart, systemStopped, deviceChanged
    case audioFormat, overloaded

    var errorDescription: String? {
        switch self {
        case .noSource:
            return "请先选择电脑声音或麦克风。"
        case .microphonePermission:
            return "请在“系统设置 → 隐私与安全性 → 麦克风”中允许译澜使用麦克风，然后重试。"
        case .missingMicrophone:
            return "没有可用的麦克风。请在“系统设置 → 声音 → 输入”中选择可用设备。"
        case .microphoneStart:
            return "无法启动麦克风。请检查默认输入设备和麦克风权限，然后重试。"
        case .displayPermission:
            return "请在“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”中允许译澜采集电脑声音，按系统提示重新打开应用。"
        case .missingDisplay:
            return "未检测到可用显示器。请连接或唤醒显示器，或改用麦克风。"
        case .systemStart:
            return "无法启动电脑声音采集。请检查“屏幕与系统音频录制”权限和默认输出设备，然后重试。"
        case .systemStopped:
            return "电脑声音采集已中断。请检查系统录制权限，重新开始采集。"
        case .deviceChanged:
            return "麦克风连接已中断。请检查“系统设置 → 声音 → 输入”，重新开始采集。"
        case .audioFormat:
            return "当前设备的声音格式不可用。请检查音频设备设置，重新开始采集。"
        case .overloaded:
            return "声音处理跟不上播放速度。请关闭占用较多资源的应用后重试。"
        }
    }

    static func system(_ error: Error, starting: Bool) -> Self {
        let e = error as NSError
        if e.domain == SCStreamErrorDomain {
            switch e.code {
            case -3801: return .displayPermission
            case -3814, -3815: return .missingDisplay
            default: break
            }
        }
        return starting ? .systemStart : .systemStopped
    }
}

// Neither tap buffers nor Core Media's internal pointers may escape a callback.
enum CapturePCM {
    static func owned(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let count = source.frameLength
        guard count > 0, let result = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: count)
        else { return nil }
        result.frameLength = count
        let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: source.audioBufferList))
        let dst = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
        guard src.count == dst.count else { return nil }
        for i in src.indices {
            guard let from = src[i].mData, let to = dst[i].mData,
                  src[i].mDataByteSize >= dst[i].mDataByteSize else { return nil }
            memcpy(to, from, Int(dst[i].mDataByteSize))
        }
        return result
    }

    static func owned(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0, frames <= Int(Int32.max), CMSampleBufferDataIsReady(sample),
              let description = CMSampleBufferGetFormatDescription(sample),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              asbd.pointee.mFormatID == kAudioFormatLinearPCM,
              let format = AVAudioFormat(streamDescription: asbd),
              let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return nil }
        result.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sample, at: 0, frameCount: Int32(frames), into: result.mutableAudioBufferList
        )
        return status == noErr ? result : nil
    }

    // Peak across channels, RMS within each channel. Map -60...0 dBFS to the meter.
    static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard buffer.frameLength > 0 else { return 0 }
        let length = vDSP_Length(buffer.frameLength)
        let stride = vDSP_Stride(buffer.stride)
        var rms: Float = 0
        if let channels = buffer.floatChannelData {
            for index in 0..<Int(buffer.format.channelCount) {
                var value: Float = 0
                vDSP_rmsqv(channels[index], stride, &value, length)
                if value.isFinite { rms = max(rms, value) }
            }
        } else if let channels = buffer.int16ChannelData {
            for index in 0..<Int(buffer.format.channelCount) {
                var sum = 0.0
                for frame in 0..<Int(length) {
                    let value = Double(channels[index][frame * Int(stride)]) / 32768
                    sum += value * value
                }
                rms = max(rms, Float(sqrt(sum / Double(length))))
            }
        }
        guard rms > 0 else { return 0 }
        return min(1, max(0, 1 + log10(Double(rms)) / 3))
    }
}

// ScreenCaptureKit and the microphone tap run on different queues. Keep the
// callbacks independent, including when the speech recognizer applies backpressure.
final class CapturePipe: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private struct State {
        var accepting = true
        var closing = false
        var levels: [Channel: Double] = [:]
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let microphoneQueue = DispatchQueue(label: "lingowave.live.mic", qos: .userInitiated)
    private let microphoneCopies = DispatchGroup()
    private let micSlots = DispatchSemaphore(value: 16)
    let systemQueue = DispatchQueue(label: "lingowave.live.system", qos: .userInitiated)
    private let push: @Sendable (Channel, AVAudioPCMBuffer) -> Void
    private let report: @MainActor (String) -> Void

    init(push: @escaping @Sendable (Channel, AVAudioPCMBuffer) -> Void,
         report: @escaping @MainActor (String) -> Void) {
        self.push = push
        self.report = report
        super.init()
    }

    func takeLevels() -> [Channel: Double] {
        state.withLock {
            let output = $0.levels
            $0.levels.removeAll(keepingCapacity: true)
            return output
        }
    }

    func invalidate() { state.withLock { $0.accepting = false } }

    // Stop admitting microphone taps immediately. ScreenCaptureKit already
    // queued the last system buffers on a serial queue. Put the cutoff on
    // that queue so those buffers, and only those buffers, can finish.
    func beginClose() {
        state.withLock { $0.closing = true }
        systemQueue.async { [self] in invalidate() }
    }

    fileprivate func fail(_ error: CaptureFailure) {
        let first = state.withLock { current -> Bool in
            guard current.accepting, !current.closing else { return false }
            current.accepting = false
            return true
        }
        if first {
            Task { @MainActor [report] in report(error.localizedDescription) }
        }
    }

    func microphone(_ input: AVAudioPCMBuffer) {
        guard input.frameLength > 0, state.withLock({ current in
            guard current.accepting, !current.closing else { return false }
            microphoneCopies.enter()
            return true
        }) else { return }
        defer { microphoneCopies.leave() }
        guard micSlots.wait(timeout: .now()) == .success else { fail(.overloaded); return }
        guard let buffer = CapturePCM.owned(input) else {
            micSlots.signal()
            fail(.audioFormat)
            return
        }
        microphoneQueue.async { [self] in
            defer { micSlots.signal() }
            deliver(buffer, channel: .mic)
        }
    }

    private func deliver(_ buffer: AVAudioPCMBuffer, channel: Channel) {
        let level = CapturePCM.level(buffer)
        let active = state.withLock { current -> Bool in
            // A microphone buffer copied before stop is already ours. Drain it even
            // after the tap has been invalidated, then finalize the recognizer.
            guard current.accepting || channel == .mic else { return false }
            current.levels[channel] = max(level, current.levels[channel] ?? 0)
            return true
        }
        if active { push(channel, buffer) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        systemAudio(sampleBuffer)
    }

    func systemAudio(_ sampleBuffer: CMSampleBuffer) {
        guard sampleBuffer.isValid, sampleBuffer.dataReadiness == .ready,
              sampleBuffer.numSamples > 0, state.withLock({ $0.accepting }) else { return }
        guard let buffer = CapturePCM.owned(sampleBuffer) else { fail(.audioFormat); return }
        deliver(buffer, channel: .system)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        fail(.system(error, starting: false))
    }

    func drain() async {
        // A tap that just passed admission may still be copying its buffer.
        // Notify on the serial delivery queue after all such copies enqueue.
        await withCheckedContinuation { continuation in
            microphoneCopies.notify(queue: microphoneQueue) { continuation.resume() }
        }
        await withCheckedContinuation { continuation in
            systemQueue.async { continuation.resume() }
        }
    }
}

@MainActor
private final class CaptureRun {
    let pipe: CapturePipe
    private var stream: SCStream?
    private var startup: Task<Void, Error>?
    private var engine: AVAudioEngine?
    private var deviceObserver: NSObjectProtocol?
    private var meter: Task<Void, Never>?

    init(pipe: CapturePipe) { self.pipe = pipe }

    func startSystem(_ display: SCDisplay) async throws {
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = false
        config.sampleRate = 48_000
        config.channelCount = 1
        // No .screen output, video callback, recorder, or file sink is registered.
        config.showsCursor = false
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let source = SCStream(filter: filter, configuration: config, delegate: pipe)
        try source.addStreamOutput(pipe, type: .audio, sampleHandlerQueue: pipe.systemQueue)
        stream = source
        let pending = Task { try await source.startCapture() }
        startup = pending
        try await pending.value
        startup = nil
    }

    func startMicrophone() throws {
        guard AVCaptureDevice.default(for: .audio) != nil else { throw CaptureFailure.missingMicrophone }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureFailure.missingMicrophone }
        engine = audio
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { @Sendable [pipe] buffer, _ in
            pipe.microphone(buffer)
        }
        audio.prepare()
        do { try audio.start() } catch { throw CaptureFailure.microphoneStart }
        deviceObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: audio, queue: nil
        ) { [weak self] _ in
            // Never block the engine's notification queue on the main thread.
            Task { @MainActor [weak self] in
                guard let self, let audio = self.engine,
                      !audio.isRunning || audio.inputNode.outputFormat(forBus: 0) != format else { return }
                self.pipe.fail(.deviceChanged)
            }
        }
    }

    func startMeters(_ channels: Set<Channel>, onLevel: @escaping @MainActor (Channel, Double) -> Void) {
        meter = Task { @MainActor [pipe] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { break }
                let levels = pipe.takeLevels()
                for channel in channels { onLevel(channel, levels[channel] ?? 0) }
            }
        }
    }

    func close() async {
        meter?.cancel()
        meter = nil
        if let observer = deviceObserver { NotificationCenter.default.removeObserver(observer) }
        deviceObserver = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        if let stream {
            // A stop during startup must not leave a stream starting after stop returns.
            _ = await startup?.result
            try? await stream.stopCapture()
            try? stream.removeStreamOutput(pipe, type: .audio)
        }
        stream = nil
        await pipe.drain()
    }
}

@MainActor
final class AudioCapture {
    private var run: CaptureRun?
    private var closing: Task<Void, Never>?
    private var revision: UInt64 = 0

    deinit {
        if let current = run {
            current.pipe.invalidate()
            Task { @MainActor in await current.close() }
        }
    }

    func start(channels: Set<Channel>,
               onBuffer: @escaping @Sendable (Channel, AVAudioPCMBuffer) -> Void,
               onLevel: @escaping @MainActor (Channel, Double) -> Void,
               onError: @escaping @MainActor (String) -> Void) async throws {
        revision &+= 1
        let ticket = revision
        await release()
        try verify(ticket)
        guard !channels.isEmpty else { throw CaptureFailure.noSource }

        if channels.contains(.mic) {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            try verify(ticket)
            guard allowed else { throw CaptureFailure.microphonePermission }
        }

        var display: SCDisplay?
        if channels.contains(.system) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                try verify(ticket)
                guard let first = content.displays.first else { throw CaptureFailure.missingDisplay }
                display = first
            } catch {
                try verify(ticket)
                if let issue = error as? CaptureFailure { throw issue }
                throw CaptureFailure.system(error, starting: true)
            }
        }

        let pipe = CapturePipe(push: onBuffer) { [weak self] message in
            guard let self, self.revision == ticket else { return }
            self.revision &+= 1
            self.beginClose()
            onError(message)
        }
        let current = CaptureRun(pipe: pipe)
        run = current
        do {
            if let display { try await current.startSystem(display) }
            try verify(ticket)
            if channels.contains(.mic) { try current.startMicrophone() }
            try verify(ticket)
            current.startMeters(channels, onLevel: onLevel)
        } catch {
            if revision == ticket { await release() }
            try verify(ticket)
            if let issue = error as? CaptureFailure { throw issue }
            throw CaptureFailure.system(error, starting: true)
        }
    }

    func stop() async {
        revision &+= 1
        await release()
    }

    private func verify(_ ticket: UInt64) throws {
        guard ticket == revision else { throw CancellationError() }
        try Task.checkCancellation()
    }

    private func release() async {
        beginClose()
        await closing?.value
    }

    // Concurrent stop calls and immediate restarts must wait for the same teardown.
    private func beginClose() {
        guard let current = run else { return }
        run = nil
        current.pipe.beginClose()
        closing = Task { await current.close() }
    }
}
