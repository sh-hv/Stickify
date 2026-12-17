import SwiftUI
import AVFoundation
import import SwiftUI
import AVFoundation
import SDWebImage
import UniformTypeIdentifiers

enum Opus {
    static let rate = 48000.0
    static let maxBytes = 256_000

    static var format: AVAudioFormat {
        var d = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
            mBytesPerPacket: 0, mFramesPerPacket: 960, mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &d)!
    }
    static let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!

    // Any audio or video file -> Ogg Opus (mono, max 10 s)
    static func make(url: URL, start: Double = 0, length: Double = 10, pad: Bool = false) -> Data? {
        if let d = try? Data(contentsOf: url), d.starts(with: Array("OggS".utf8)) {
            return isValid(d) ? d : nil
        }
        guard var s = samples(url, start, min(10, length)), !s.isEmpty else { return nil }
        let peak = s.map { abs($0) }.max() ?? 0
        let want = Int(min(10, length) * rate)
        if pad && s.count < want { s += [Float](repeating: 0, count: want - s.count) }
        if peak > 0.001 { let g = min(8, 0.9 / peak); s = s.map { $0 * g } }
        return encode(s)
    }

    private static func samples(_ url: URL, _ start: Double, _ length: Double) -> [Float]? {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard !tracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else { return nil }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 48000),
                                       duration: CMTime(seconds: length, preferredTimescale: 48000))
        let out = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(out)
        guard reader.startReading() else { return nil }
        var result: [Float] = []
        var first = true
        while let buf = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buf) else { continue }
            if first {
                first = false
                let gap = CMSampleBufferGetPresentationTimeStamp(buf).seconds - start
                if gap > 0.005 && gap < length { result = [Float](repeating: 0, count: Int(gap * rate)) }
            }
            var chunk = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            chunk.withUnsafeMutableBytes {
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            result += chunk
        }
        return Array(result.prefix(Int(length * rate)))
    }

    private static func encode(_ s: [Float]) -> Data? {
        guard let conv = AVAudioConverter(from: pcmFormat, to: format) else { return nil }
        conv.bitRate = 32000
        let lead = Int(conv.primeInfo.leadingFrames)
        let preSkip = lead > 0 ? lead : 312
        let total = s.count + preSkip
        let padded = s + [Float](repeating: 0, count: preSkip + 1920)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(padded.count)) else { return nil }
        pcm.frameLength = pcm.frameCapacity
        padded.withUnsafeBufferPointer { pcm.floatChannelData![0].update(from: $0.baseAddress!, count: padded.count) }

        var packets: [Data] = []
        var fed = false
        while true {
            let out = AVAudioCompressedBuffer(format: format, packetCapacity: 32, maximumPacketSize: conv.maximumOutputPacketSize)
            var err: NSError?
            let status = conv.convert(to: out, error: &err) { _, st in
                if fed { st.pointee = .endOfStream; return nil }
                fed = true; st.pointee = .haveData; return pcm
            }
            if status == .error { return nil }
            if let desc = out.packetDescriptions {
                for i in 0..<Int(out.packetCount) {
                    packets.append(Data(bytes: out.data + Int(desc[i].mStartOffset), count: Int(desc[i].mDataByteSize)))
                }
            }
            if status == .endOfStream || out.packetCount == 0 { break }
        }

        var head = Data("OpusHead".utf8)
        head.append(contentsOf: [1, 1]); head.le16(UInt16(preSkip)); head.le32(48000); head.le16(0); head.append(0)
        var tags = Data("OpusTags".utf8)
        tags.le32(8); tags.append(Data("Stickify".utf8)); tags.le32(0)
        var file = page(head, granule: 0, seq: 0, flag: 2)
        file.append(page(tags, granule: 0, seq: 1, flag: 0))
        var pos = 0
        for (i, p) in packets.enumerated() {
            pos += duration(p)
            let last = pos >= total || i == packets.count - 1
            file.append(page(p, granule: min(pos, total), seq: i + 2, flag: last ? 4 : 0))
            if last { break }
        }
        return !packets.isEmpty && file.count <= maxBytes ? file : nil
    }

    // Samples at 48 kHz in one Opus packet, read from its TOC byte
    private static func duration(_ p: Data) -> Int {
        let b = [UInt8](p.prefix(2))
        guard let t = b.first else { return 0 }
        let c = Int(t >> 3)
        let size = c < 12 ? [480, 960, 1920, 2880][c % 4] : c < 16 ? [480, 960][c % 2] : [120, 240, 480, 960][c % 4]
        let n = t & 3 == 0 ? 1 : t & 3 < 3 ? 2 : (b.count > 1 ? Int(b[1] & 63) : 0)
        return size * n
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i) << 24
        for _ in 0..<8 { c = (c & 0x8000_0000) != 0 ? (c << 1) ^ 0x04C11DB7 : c << 1 }
        return c
    }

    private static func page(_ packet: Data, granule: Int, seq: Int, flag: UInt8) -> Data {
        var d = Data("OggS".utf8)
        d.append(0); d.append(flag)
        d.le32(UInt32(granule)); d.le32(0); d.le32(0x5354_4B59); d.le32(UInt32(seq)); d.le32(0)
        let full = packet.count / 255
        d.append(UInt8(full + 1))
        d.append(contentsOf: [UInt8](repeating: 255, count: full))
        d.append(UInt8(packet.count % 255))
        d.append(packet)
        var crc: UInt32 = 0
        for b in d { crc = (crc << 8) ^ crcTable[Int((crc >> 24) ^ UInt32(b))] }
        for i in 0..<4 { d[22 + i] = UInt8((crc >> UInt32(8 * i)) & 0xFF) }
        return d
    }

    private static func parse(_ d: Data) -> (packets: [Data], granule: Int) {
        let b = [UInt8](d)
        var o = 0, granule = 0
        var packets: [Data] = []
        var cur = Data()
        while o + 27 <= b.count, b[o] == 0x4F, b[o + 1] == 0x67 {
            let n = Int(b[o + 26])
            guard o + 27 + n <= b.count else { break }
            let g = (0..<4).reduce(0) { $0 | Int(b[o + 6 + $1]) << (8 * $1) }
            if g != 0xFFFF_FFFF { granule = g }
            var q = o + 27 + n
            for l in b[(o + 27)..<(o + 27 + n)] {
                guard q + Int(l) <= b.count else { return (packets, granule) }
                cur.append(contentsOf: b[q..<(q + Int(l))]); q += Int(l)
                if l < 255 { packets.append(cur); cur = Data() }
            }
            o = q
        }
        return (packets, granule)
    }

    static func isValid(_ d: Data) -> Bool {
        let p = parse(d)
        return d.count <= maxBytes && p.packets.first?.starts(with: Array("OpusHead".utf8)) == true
            && p.packets.count > 2 && p.granule <= 481_000
    }

    static func decode(_ d: Data) -> AVAudioPCMBuffer? {
        var list = parse(d).packets.dropFirst(2).makeIterator()
        guard let conv = AVAudioConverter(from: format, to: pcmFormat),
              let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: 490_000) else { return nil }
        var err: NSError?
        _ = conv.convert(to: out, error: &err) { _, st in
            guard let p = list.next(), !p.isEmpty else { st.pointee = .endOfStream; return nil }
            let c = AVAudioCompressedBuffer(format: format, packetCapacity: 1, maximumPacketSize: p.count)
            p.withUnsafeBytes { c.data.copyMemory(from: $0.baseAddress!, byteCount: p.count) }
            c.byteLength = UInt32(p.count); c.packetCount = 1
            c.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.count))
            st.pointee = .haveData
            return c
        }
        return out.frameLength > 0 ? out : nil
    }
}

struct VideoClip { let url: URL; let start: Double; let length: Double }

final class SoundBox: ObservableObject {
    @Published var recording = false
    @Published var playing = false
    @Published var played = false
    private var token = 0
    private var recorder: AVAudioRecorder?
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("record.caf")

    func play(_ d: Data) {
        guard let buf = Opus.decode(d) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if node.engine == nil {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: Opus.pcmFormat)
        }
        guard (try? engine.start()) != nil else { return }
        node.stop()
        token += 1
        let current = token
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.token == current else { return }
                self.playing = false; self.played = true
            }
        }
        node.play()
        playing = true
    }

    func stop() {
        token += 1
        node.stop()
        playing = false
    }

    func record() {
        stop()
        let s = AVAudioSession.sharedInstance()
        s.requestRecordPermission { ok in
            DispatchQueue.main.async {
                guard ok else { return }
                try? s.setCategory(.playAndRecord, options: .defaultToSpeaker)
                try? s.setActive(true)
                self.recorder = try? AVAudioRecorder(url: self.file, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Opus.rate, AVNumberOfChannelsKey: 1])
                self.recording = self.recorder?.record(forDuration: 10) ?? false
            }
        }
    }

    func finish() -> URL {
        recorder?.stop(); recorder = nil; recording = false
        return file
    }
}

struct SoundSection: View {
    @Binding var sound: Data?
    var clip: VideoClip? = nil
    @State private var busy = false
    @StateObject private var box = SoundBox()
    @State private var importing = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 10) {
            Text(tr("صوت الستيكر (اختياري، حتى 10 ثواني)", "Sticker sound (optional, up to 10 s)")).font(.footnote).foregroundStyle(.secondary)
            if let clip {
                Button { use(clip.url, clip.start, clip.length) } label: { Label(tr("صوت الفيديو", "Video sound"), systemImage: "film") }
            }
            Button { importing = true } label: { Label(tr("ملف صوتي", "Audio file"), systemImage: "folder") }
            Button {
                if box.recording { use(box.finish()) } else { box.record() }
            } label: {
                Label(box.recording ? tr("إيقاف وحفظ التسجيل", "Stop and use recording") : tr("تسجيل صوت", "Record"),
                      systemImage: box.recording ? "stop.circle.fill" : "mic.fill")
            }
            if let sound {
                Button(role: .destructive) { self.sound = nil } label: { Label(tr("حذف الصوت", "Remove"), systemImage: "trash") }
                Text("\(sound.count / 1024) KB").font(.caption).foregroundStyle(.secondary)
            }
            if busy { ProgressView() }
            if failed {
                Text(tr("تعذر استخدام هذا الصوت", "Could not use this sound")).font(.caption).foregroundStyle(.red)
            }
        }
        .buttonStyle(.bordered)
        .sheet(isPresented: $importing) {
            DocumentPicker(types: [.audio, .movie, .data]) { u in
                importing = false
                if let u { use(u) }
            }
        }
        .onDisappear { box.stop() }
    }

    private func use(_ url: URL, _ start: Double = 0, _ length: Double = 10) {
        failed = false; busy = true
        Task.detached {
            let d = Opus.make(url: url, start: start, length: length)
            await MainActor.run {
                busy = false
                if let d { sound = d } else { failed = true }
            }
        }
    }
}

// Animated sticker and its sound, started together
struct StickerPlayer: View {
    let data: Data
    let sound: Data?
    @StateObject private var box = SoundBox()
    @State private var frames: [(image: UIImage, end: Double)] = []
    @State private var began: Date?
    @State private var played = false

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.animation(paused: began == nil)) { context in
                if let image = frame(at: context.date) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else { Color.clear }
            }
            .frame(width: 200, height: 200)
            Button { began == nil ? play() : stop() } label: {
                Label(began != nil ? tr("إيقاف", "Stop") : played ? tr("إعادة التشغيل", "Replay") : tr("تشغيل", "Play"),
                      systemImage: began != nil ? "stop.fill" : played ? "arrow.counterclockwise" : "play.fill")
            }.buttonStyle(.borderedProminent)
        }
        .task {
            guard let anim = SDAnimatedImage(data: data) else { return }
            var t = 0.0
            for i in 0..<anim.animatedImageFrameCount {
                guard let f = anim.animatedImageFrame(at: i) else { continue }
                t += anim.animatedImageDuration(at: i)
                frames.append((f.preparingForDisplay() ?? f, t))
            }
            play()
        }
        .onChange(of: sound) { _ in stop() }
        .onDisappear { stop() }
    }

    private func frame(at date: Date) -> UIImage? {
        guard let began else { return frames.first?.image }
        let t = date.timeIntervalSince(began)
        return (frames.first { t < $0.end } ?? frames.last)?.image
    }

    private func play() {
        guard let total = frames.last?.end else { return }
        if let sound { box.play(sound) }
        // the picture waits for the speaker delay so both arrive together
        let start = Date().addingTimeInterval(sound == nil ? 0 : AVAudioSession.sharedInstance().outputLatency)
        began = start
        DispatchQueue.main.asyncAfter(deadline: .now() + total + 0.05) {
            if began == start { began = nil; played = true }
        }
    }

    private func stop() { box.stop(); began = nil }
}


enum Opus {
    static let rate = 48000.0
    static let maxBytes = 256_000

    static var format: AVAudioFormat {
        var d = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
            mBytesPerPacket: 0, mFramesPerPacket: 960, mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &d)!
    }
    static let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!

    // Any audio or video file -> Ogg Opus (mono, max 10 s)
    static func make(url: URL, start: Double = 0, length: Double = 10) -> Data? {
        if let d = try? Data(contentsOf: url), d.starts(with: Array("OggS".utf8)) {
            return isValid(d) ? d : nil
        }
        guard var s = samples(url, start, min(10, length)), !s.isEmpty else { return nil }
        let peak = s.map { abs($0) }.max() ?? 0
        if peak > 0.001 { let g = min(8, 0.9 / peak); s = s.map { $0 * g } }
        return encode(s)
    }

    private static func samples(_ url: URL, _ start: Double, _ length: Double) -> [Float]? {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard !tracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else { return nil }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 48000),
                                       duration: CMTime(seconds: length, preferredTimescale: 48000))
        let out = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(out)
        guard reader.startReading() else { return nil }
        var result: [Float] = []
        while let buf = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buf) else { continue }
            var chunk = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            chunk.withUnsafeMutableBytes {
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            result += chunk
        }
        return Array(result.prefix(Int(length * rate)))
    }

    private static func encode(_ s: [Float]) -> Data? {
        guard let conv = AVAudioConverter(from: pcmFormat, to: format) else { return nil }
        conv.bitRate = 32000
        let lead = Int(conv.primeInfo.leadingFrames)
        let preSkip = lead > 0 ? lead : 312
        let total = s.count + preSkip
        let padded = s + [Float](repeating: 0, count: preSkip + 1920)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(padded.count)) else { return nil }
        pcm.frameLength = pcm.frameCapacity
        padded.withUnsafeBufferPointer { pcm.floatChannelData![0].update(from: $0.baseAddress!, count: padded.count) }

        var packets: [Data] = []
        var fed = false
        while true {
            let out = AVAudioCompressedBuffer(format: format, packetCapacity: 32, maximumPacketSize: conv.maximumOutputPacketSize)
            var err: NSError?
            let status = conv.convert(to: out, error: &err) { _, st in
                if fed { st.pointee = .endOfStream; return nil }
                fed = true; st.pointee = .haveData; return pcm
            }
            if status == .error { return nil }
            if let desc = out.packetDescriptions {
                for i in 0..<Int(out.packetCount) {
                    packets.append(Data(bytes: out.data + Int(desc[i].mStartOffset), count: Int(desc[i].mDataByteSize)))
                }
            }
            if status == .endOfStream || out.packetCount == 0 { break }
        }

        var head = Data("OpusHead".utf8)
        head.append(contentsOf: [1, 1]); head.le16(UInt16(preSkip)); head.le32(48000); head.le16(0); head.append(0)
        var tags = Data("OpusTags".utf8)
        tags.le32(8); tags.append(Data("Stickify".utf8)); tags.le32(0)
        var file = page(head, granule: 0, seq: 0, flag: 2)
        file.append(page(tags, granule: 0, seq: 1, flag: 0))
        var pos = 0
        for (i, p) in packets.enumerated() {
            pos += duration(p)
            let last = pos >= total || i == packets.count - 1
            file.append(page(p, granule: min(pos, total), seq: i + 2, flag: last ? 4 : 0))
            if last { break }
        }
        return !packets.isEmpty && file.count <= maxBytes ? file : nil
    }

    // Samples at 48 kHz in one Opus packet, read from its TOC byte
    private static func duration(_ p: Data) -> Int {
        let b = [UInt8](p.prefix(2))
        guard let t = b.first else { return 0 }
        let c = Int(t >> 3)
        let size = c < 12 ? [480, 960, 1920, 2880][c % 4] : c < 16 ? [480, 960][c % 2] : [120, 240, 480, 960][c % 4]
        let n = t & 3 == 0 ? 1 : t & 3 < 3 ? 2 : (b.count > 1 ? Int(b[1] & 63) : 0)
        return size * n
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i) << 24
        for _ in 0..<8 { c = (c & 0x8000_0000) != 0 ? (c << 1) ^ 0x04C11DB7 : c << 1 }
        return c
    }

    private static func page(_ packet: Data, granule: Int, seq: Int, flag: UInt8) -> Data {
        var d = Data("OggS".utf8)
        d.append(0); d.append(flag)
        d.le32(UInt32(granule)); d.le32(0); d.le32(0x5354_4B59); d.le32(UInt32(seq)); d.le32(0)
        let full = packet.count / 255
        d.append(UInt8(full + 1))
        d.append(contentsOf: [UInt8](repeating: 255, count: full))
        d.append(UInt8(packet.count % 255))
        d.append(packet)
        var crc: UInt32 = 0
        for b in d { crc = (crc << 8) ^ crcTable[Int((crc >> 24) ^ UInt32(b))] }
        for i in 0..<4 { d[22 + i] = UInt8((crc >> UInt32(8 * i)) & 0xFF) }
        return d
    }

    private static func parse(_ d: Data) -> (packets: [Data], granule: Int) {
        let b = [UInt8](d)
        var o = 0, granule = 0
        var packets: [Data] = []
        var cur = Data()
        while o + 27 <= b.count, b[o] == 0x4F, b[o + 1] == 0x67 {
            let n = Int(b[o + 26])
            guard o + 27 + n <= b.count else { break }
            let g = (0..<4).reduce(0) { $0 | Int(b[o + 6 + $1]) << (8 * $1) }
            if g != 0xFFFF_FFFF { granule = g }
            var q = o + 27 + n
            for l in b[(o + 27)..<(o + 27 + n)] {
                guard q + Int(l) <= b.count else { return (packets, granule) }
                cur.append(contentsOf: b[q..<(q + Int(l))]); q += Int(l)
                if l < 255 { packets.append(cur); cur = Data() }
            }
            o = q
        }
        return (packets, granule)
    }

    static func isValid(_ d: Data) -> Bool {
        let p = parse(d)
        return d.count <= maxBytes && p.packets.first?.starts(with: Array("OpusHead".utf8)) == true
            && p.packets.count > 2 && p.granule <= 481_000
    }

    static func decode(_ d: Data) -> AVAudioPCMBuffer? {
        var list = parse(d).packets.dropFirst(2).makeIterator()
        guard let conv = AVAudioConverter(from: format, to: pcmFormat),
              let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: 490_000) else { return nil }
        var err: NSError?
        _ = conv.convert(to: out, error: &err) { _, st in
            guard let p = list.next(), !p.isEmpty else { st.pointee = .endOfStream; return nil }
            let c = AVAudioCompressedBuffer(format: format, packetCapacity: 1, maximumPacketSize: p.count)
            p.withUnsafeBytes { c.data.copyMemory(from: $0.baseAddress!, byteCount: p.count) }
            c.byteLength = UInt32(p.count); c.packetCount = 1
            c.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.count))
            st.pointee = .haveData
            return c
        }
        return out.frameLength > 0 ? out : nil
    }
}

struct VideoClip { let url: URL; let start: Double; let length: Double }

final class SoundBox: ObservableObject {
    @Published var recording = false
    @Published var playing = false
    @Published var played = false
    private var token = 0
    private var recorder: AVAudioRecorder?
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("record.caf")

    func play(_ d: Data) {
        guard let buf = Opus.decode(d) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if node.engine == nil {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: Opus.pcmFormat)
        }
        guard (try? engine.start()) != nil else { return }
        node.stop()
        token += 1
        let current = token
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.token == current else { return }
                self.playing = false; self.played = true
            }
        }
        node.play()
        playing = true
    }

    func stop() {
        token += 1
        node.stop()
        playing = false
    }

    func record() {
        stop()
        let s = AVAudioSession.sharedInstance()
        s.requestRecordPermission { ok in
            DispatchQueue.main.async {
                guard ok else { return }
                try? s.setCategory(.playAndRecord, options: .defaultToSpeaker)
                try? s.setActive(true)
                self.recorder = try? AVAudioRecorder(url: self.file, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Opus.rate, AVNumberOfChannelsKey: 1])
                self.recording = self.recorder?.record(forDuration: 10) ?? false
            }
        }
    }

    func finish() -> URL {
        recorder?.stop(); recorder = nil; recording = false
        return file
    }
}

struct SoundSection: View {
    @Binding var sound: Data?
    var clip: VideoClip? = nil
    var autoPlay = false
    @State private var busy = false
    @StateObject private var box = SoundBox()
    @State private var importing = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 10) {
            Text(tr("صوت الستيكر (اختياري، حتى 10 ثواني)", "Sticker sound (optional, up to 10 s)")).font(.footnote).foregroundStyle(.secondary)
            if let clip {
                Button { use(clip.url, clip.start, clip.length) } label: { Label(tr("صوت الفيديو", "Video sound"), systemImage: "film") }
            }
            Button { importing = true } label: { Label(tr("ملف صوتي", "Audio file"), systemImage: "folder") }
            Button {
                if box.recording { use(box.finish()) } else { box.record() }
            } label: {
                Label(box.recording ? tr("إيقاف وحفظ التسجيل", "Stop and use recording") : tr("تسجيل صوت", "Record"),
                      systemImage: box.recording ? "stop.circle.fill" : "mic.fill")
            }
            if let sound {
                HStack(spacing: 24) {
                    Button { box.playing ? box.stop() : box.play(sound) } label: {
                        Label(box.playing ? tr("إيقاف", "Stop") : box.played ? tr("إعادة تشغيل الصوت", "Replay sound") : tr("استماع", "Play"),
                              systemImage: box.playing ? "stop.fill" : box.played ? "arrow.counterclockwise" : "play.fill")
                    }
                    Button(role: .destructive) { self.sound = nil } label: { Label(tr("حذف الصوت", "Remove"), systemImage: "trash") }
                }
                Text("\(sound.count / 1024) KB").font(.caption).foregroundStyle(.secondary)
            }
            if busy { ProgressView() }
            if failed {
                Text(tr("تعذر استخدام هذا الصوت", "Could not use this sound")).font(.caption).foregroundStyle(.red)
            }
        }
        .buttonStyle(.bordered)
        .sheet(isPresented: $importing) {
            DocumentPicker(types: [.audio, .movie, .data]) { u in
                importing = false
                if let u { use(u) }
            }
        }
        .onAppear { if autoPlay, let sound { box.play(sound) } }
        .onDisappear { box.stop() }
    }

    private func use(_ url: URL, _ start: Double = 0, _ length: Double = 10) {
        failed = false; busy = true
        Task.detached {
            let d = Opus.make(url: url, start: start, length: length)
            await MainActor.run {
                busy = false
                if let d { sound = d; box.play(d) } else { failed = true }
            }
        }
    }
}
