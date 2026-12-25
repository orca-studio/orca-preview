import AVFoundation
import Accelerate

/// A static envelope. Decode a bounded block at a time, independent of clip length.
struct AudioWaveform: Sendable {
    struct Peak: Sendable {
        var low: Float = 0
        var high: Float = 0
    }

    let summary: String
    let peaks: [Peak]

    static func read(_ url: URL) async throws -> Self {
        try Task.checkCancellation()
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let frames = file.length
        guard frames > 0, format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384)
        else { throw CocoaError(.fileReadCorruptFile) }

        let perPeak = max(1, (frames - 1) / 2048 + 1)
        var peaks = [Peak](repeating: Peak(), count: Int((frames - 1) / perPeak + 1))
        var position: Int64 = 0
        while position < frames {
            try Task.checkCancellation()
            let count = AVAudioFrameCount(min(frames - position, Int64(block.frameCapacity)))
            try file.read(into: block, frameCount: count)
            guard block.frameLength > 0, let channels = block.floatChannelData else { break }
            var offset = 0
            while offset < block.frameLength {
                let index = Int(position / perPeak)
                let length = min(Int64(block.frameLength) - Int64(offset), perPeak - position % perPeak)
                // Combine channel extrema, never average opposite-phase channels to silence.
                for channel in 0..<Int(format.channelCount) {
                    let samples = channels[channel] + offset
                    var low: Float = 0
                    var high: Float = 0
                    vDSP_minv(samples, 1, &low, vDSP_Length(length))
                    vDSP_maxv(samples, 1, &high, vDSP_Length(length))
                    if low.isFinite { peaks[index].low = max(-1, min(peaks[index].low, low)) }
                    if high.isFinite { peaks[index].high = min(1, max(peaks[index].high, high)) }
                }
                position += length
                offset += Int(length)
            }
        }
        guard position > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let tenths = (Double(position) * 10 / format.sampleRate).rounded()
        guard let ticks = Int64(exactly: tenths) else { throw CocoaError(.fileReadCorruptFile) }
        let duration = String(format: "%lld:%02lld.%lld", ticks / 600, ticks / 10 % 60, ticks % 10)
        let channelText: String
        switch format.channelCount {
        case 1: channelText = String(localized: "Mono")
        case 2: channelText = String(localized: "Stereo")
        default: channelText = String(localized: "\(Int(format.channelCount)) channels")
        }
        var parts = [duration, "\(Int(format.sampleRate)) Hz", channelText]
        let bits = file.fileFormat.streamDescription.pointee.mBitsPerChannel
        if bits > 0 { parts.append(String(localized: "\(Int(bits))-bit")) }
        if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        }
        return Self(summary: parts.joined(separator: "  ·  "), peaks: peaks)
    }
}
