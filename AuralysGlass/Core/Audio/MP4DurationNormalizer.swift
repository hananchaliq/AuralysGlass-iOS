import Foundation

/// Normalizes YouTube DASH fragmented MP4 (`fMP4`) headers for ISO/IEC 14496-12 & Apple AVFoundation compliance.
///
/// Root cause fixed:
/// YouTube's DASH `itag 140`/`139` audio files embed the full song duration inside `moov` (`mvhd`, `tkhd`, `mdhd`)
/// *and* declare `mvex` + `sidx`/`moof` fragments carrying the same full duration again. Apple's `AVURLAsset` /
/// `CoreMedia` sums both, displaying **2x duration** and playing silence for the entire second half.
/// Per ISO/IEC 14496-12 §8.8.1, fragmented MP4 files with `mvex` MUST set `mvhd`/`tkhd`/`mdhd` durations to `0`
/// so Apple's demuxer computes the exact 1.0x duration exclusively from the fragments.
enum MP4DurationNormalizer {
    /// Patches `data` in memory if it is a fragmented MP4 (`moov` contains `mvex`) with non-zero `moov` durations.
    /// Returns `(normalizedData, didPatch)`. Safe no-op on non-fragmented MP4 or non-MP4 buffers.
    static func normalizeFragmentedMP4Data(_ input: Data) -> (data: Data, didPatch: Bool) {
        var bytes = [UInt8](input)
        guard bytes.count >= 32 else { return (input, false) }

        guard let moov = findBox(in: bytes, start: 0, end: bytes.count, type: "moov") else {
            return (input, false)
        }

        // Only patch fragmented MP4 containers (must contain `mvex` inside `moov`)
        let moovContentStart = moov.contentStart
        let moovEnd = moov.end
        guard findBox(in: bytes, start: moovContentStart, end: moovEnd, type: "mvex") != nil else {
            return (input, false)
        }

        var patched = false

        // 1. Zero `mvhd` duration inside `moov` (ISO 14496-12 §8.2.2: v0 offset=16, v1 offset=24)
        if let mvhd = findBox(in: bytes, start: moovContentStart, end: moovEnd, type: "mvhd") {
            if zeroFullBoxDuration(in: &bytes, box: mvhd, v0Offset: 16, v1Offset: 24) {
                patched = true
            }
        }

        // 2. Zero `tkhd` (§8.3.2: v0=20, v1=28) & `mdia -> mdhd` (§8.4.2: v0=16, v1=24) durations inside each `trak`
        var cursor = moovContentStart
        while cursor + 8 <= moovEnd {
            guard let box = readBoxHeader(in: bytes, at: cursor, limit: moovEnd) else { break }
            if box.type == "trak" {
                if let tkhd = findBox(in: bytes, start: box.contentStart, end: box.end, type: "tkhd") {
                    if zeroFullBoxDuration(in: &bytes, box: tkhd, v0Offset: 20, v1Offset: 28) {
                        patched = true
                    }
                }
                if let mdia = findBox(in: bytes, start: box.contentStart, end: box.end, type: "mdia"),
                   let mdhd = findBox(in: bytes, start: mdia.contentStart, end: mdia.end, type: "mdhd") {
                    if zeroFullBoxDuration(in: &bytes, box: mdhd, v0Offset: 16, v1Offset: 24) {
                        patched = true
                    }
                }
            }
            cursor = box.end
        }

        return patched ? (Data(bytes), true) : (input, false)
    }

    /// Patches an offline `.m4a` file on disk in-place if it is a YouTube `fMP4` with doubled `moov` duration.
    /// Reads & rewrites ONLY the leading header chunk (`<= 64 KB`) for instant zero-memory-spike patching.
    @discardableResult
    static func normalizeFragmentedMP4File(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forUpdating: url) else { return false }
        defer { try? handle.close() }

        let headerLimit = 65_536
        guard let headData = try? handle.read(upToCount: headerLimit), headData.count >= 32 else {
            return false
        }

        let (patchedData, didPatch) = normalizeFragmentedMP4Data(headData)
        guard didPatch else { return false }

        do {
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: patchedData)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Low-Level ISO BMFF Box Helpers

    private struct MP4Box {
        let start: Int
        let contentStart: Int
        let end: Int
        let type: String
    }

    private static func readBoxHeader(in bytes: [UInt8], at offset: Int, limit: Int) -> MP4Box? {
        guard offset + 8 <= limit else { return nil }
        let size32 = (Int(bytes[offset]) << 24)
            | (Int(bytes[offset + 1]) << 16)
            | (Int(bytes[offset + 2]) << 8)
            | Int(bytes[offset + 3])
        let typeBytes = [bytes[offset + 4], bytes[offset + 5], bytes[offset + 6], bytes[offset + 7]]
        guard let type = String(bytes: typeBytes, encoding: .isoLatin1) else { return nil }

        var contentStart = offset + 8
        var boxSize = size32
        if size32 == 1 {
            guard offset + 16 <= limit else { return nil }
            var size64: UInt64 = 0
            for i in 0..<8 {
                size64 = (size64 << 8) | UInt64(bytes[offset + 8 + i])
            }
            guard size64 >= 16, size64 <= UInt64(limit - offset) else { return nil }
            boxSize = Int(size64)
            contentStart = offset + 16
        } else if size32 == 0 {
            boxSize = limit - offset
        }

        guard boxSize >= (contentStart - offset), offset + boxSize <= limit else { return nil }
        return MP4Box(start: offset, contentStart: contentStart, end: offset + boxSize, type: type)
    }

    private static func findBox(in bytes: [UInt8], start: Int, end: Int, type target: String) -> MP4Box? {
        var pos = start
        while pos + 8 <= end {
            guard let box = readBoxHeader(in: bytes, at: pos, limit: end) else { break }
            if box.type == target {
                return box
            }
            pos = box.end
        }
        return nil
    }

    /// Zeroes a FullBox duration field given offsets relative to `box.contentStart` (where byte 0 is `version`).
    private static func zeroFullBoxDuration(in bytes: inout [UInt8], box: MP4Box, v0Offset: Int, v1Offset: Int) -> Bool {
        guard box.contentStart + 4 <= box.end else { return false }
        let version = bytes[box.contentStart]
        guard version == 0 || version == 1 else { return false }
        let fieldOffset = box.contentStart + (version == 0 ? v0Offset : v1Offset)
        let fieldLength = (version == 0) ? 4 : 8
        guard fieldOffset + fieldLength <= box.end else { return false }

        var hadNonZero = false
        for i in 0..<fieldLength where bytes[fieldOffset + i] != 0 {
            hadNonZero = true
            bytes[fieldOffset + i] = 0
        }
        return hadNonZero
    }
}
