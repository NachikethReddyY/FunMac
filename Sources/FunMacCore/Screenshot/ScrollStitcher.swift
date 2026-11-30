import Foundation

/// Joins scrolling captures. Each frame is reduced to one signature per pixel
/// row. The stitcher finds how many rows at the bottom of the previous frame
/// reappear at the top of the next one.
public enum ScrollStitcher {
    /// The number of rows where `next`'s top matches `previous`'s bottom: the
    /// largest overlap, of at least `minimumOverlap` rows. Rows of `next` from
    /// that index on are new content. Returns nil when no overlap is found.
    public static func overlap<Row: Equatable>(
        previous: [Row],
        next: [Row],
        minimumOverlap: Int
    ) -> Int? {
        let maxOverlap = min(previous.count, next.count)
        guard maxOverlap >= minimumOverlap, minimumOverlap > 0 else { return nil }
        for length in stride(from: maxOverlap, through: minimumOverlap, by: -1) {
            let tail = previous[(previous.count - length)...]
            let head = next[..<length]
            if tail.elementsEqual(head) {
                return length
            }
        }
        return nil
    }

    /// Hashes one row of 8-bit grayscale samples to a signature, so frames can
    /// be compared without keeping their pixels.
    public static func signature(ofRow samples: UnsafeRawBufferPointer) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in samples {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
