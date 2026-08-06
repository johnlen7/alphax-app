// MKVToMP4Remuxer — Lightweight MKV-to-fragmented-MP4 remuxer for AVPlayer
// Parses MKV EBML structure, extracts H.264/H.265 + AAC/AC-3 tracks,
// and produces fMP4 (fragmented MP4) output that AVPlayer can play.

import Foundation

// MARK: - EBML Parser

enum EBML {
    /// Read a variable-length integer (data size encoding). Returns (value, bytesConsumed).
    static func readVInt(_ data: Data, at offset: Int) -> (UInt64, Int)? {
        guard offset < data.count else { return nil }
        let first = data[data.startIndex + offset]
        guard first != 0 else { return nil }
        var width = 0
        var mask: UInt8 = 0x80
        while width < 8 {
            if first & mask != 0 { break }
            mask >>= 1
            width += 1
        }
        width += 1
        guard offset + width <= data.count else { return nil }
        var value = UInt64(first & (0xFF >> UInt8(width)))
        for i in 1..<width {
            value = (value << 8) | UInt64(data[data.startIndex + offset + i])
        }
        return (value, width)
    }

    /// Read an element ID (preserves leading VINT_MARKER bits). Returns (id, bytesConsumed).
    static func readElementID(_ data: Data, at offset: Int) -> (UInt32, Int)? {
        guard offset < data.count else { return nil }
        let first = data[data.startIndex + offset]
        guard first != 0 else { return nil }
        var width = 0
        var mask: UInt8 = 0x80
        while width < 4 {
            if first & mask != 0 { break }
            mask >>= 1
            width += 1
        }
        width += 1
        guard offset + width <= data.count else { return nil }
        var eid: UInt32 = 0
        for i in 0..<width {
            eid = (eid << 8) | UInt32(data[data.startIndex + offset + i])
        }
        return (eid, width)
    }

    /// Read an unsigned integer value of known byte width.
    static func readUInt(_ data: Data, at offset: Int, width: Int) -> UInt64? {
        guard offset + width <= data.count, width > 0, width <= 8 else { return nil }
        var value: UInt64 = 0
        for i in 0..<width {
            value = (value << 8) | UInt64(data[data.startIndex + offset + i])
        }
        return value
    }

    /// Read an ASCII string of known byte width.
    static func readString(_ data: Data, at offset: Int, width: Int) -> String? {
        guard offset + width <= data.count else { return nil }
        let range = (data.startIndex + offset)..<(data.startIndex + offset + width)
        return String(data: data[range], encoding: .ascii)?.trimmingCharacters(in: .controlCharacters)
    }

    /// Read a float (big-endian) of 4 or 8 bytes.
    static func readFloat(_ data: Data, at offset: Int, width: Int) -> Double? {
        guard offset + width <= data.count else { return nil }
        if width == 4 {
            let bits = UInt32(data[data.startIndex + offset]) << 24
                | UInt32(data[data.startIndex + offset + 1]) << 16
                | UInt32(data[data.startIndex + offset + 2]) << 8
                | UInt32(data[data.startIndex + offset + 3])
            return Double(Float(bitPattern: bits))
        } else if width == 8 {
            var bits: UInt64 = 0
            for i in 0..<8 { bits = (bits << 8) | UInt64(data[data.startIndex + offset + i]) }
            return Double(bitPattern: bits)
        }
        return nil
    }

    static let ebmlID: UInt32 = 0x1A45DFA3
    static let segmentID: UInt32 = 0x18538067
    static let tracksID: UInt32 = 0x1654AE6B
    static let trackEntryID: UInt32 = 0xAE
    static let trackNumberID: UInt32 = 0xD7
    static let trackTypeID: UInt32 = 0x83
    static let codecIDElementID: UInt32 = 0x86
    static let codecPrivateID: UInt32 = 0x63A2
    static let videoID: UInt32 = 0xE0
    static let pixelWidthID: UInt32 = 0xB0
    static let pixelHeightID: UInt32 = 0xBA
    static let audioID: UInt32 = 0xE1
    static let samplingFrequencyID: UInt32 = 0xB5
    static let channelsID: UInt32 = 0x9F
    static let clusterID: UInt32 = 0x1F43B675
    static let timecodeID: UInt32 = 0xE7
    static let simpleBlockID: UInt32 = 0xA3
    static let infoID: UInt32 = 0x1549A966
    static let timecodeScaleID: UInt32 = 0x2AD7B1
    static let durationID: UInt32 = 0x4489
    static let seekHeadID: UInt32 = 0x114D9B74

    static let masterElements: Set<UInt32> = [
        ebmlID, segmentID, seekHeadID, infoID, tracksID,
        trackEntryID, videoID, audioID, clusterID
    ]

    /// Unknown/indeterminate size marker for Segment.
    static let unknownSize: UInt64 = 0x01FFFFFFFFFFFFFF
}

// MARK: - MKV Track Info

struct MKVTrackInfo {
    let trackNumber: Int
    let trackType: Int  // 1=video, 2=audio, 17=subtitle
    let codecID: String
    let codecPrivate: Data?
    let width: Int?
    let height: Int?
    let sampleRate: Double?
    let channels: Int?

    var isVideo: Bool { trackType == 1 }
    var isAudio: Bool { trackType == 2 }

    var isH264: Bool { codecID == "V_MPEG4/ISO/AVC" }
    var isH265: Bool { codecID == "V_MPEGH/ISO/HEVC" }
    var isAAC: Bool { codecID == "A_AAC" }
    var isAC3: Bool { codecID == "A_AC3" }
    var isEAC3: Bool { codecID == "A_EAC3" }
    var isOpus: Bool { codecID == "A_OPUS" }
    var isVorbis: Bool { codecID == "A_VORBIS" }
}

// MARK: - MKV Header Parser

struct MKVHeader {
    let timecodeScale: UInt64  // nanoseconds per timecode unit (default 1_000_000 = 1ms)
    let duration: Double?  // in timecode units
    let tracks: [MKVTrackInfo]
    let firstClusterOffset: Int  // byte offset of first Cluster element in the data

    var videoTrack: MKVTrackInfo? { tracks.first(where: \.isVideo) }
    var audioTrack: MKVTrackInfo? { tracks.first(where: { $0.isAudio && ($0.isAAC || $0.isAC3 || $0.isEAC3) }) }

    var durationSeconds: Double? {
        guard let dur = duration else { return nil }
        return dur * Double(timecodeScale) / 1_000_000_000.0
    }
}

enum MKVParser {
    /// Parse the MKV header from raw data. Needs at least the EBML + Segment header + Tracks.
    static func parseHeader(from data: Data) -> MKVHeader? {
        var pos = 0

        // 1. EBML header
        guard let (ebmlID, idWidth) = EBML.readElementID(data, at: pos), ebmlID == EBML.ebmlID else { return nil }
        pos += idWidth
        guard let (ebmlSize, sizeWidth) = EBML.readVInt(data, at: pos) else { return nil }
        pos += sizeWidth + Int(ebmlSize)

        // 2. Segment
        guard let (segID, segIDWidth) = EBML.readElementID(data, at: pos), segID == EBML.segmentID else { return nil }
        pos += segIDWidth
        guard let (_, segSizeWidth) = EBML.readVInt(data, at: pos) else { return nil }
        pos += segSizeWidth

        // 3. Scan Segment children for Info, Tracks, first Cluster
        var timecodeScale: UInt64 = 1_000_000
        var duration: Double?
        var tracks: [MKVTrackInfo] = []
        var firstClusterOffset: Int?

        while pos < data.count {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            let elementStart = pos
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let elementDataStart = pos
            let elementSize = Int(esize)

            switch eid {
            case EBML.infoID:
                let result = parseInfo(data: data, offset: elementDataStart, size: elementSize)
                timecodeScale = result.timecodeScale ?? timecodeScale
                duration = result.duration
                pos = elementDataStart + elementSize

            case EBML.tracksID:
                tracks = parseTracks(data: data, offset: elementDataStart, size: elementSize)
                pos = elementDataStart + elementSize

            case EBML.clusterID:
                firstClusterOffset = elementStart
                // Don't advance past cluster - we found what we need
                break

            case EBML.seekHeadID:
                pos = elementDataStart + elementSize

            default:
                if esize == EBML.unknownSize {
                    // Unknown-size element, likely Segment remainder
                    break
                }
                pos = elementDataStart + elementSize
            }

            if firstClusterOffset != nil { break }
            if pos <= elementStart { break }  // stuck
        }

        guard !tracks.isEmpty else { return nil }

        return MKVHeader(
            timecodeScale: timecodeScale,
            duration: duration,
            tracks: tracks,
            firstClusterOffset: firstClusterOffset ?? pos
        )
    }

    private static func parseInfo(data: Data, offset: Int, size: Int) -> (timecodeScale: UInt64?, duration: Double?) {
        var timecodeScale: UInt64?
        var duration: Double?
        var pos = offset
        let end = min(offset + size, data.count)
        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)
            switch eid {
            case EBML.timecodeScaleID:
                timecodeScale = EBML.readUInt(data, at: pos, width: s)
            case EBML.durationID:
                duration = EBML.readFloat(data, at: pos, width: s)
            default:
                break
            }
            pos += s
        }
        return (timecodeScale, duration)
    }

    private static func parseTracks(data: Data, offset: Int, size: Int) -> [MKVTrackInfo] {
        var tracks: [MKVTrackInfo] = []
        var pos = offset
        let end = min(offset + size, data.count)
        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)
            if eid == EBML.trackEntryID {
                if let track = parseTrackEntry(data: data, offset: pos, size: s) {
                    tracks.append(track)
                }
            }
            pos += s
        }
        return tracks
    }

    private static func parseTrackEntry(data: Data, offset: Int, size: Int) -> MKVTrackInfo? {
        var trackNumber = 0
        var trackType = 0
        var codecID = ""
        var codecPrivate: Data?
        var width: Int?
        var height: Int?
        var sampleRate: Double?
        var channels: Int?

        var pos = offset
        let end = min(offset + size, data.count)
        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)
            switch eid {
            case EBML.trackNumberID:
                trackNumber = Int(EBML.readUInt(data, at: pos, width: s) ?? 0)
            case EBML.trackTypeID:
                trackType = Int(EBML.readUInt(data, at: pos, width: s) ?? 0)
            case EBML.codecIDElementID:
                codecID = EBML.readString(data, at: pos, width: s) ?? ""
            case EBML.codecPrivateID:
                let range = (data.startIndex + pos)..<(data.startIndex + pos + s)
                codecPrivate = Data(data[range])
            case EBML.videoID:
                let v = parseVideo(data: data, offset: pos, size: s)
                width = v.width
                height = v.height
            case EBML.audioID:
                let a = parseAudio(data: data, offset: pos, size: s)
                sampleRate = a.sampleRate
                channels = a.channels
            default:
                break
            }
            pos += s
        }

        guard trackNumber > 0, !codecID.isEmpty else { return nil }
        return MKVTrackInfo(
            trackNumber: trackNumber, trackType: trackType, codecID: codecID,
            codecPrivate: codecPrivate, width: width, height: height,
            sampleRate: sampleRate, channels: channels
        )
    }

    private static func parseVideo(data: Data, offset: Int, size: Int) -> (width: Int?, height: Int?) {
        var w: Int?, h: Int?
        var pos = offset
        let end = min(offset + size, data.count)
        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)
            switch eid {
            case EBML.pixelWidthID: w = Int(EBML.readUInt(data, at: pos, width: s) ?? 0)
            case EBML.pixelHeightID: h = Int(EBML.readUInt(data, at: pos, width: s) ?? 0)
            default: break
            }
            pos += s
        }
        return (w, h)
    }

    private static func parseAudio(data: Data, offset: Int, size: Int) -> (sampleRate: Double?, channels: Int?) {
        var sr: Double?, ch: Int?
        var pos = offset
        let end = min(offset + size, data.count)
        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)
            switch eid {
            case EBML.samplingFrequencyID: sr = EBML.readFloat(data, at: pos, width: s)
            case EBML.channelsID: ch = Int(EBML.readUInt(data, at: pos, width: s) ?? 0)
            default: break
            }
            pos += s
        }
        return (sr, ch)
    }
}

// MARK: - MKV SimpleBlock Parser

struct MKVFrame {
    let trackNumber: Int
    let timecodeOffset: Int16  // relative to cluster timecode
    let isKeyframe: Bool
    let data: Data
}

enum MKVClusterParser {
    /// Parse a Cluster element body to extract SimpleBlocks.
    /// `clusterTimecode` is the cluster's absolute timecode.
    static func parseCluster(data: Data, offset: Int, size: Int) -> (timecode: UInt64, frames: [MKVFrame]) {
        var timecode: UInt64 = 0
        var frames: [MKVFrame] = []
        var pos = offset
        let end = min(offset + size, data.count)

        while pos < end {
            guard let (eid, eidWidth) = EBML.readElementID(data, at: pos) else { break }
            pos += eidWidth
            guard let (esize, esizeWidth) = EBML.readVInt(data, at: pos) else { break }
            pos += esizeWidth
            let s = Int(esize)

            switch eid {
            case EBML.timecodeID:
                timecode = EBML.readUInt(data, at: pos, width: s) ?? 0
            case EBML.simpleBlockID:
                if let frame = parseSimpleBlock(data: data, offset: pos, size: s) {
                    frames.append(frame)
                }
            default:
                break
            }
            pos += s
        }

        return (timecode, frames)
    }

    private static func parseSimpleBlock(data: Data, offset: Int, size: Int) -> MKVFrame? {
        guard size > 4 else { return nil }
        var pos = offset

        // Track number (EBML VINT without the leading-bit mask)
        guard let (rawTrackNum, trackWidth) = EBML.readVInt(data, at: pos) else { return nil }
        let trackNumber = Int(rawTrackNum)
        pos += trackWidth

        guard pos + 3 <= offset + size else { return nil }

        // Timecode offset (signed 16-bit big-endian)
        let hi = data[data.startIndex + pos]
        let lo = data[data.startIndex + pos + 1]
        let timecodeOffset = Int16(bitPattern: UInt16(hi) << 8 | UInt16(lo))
        pos += 2

        // Flags byte
        let flags = data[data.startIndex + pos]
        pos += 1

        let isKeyframe = (flags & 0x80) != 0
        let lacing = (flags >> 1) & 0x03

        // For now, skip laced blocks (multiple frames in one SimpleBlock)
        guard lacing == 0 else {
            // Non-laced: the rest is a single frame
            // Laced blocks are rare for H.264/AC-3; handle if needed later
            let frameSize = (offset + size) - pos
            guard frameSize > 0 else { return nil }
            let range = (data.startIndex + pos)..<(data.startIndex + pos + frameSize)
            return MKVFrame(trackNumber: trackNumber, timecodeOffset: timecodeOffset, isKeyframe: isKeyframe, data: Data(data[range]))
        }

        let frameSize = (offset + size) - pos
        guard frameSize > 0 else { return nil }
        let range = (data.startIndex + pos)..<(data.startIndex + pos + frameSize)
        return MKVFrame(trackNumber: trackNumber, timecodeOffset: timecodeOffset, isKeyframe: isKeyframe, data: Data(data[range]))
    }
}

// MARK: - fMP4 Atom Builder

enum MP4Atom {
    /// Build a box: [size:4][type:4][payload]
    static func box(_ type: String, _ payload: Data) -> Data {
        var result = Data(capacity: 8 + payload.count)
        result.append(uint32: UInt32(8 + payload.count))
        result.append(ascii: type)
        result.append(payload)
        return result
    }

    /// Build a full box: [size:4][type:4][version:1][flags:3][payload]
    static func fullBox(_ type: String, version: UInt8 = 0, flags: UInt32 = 0, _ payload: Data) -> Data {
        var header = Data(capacity: 4)
        header.append(version)
        header.append(uint24: flags)
        return box(type, header + payload)
    }

    // MARK: - Init Segment

    static func ftyp() -> Data {
        var payload = Data()
        payload.append(ascii: "isom")       // major brand
        payload.append(uint32: 0x200)       // minor version
        payload.append(ascii: "isom")       // compatible brand
        payload.append(ascii: "iso6")
        payload.append(ascii: "mp41")
        return box("ftyp", payload)
    }

    static func moov(header: MKVHeader) -> Data {
        var children = Data()

        let videoTrack = header.videoTrack
        let audioTrack = header.audioTrack

        let videoTimescale: UInt32 = 90000
        let audioTimescale: UInt32 = UInt32(audioTrack?.sampleRate ?? 48000)
        let movieTimescale: UInt32 = 1000

        let durationMs = UInt32(min(header.durationSeconds ?? 0, Double(UInt32.max / movieTimescale)) * Double(movieTimescale))

        children.append(mvhd(timescale: movieTimescale, duration: durationMs))

        if let vt = videoTrack {
            children.append(trak(
                trackID: 1,
                timescale: videoTimescale,
                duration: durationMs,
                handler: "vide",
                handlerName: "VideoHandler",
                mediaHeader: vmhd(),
                sampleEntry: videoSampleEntry(track: vt)
            ))
        }

        if let at = audioTrack {
            children.append(trak(
                trackID: 2,
                timescale: audioTimescale,
                duration: durationMs,
                handler: "soun",
                handlerName: "SoundHandler",
                mediaHeader: smhd(),
                sampleEntry: audioSampleEntry(track: at, timescale: audioTimescale)
            ))
        }

        // mvex (movie extends) — required for fragmented MP4
        var mvexChildren = Data()
        if videoTrack != nil {
            mvexChildren.append(trex(trackID: 1))
        }
        if audioTrack != nil {
            mvexChildren.append(trex(trackID: 2))
        }
        children.append(box("mvex", mvexChildren))

        return box("moov", children)
    }

    private static func mvhd(timescale: UInt32, duration: UInt32) -> Data {
        var payload = Data(count: 96)
        // version 0: creation_time(4) modification_time(4) timescale(4) duration(4)
        payload.write(uint32: timescale, at: 8)
        payload.write(uint32: duration, at: 12)
        payload.write(uint32: 0x00010000, at: 16)  // rate = 1.0
        payload.write(uint16: 0x0100, at: 20)      // volume = 1.0
        // matrix (36 bytes at offset 32)
        payload.write(uint32: 0x00010000, at: 32)
        payload.write(uint32: 0x00010000, at: 44)
        payload.write(uint32: 0x40000000, at: 56)
        payload.write(uint32: 3, at: 92)  // next_track_ID
        return fullBox("mvhd", payload)
    }

    private static func trak(
        trackID: UInt32, timescale: UInt32, duration: UInt32,
        handler: String, handlerName: String,
        mediaHeader: Data, sampleEntry: Data
    ) -> Data {
        var children = Data()
        children.append(tkhd(trackID: trackID, duration: duration))
        children.append(mdia(timescale: timescale, duration: duration, handler: handler, handlerName: handlerName, mediaHeader: mediaHeader, sampleEntry: sampleEntry))
        return box("trak", children)
    }

    private static func tkhd(trackID: UInt32, duration: UInt32) -> Data {
        var payload = Data(count: 80)
        payload.write(uint32: trackID, at: 8)
        payload.write(uint32: duration, at: 16)
        payload.write(uint32: 0x00010000, at: 36) // matrix
        payload.write(uint32: 0x00010000, at: 48)
        payload.write(uint32: 0x40000000, at: 60)
        return fullBox("tkhd", version: 0, flags: 0x000003, payload)
    }

    private static func mdia(timescale: UInt32, duration: UInt32, handler: String, handlerName: String, mediaHeader: Data, sampleEntry: Data) -> Data {
        var children = Data()
        children.append(mdhd(timescale: timescale, duration: duration))
        children.append(hdlr(handler: handler, name: handlerName))
        children.append(minf(mediaHeader: mediaHeader, sampleEntry: sampleEntry))
        return box("mdia", children)
    }

    private static func mdhd(timescale: UInt32, duration: UInt32) -> Data {
        var payload = Data(count: 20)
        payload.write(uint32: timescale, at: 8)
        payload.write(uint32: duration, at: 12)
        payload.write(uint16: 0x55C4, at: 16)  // language: und
        return fullBox("mdhd", payload)
    }

    private static func hdlr(handler: String, name: String) -> Data {
        var payload = Data(count: 20)
        payload.write(ascii: handler, at: 4)
        let nameData = name.data(using: .utf8) ?? Data()
        payload.append(nameData)
        payload.append(0)
        return fullBox("hdlr", payload)
    }

    private static func minf(mediaHeader: Data, sampleEntry: Data) -> Data {
        var children = Data()
        children.append(mediaHeader)
        children.append(dinf())
        children.append(stbl(sampleEntry: sampleEntry))
        return box("minf", children)
    }

    private static func vmhd() -> Data {
        fullBox("vmhd", version: 0, flags: 1, Data(count: 8))
    }

    private static func smhd() -> Data {
        fullBox("smhd", Data(count: 4))
    }

    private static func dinf() -> Data {
        var dref = Data()
        dref.append(uint32: 1)  // entry count
        dref.append(fullBox("url ", version: 0, flags: 1, Data()))
        return box("dinf", fullBox("dref", dref))
    }

    private static func stbl(sampleEntry: Data) -> Data {
        var children = Data()
        // stsd
        var stsdPayload = Data()
        stsdPayload.append(uint32: 1)  // entry count
        stsdPayload.append(sampleEntry)
        children.append(fullBox("stsd", stsdPayload))
        // Empty tables for fragmented MP4
        children.append(fullBox("stts", Data(count: 4)))
        children.append(fullBox("stsc", Data(count: 4)))
        children.append(fullBox("stsz", Data(count: 8)))
        children.append(fullBox("stco", Data(count: 4)))
        return box("stbl", children)
    }

    private static func trex(trackID: UInt32) -> Data {
        var payload = Data(count: 20)
        payload.write(uint32: trackID, at: 0)
        payload.write(uint32: 1, at: 4)   // default_sample_description_index
        payload.write(uint32: 0, at: 8)   // default_sample_duration
        payload.write(uint32: 0, at: 12)  // default_sample_size
        payload.write(uint32: 0, at: 16)  // default_sample_flags
        return fullBox("trex", payload)
    }

    // MARK: - Video Sample Entry

    private static func videoSampleEntry(track: MKVTrackInfo) -> Data {
        let width = UInt16(track.width ?? 1920)
        let height = UInt16(track.height ?? 1080)

        var payload = Data(count: 78)
        // reserved (6 bytes) + data_reference_index (2 bytes)
        payload.write(uint16: 1, at: 6)
        // visual sample entry fields
        payload.write(uint16: width, at: 24)
        payload.write(uint16: height, at: 26)
        payload.write(uint32: 0x00480000, at: 28)  // horizontal resolution 72 dpi
        payload.write(uint32: 0x00480000, at: 32)  // vertical resolution 72 dpi
        payload.write(uint16: 1, at: 40)  // frame count
        payload.write(uint16: 0x0018, at: 74)  // depth = 24

        if track.isH264 {
            // avcC box
            let avcC = box("avcC", track.codecPrivate ?? Data())
            payload.append(avcC)
            return box("avc1", payload)
        } else if track.isH265 {
            // hvcC box
            let hvcC = box("hvcC", track.codecPrivate ?? Data())
            payload.append(hvcC)
            return box("hvc1", payload)
        } else {
            return box("mp4v", payload)
        }
    }

    // MARK: - Audio Sample Entry

    private static func audioSampleEntry(track: MKVTrackInfo, timescale: UInt32) -> Data {
        let channels = UInt16(track.channels ?? 2)
        let sampleRate = UInt32(track.sampleRate ?? 48000)

        var payload = Data(count: 28)
        // reserved (6 bytes) + data_reference_index (2 bytes)
        payload.write(uint16: 1, at: 6)
        payload.write(uint16: channels, at: 16)
        payload.write(uint16: 16, at: 18)  // sample size in bits
        payload.write(uint32: sampleRate << 16, at: 24)  // sample rate as 16.16 fixed point

        if track.isAC3 {
            // dac3 box
            let dac3 = buildDAC3(channels: Int(channels), sampleRate: Int(sampleRate))
            payload.append(box("dac3", dac3))
            return box("ac-3", payload)
        } else if track.isEAC3 {
            let dec3 = buildDEC3(channels: Int(channels), sampleRate: Int(sampleRate))
            payload.append(box("dec3", dec3))
            return box("ec-3", payload)
        } else if track.isAAC, let codecPrivate = track.codecPrivate {
            let esds = buildESDS(codecPrivate: codecPrivate)
            payload.append(fullBox("esds", esds))
            return box("mp4a", payload)
        } else {
            return box("mp4a", payload)
        }
    }

    private static func buildDAC3(channels: Int, sampleRate: Int) -> Data {
        // Minimal dac3 box: 3 bytes
        // fscod(2) bsid(5) bsmod(3) acmod(3) lfeon(1) bit_rate_code(5) reserved(5)
        let fscod: UInt8 = sampleRate == 48000 ? 0 : (sampleRate == 44100 ? 1 : 2)
        let acmod: UInt8 = channels >= 6 ? 7 : (channels >= 2 ? 2 : 1)
        let lfeon: UInt8 = channels >= 6 ? 1 : 0

        var bits: UInt32 = 0
        bits |= UInt32(fscod) << 22
        bits |= UInt32(8) << 17     // bsid = 8
        bits |= UInt32(0) << 14     // bsmod = 0
        bits |= UInt32(acmod) << 11
        bits |= UInt32(lfeon) << 10
        bits |= UInt32(14) << 5     // bit_rate_code = 14 (384 kbps)

        var data = Data(count: 3)
        data[0] = UInt8((bits >> 16) & 0xFF)
        data[1] = UInt8((bits >> 8) & 0xFF)
        data[2] = UInt8(bits & 0xFF)
        return data
    }

    private static func buildDEC3(channels: Int, sampleRate: Int) -> Data {
        // Minimal dec3 box
        var data = Data(count: 4)
        let fscod: UInt8 = sampleRate == 48000 ? 0 : (sampleRate == 44100 ? 1 : 2)
        let acmod: UInt8 = channels >= 6 ? 7 : (channels >= 2 ? 2 : 1)
        let lfeon: UInt8 = channels >= 6 ? 1 : 0
        // data_rate(13) num_ind_sub(3) | fscod(2) bsid(5) bsmod(5) acmod(3) lfeon(1)
        data[0] = 0x06  // data rate ~768 kbps >> 5
        data[1] = 0x00  // rest of data_rate + num_ind_sub=0
        data[2] = (fscod << 6) | (16 << 1) | (0 >> 4)  // bsid=16 for EAC3
        data[3] = (0 << 4) | (acmod << 1) | lfeon
        return data
    }

    private static func buildESDS(codecPrivate: Data) -> Data {
        var esds = Data()
        // ES_Descriptor tag=3
        let decoderConfigLen = 13 + 2 + codecPrivate.count + 3
        let esDescLen = 3 + decoderConfigLen + 3

        esds.append(3)  // ES_Descriptor tag
        esds.append(UInt8(esDescLen))
        esds.append(uint16: 1)  // ES_ID
        esds.append(0)  // streamDependenceFlag etc.

        // DecoderConfigDescriptor tag=4
        esds.append(4)
        esds.append(UInt8(13 + 2 + codecPrivate.count))
        esds.append(0x40)  // objectTypeIndication = AAC
        esds.append(0x15)  // streamType = audio
        esds.append(uint24: 0)  // bufferSizeDB
        esds.append(uint32: 0)  // maxBitrate
        esds.append(uint32: 0)  // avgBitrate

        // DecoderSpecificInfo tag=5
        esds.append(5)
        esds.append(UInt8(codecPrivate.count))
        esds.append(codecPrivate)

        // SLConfigDescriptor tag=6
        esds.append(6)
        esds.append(1)
        esds.append(2)  // predefined = 2

        return esds
    }

    // MARK: - Fragment (moof + mdat)

    static func fragment(
        sequenceNumber: UInt32,
        trackID: UInt32,
        baseDecodeTime: UInt64,
        samples: [(duration: UInt32, size: UInt32, isKeyframe: Bool, data: Data)]
    ) -> Data {
        guard !samples.isEmpty else { return Data() }

        // mdat payload
        var mdatPayload = Data()
        for sample in samples {
            mdatPayload.append(sample.data)
        }

        // trun
        var trunPayload = Data()
        trunPayload.append(uint32: UInt32(samples.count))  // sample count
        trunPayload.append(uint32: 0)  // data offset (placeholder)
        for sample in samples {
            trunPayload.append(uint32: sample.duration)
            trunPayload.append(uint32: sample.size)
            let flags: UInt32 = sample.isKeyframe ? 0x02000000 : 0x00010000
            trunPayload.append(uint32: flags)
        }
        // flags: 0x000301 = data-offset-present + sample-duration-present + sample-size-present
        // 0x000701 = + sample-flags-present
        let trun = fullBox("trun", version: 0, flags: 0x000F01, trunPayload)

        // tfdt
        var tfdtPayload = Data()
        tfdtPayload.append(uint64: baseDecodeTime)
        let tfdt = fullBox("tfdt", version: 1, tfdtPayload)

        // tfhd
        var tfhdPayload = Data()
        tfhdPayload.append(uint32: trackID)
        let tfhd = fullBox("tfhd", version: 0, flags: 0x020000, tfhdPayload)

        // traf
        let traf = box("traf", tfhd + tfdt + trun)

        // mfhd
        var mfhdPayload = Data()
        mfhdPayload.append(uint32: sequenceNumber)
        let mfhd = fullBox("mfhd", mfhdPayload)

        // moof
        let moofContent = mfhd + traf
        let moofSize = 8 + moofContent.count

        // Calculate data offset: from start of moof to start of mdat payload
        let dataOffset = UInt32(moofSize + 8)

        var moof = box("moof", moofContent)
        // Patch data offset in trun
        // trun is inside traf, which is inside moof
        // moof: [8 header][mfhd][traf]
        // traf: [8 header][tfhd][tfdt][trun]
        // trun: [8+4 fullbox header][4 sample_count][4 data_offset]
        // We need to find the trun data_offset position and patch it
        patchDataOffset(in: &moof, dataOffset: dataOffset)

        let mdat = box("mdat", mdatPayload)

        return moof + mdat
    }

    private static func patchDataOffset(in moof: inout Data, dataOffset: UInt32) {
        // Find trun box and patch data_offset field
        // Simple approach: search for "trun" in the moof data
        let trunTag = Data("trun".utf8)
        guard let trunRange = moof.range(of: trunTag) else { return }
        // trun header: [size:4]["trun":4][version:1][flags:3]
        // Then: [sample_count:4][data_offset:4]
        let dataOffsetPosition = trunRange.upperBound + 4 + 4  // skip version+flags + sample_count
        guard dataOffsetPosition + 4 <= moof.count else { return }
        moof.write(uint32: dataOffset, at: dataOffsetPosition - moof.startIndex)
    }
}

// MARK: - Data Helpers

extension Data {
    mutating func append(uint16 value: UInt16) {
        var v = value.bigEndian
        append(Data(bytes: &v, count: 2))
    }

    mutating func append(uint24 value: UInt32) {
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func append(uint32 value: UInt32) {
        var v = value.bigEndian
        append(Data(bytes: &v, count: 4))
    }

    mutating func append(uint64 value: UInt64) {
        var v = value.bigEndian
        append(Data(bytes: &v, count: 8))
    }

    mutating func append(ascii string: String) {
        append(contentsOf: string.utf8.prefix(4))
        let pad = 4 - Swift.min(string.utf8.count, 4)
        for _ in 0..<pad { append(0) }
    }

    mutating func write(uint16 value: UInt16, at offset: Int) {
        guard offset + 2 <= count else { return }
        self[startIndex + offset] = UInt8((value >> 8) & 0xFF)
        self[startIndex + offset + 1] = UInt8(value & 0xFF)
    }

    mutating func write(uint32 value: UInt32, at offset: Int) {
        guard offset + 4 <= count else { return }
        self[startIndex + offset] = UInt8((value >> 24) & 0xFF)
        self[startIndex + offset + 1] = UInt8((value >> 16) & 0xFF)
        self[startIndex + offset + 2] = UInt8((value >> 8) & 0xFF)
        self[startIndex + offset + 3] = UInt8(value & 0xFF)
    }

    mutating func write(ascii string: String, at offset: Int) {
        let bytes = Array(string.utf8.prefix(4))
        for (i, byte) in bytes.enumerated() {
            guard offset + i < count else { break }
            self[startIndex + offset + i] = byte
        }
    }
}

// MARK: - MKV-to-fMP4 Remux Session

/// Stateful remuxer that transforms streaming MKV data into fMP4 output.
/// Feed MKV bytes via `feed(_:)` and read fMP4 output from `dequeueOutput()`.
final class MKVRemuxSession {
    enum State {
        case parsingHeader
        case streaming
        case failed
    }

    private(set) var state: State = .parsingHeader
    private(set) var header: MKVHeader?

    private var inputBuffer = Data()
    private var outputBuffer = Data()

    private var initSegment: Data?
    private var fragmentSequence: UInt32 = 1
    private var currentClusterTimecode: UInt64 = 0
    private var videoDecodeTime: UInt64 = 0
    private var audioDecodeTime: UInt64 = 0

    /// The fMP4 init segment (ftyp + moov). Available after header is parsed.
    var initSegmentData: Data? { initSegment }

    /// Feed raw MKV data. Returns true if more data is needed.
    @discardableResult
    func feed(_ data: Data) -> Bool {
        guard state != .failed else { return false }
        inputBuffer.append(data)

        switch state {
        case .parsingHeader:
            return processHeader()
        case .streaming:
            processStream()
            return true
        case .failed:
            return false
        }
    }

    /// Dequeue any available fMP4 output data.
    func dequeueOutput() -> Data? {
        guard !outputBuffer.isEmpty else { return nil }
        let result = outputBuffer
        outputBuffer.removeAll(keepingCapacity: true)
        return result
    }

    /// Check if we have enough data to parse the MKV header.
    var isHeaderReady: Bool { header != nil }

    private func processHeader() -> Bool {
        // Try to parse header with available data
        guard let parsed = MKVParser.parseHeader(from: inputBuffer) else {
            // Need more data — but if we have >256KB and still can't parse, fail
            if inputBuffer.count > 256 * 1024 {
                state = .failed
                return false
            }
            return true
        }

        header = parsed

        // Check we have at least one playable video track
        guard parsed.videoTrack != nil, (parsed.videoTrack?.isH264 == true || parsed.videoTrack?.isH265 == true) else {
            state = .failed
            return false
        }

        // Generate init segment
        let ftyp = MP4Atom.ftyp()
        let moov = MP4Atom.moov(header: parsed)
        initSegment = ftyp + moov

        // Emit init segment as first output
        outputBuffer.append(initSegment!)

        // Trim consumed header data, keep from first cluster onwards
        if parsed.firstClusterOffset < inputBuffer.count {
            inputBuffer = Data(inputBuffer.suffix(from: inputBuffer.startIndex + parsed.firstClusterOffset))
        } else {
            inputBuffer.removeAll(keepingCapacity: true)
        }

        state = .streaming
        processStream()
        return true
    }

    private func processStream() {
        // Process complete clusters from the input buffer
        while true {
            guard let cluster = readNextCluster() else { break }
            processCluster(cluster)
        }
    }

    private func readNextCluster() -> (timecode: UInt64, frames: [MKVFrame], consumed: Int)? {
        var pos = 0
        guard pos < inputBuffer.count else { return nil }

        // Find Cluster element
        guard let (eid, eidWidth) = EBML.readElementID(inputBuffer, at: pos) else { return nil }
        pos += eidWidth
        guard let (esize, esizeWidth) = EBML.readVInt(inputBuffer, at: pos) else { return nil }
        pos += esizeWidth

        if eid == EBML.clusterID {
            let clusterSize = Int(esize)
            guard pos + clusterSize <= inputBuffer.count else { return nil }  // Need more data
            let (timecode, frames) = MKVClusterParser.parseCluster(data: inputBuffer, offset: pos, size: clusterSize)
            return (timecode, frames, pos + clusterSize)
        } else {
            // Skip non-cluster element (e.g., Cues, Void)
            if esize != EBML.unknownSize {
                let skip = pos + Int(esize)
                if skip <= inputBuffer.count {
                    inputBuffer = Data(inputBuffer.suffix(from: inputBuffer.startIndex + skip))
                }
            }
            return nil
        }
    }

    private func processCluster(_ cluster: (timecode: UInt64, frames: [MKVFrame], consumed: Int)) {
        let (clusterTimecode, frames, consumed) = cluster
        currentClusterTimecode = clusterTimecode

        let videoTrackNum = header?.videoTrack?.trackNumber ?? 1
        let audioTrackNum = header?.audioTrack?.trackNumber ?? 2
        let videoTimescale: UInt32 = 90000
        let audioTimescale: UInt32 = UInt32(header?.audioTrack?.sampleRate ?? 48000)
        let timecodeScale = header?.timecodeScale ?? 1_000_000

        // Group frames by track
        var videoSamples: [(duration: UInt32, size: UInt32, isKeyframe: Bool, data: Data)] = []
        var audioSamples: [(duration: UInt32, size: UInt32, isKeyframe: Bool, data: Data)] = []

        // Default frame duration in timescale units
        let defaultVideoFrameDuration: UInt32 = videoTimescale / 24  // ~24fps default
        let defaultAudioFrameDuration: UInt32 = 1536  // AC-3 frame = 1536 samples

        for frame in frames {
            if frame.trackNumber == videoTrackNum {
                videoSamples.append((
                    duration: defaultVideoFrameDuration,
                    size: UInt32(frame.data.count),
                    isKeyframe: frame.isKeyframe,
                    data: frame.data
                ))
            } else if frame.trackNumber == audioTrackNum {
                audioSamples.append((
                    duration: defaultAudioFrameDuration,
                    size: UInt32(frame.data.count),
                    isKeyframe: true,
                    data: frame.data
                ))
            }
        }

        // Generate video fragment
        if !videoSamples.isEmpty {
            let baseTime = clusterTimecode * UInt64(timecodeScale) / 1_000_000_000 * UInt64(videoTimescale)
            let frag = MP4Atom.fragment(
                sequenceNumber: fragmentSequence,
                trackID: 1,
                baseDecodeTime: baseTime,
                samples: videoSamples
            )
            outputBuffer.append(frag)
            fragmentSequence += 1
        }

        // Generate audio fragment
        if !audioSamples.isEmpty {
            let baseTime = clusterTimecode * UInt64(timecodeScale) / 1_000_000_000 * UInt64(audioTimescale)
            let frag = MP4Atom.fragment(
                sequenceNumber: fragmentSequence,
                trackID: 2,
                baseDecodeTime: baseTime,
                samples: audioSamples
            )
            outputBuffer.append(frag)
            fragmentSequence += 1
        }

        // Trim consumed data
        inputBuffer = Data(inputBuffer.suffix(from: inputBuffer.startIndex + consumed))
    }
}
