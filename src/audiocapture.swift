// Захват звука одной программы: процессный tap Core Audio через приватное агрегатное
// устройство, ресемплинг в 22050 Гц моно через AVAudioConverter — как _coretap.py +
// _threaded.py + _soundcard.py. Частоту берём из формата tap, числом в код не пишем.
import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

struct AudioTapError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class ProcessTapSource {
    let pid: Int32
    let sampleRate: Double = 22050
    private let maxFrames: Int
    private var tap: AudioObjectID = 0
    private var device: AudioObjectID = 0
    private var ioProc: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var buffer: [Float] = []
    private var closed = false

    init(pid: Int32, maxSeconds: Double = 4.0) {
        self.pid = pid
        self.maxFrames = Int(maxSeconds * 22050)
    }

    private func addr(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func open() throws {
        // pid -> номер процесса в Core Audio; 0, если процесс ещё не трогал звук.
        var object = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var pidArg = pid
        var a = addr(kAudioHardwarePropertyTranslatePIDToProcessObject)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a,
                                            UInt32(MemoryLayout<pid_t>.size), &pidArg, &size, &object)
        if st != noErr { throw AudioTapError(message: "не удалось подключиться к звуку игры: поиск программы, код \(st)") }
        if object == 0 { throw AudioTapError(message: "игра ещё не играла звук; включите в ней звук и попробуйте снова") }

        let about = CATapDescription(monoMixdownOfProcesses: [object])
        about.isPrivate = true
        about.muteBehavior = .unmuted
        about.name = "Siliwave"
        var made = AudioObjectID(0)
        let st2 = AudioHardwareCreateProcessTap(about, &made)
        if st2 != noErr { throw AudioTapError(message: "не удалось подключиться к звуку игры: захват, код \(st2)") }
        tap = made

        // Формат берём из самого tap: на этом Mac приходило 48000 Гц, числом не пишем.
        var fmt = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout.size(ofValue: fmt))
        var fa = addr(kAudioTapPropertyFormat)
        let st3 = AudioObjectGetPropertyData(tap, &fa, 0, nil, &size, &fmt)
        if st3 != noErr { close(); throw AudioTapError(message: "не удалось подключиться к звуку игры: формат, код \(st3)") }

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Siliwave", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: about.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        var dev = AudioObjectID(0)
        let st4 = AudioHardwareCreateAggregateDevice(settings as CFDictionary, &dev)
        if st4 != noErr { close(); throw AudioTapError(message: "не удалось подключиться к звуку игры: устройство, код \(st4)") }
        device = dev

        // Ресемплинг в 22050 Гц моно через AVAudioConverter, без выбрасывания отсчётов.
        let nCh = Int(fmt.mChannelsPerFrame)
        guard let native = AVAudioFormat(standardFormatWithSampleRate: fmt.mSampleRate, channels: AVAudioChannelCount(nCh)),
              let target = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(1)) else {
            close(); throw AudioTapError(message: "не удалось подключиться к звуку игры: формат не разобран")
        }
        let converter = AVAudioConverter(from: native, to: target)!
        let ratio = sampleRate / fmt.mSampleRate

        var proc: AudioDeviceIOProcID?
        let st5 = AudioDeviceCreateIOProcIDWithBlock(&proc, device, DispatchQueue(label: "siliwave-tap")) { [weak self] _, input, _, _, _ in
            guard let self else { return }
            let inBuf = AVAudioPCMBuffer(pcmFormat: native, bufferListNoCopy: UnsafeMutablePointer(mutating: input))!
            let cap = AVAudioFrameCount(Double(inBuf.frameLength) * ratio) + 16
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
            var fed = false
            let inBlock: AVAudioConverterInputBlock = { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return inBuf
            }
            var convError: NSError? = nil
            converter.convert(to: outBuf, error: &convError, withInputFrom: inBlock)
            guard convError == nil, let ch = outBuf.floatChannelData, outBuf.frameLength > 0 else { return }
            let n = Int(outBuf.frameLength)
            self.lock.lock()
            self.buffer.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: n))
            if self.buffer.count > self.maxFrames { self.buffer = Array(self.buffer.suffix(self.maxFrames)) }
            self.lock.unlock()
        }
        if st5 != noErr { close(); throw AudioTapError(message: "не удалось подключиться к звуку игры: чтение, код \(st5)") }
        ioProc = proc
        let st6 = AudioDeviceStart(device, proc)
        if st6 != noErr { close(); throw AudioTapError(message: "не удалось подключиться к звуку игры: старт, код \(st6)") }
    }

    /// До n отсчётов сразу, не ждать: молчащая программа не присылает ничего — вернём пустое.
    func read(_ n: Int) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let take = min(n, buffer.count)
        guard take > 0 else { return [] }
        let out = Array(buffer.prefix(take))
        buffer.removeFirst(take)
        return out
    }

    func clear() {
        lock.lock(); buffer.removeAll(keepingCapacity: true); lock.unlock()
    }

    func close() {
        guard !closed else { return }
        closed = true
        if device != 0 {
            if let p = ioProc { AudioDeviceStop(device, p); AudioDeviceDestroyIOProcID(device, p) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        device = 0; tap = 0; ioProc = nil
    }

    deinit { close() }
}
