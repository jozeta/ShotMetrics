import Foundation

/// When a movie file was made and changed. AVFoundation writes it in the header of the movie and of each track, whether asked to or not.
public enum MovieTimes {
    private struct Box {
        let kind: String
        /// Where what is in it starts.
        let content: UInt64
        let end: UInt64
    }

    /// Sets the times to zero, which means that they aren't known. The file stays as long as it was.
    public static func remove(from file: URL) throws {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        guard let movie = try boxes(in: handle, 0..<handle.seekToEnd()).first(where: { $0.kind == "moov" }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try clear(in: movie, of: handle)
        try handle.synchronize()
    }

    private static func clear(in parent: Box, of handle: FileHandle) throws {
        for box in try boxes(in: handle, parent.content..<parent.end) {
            switch box.kind {
            case "trak", "mdia":
                try clear(in: box, of: handle)
            case "mvhd", "tkhd", "mdhd":
                // A version, three bytes of flags, and then the two times.
                guard let version = try bytes(1, at: box.content, of: handle).first else { continue }
                let length = version == 1 ? 16 : 8
                guard box.content + 4 + UInt64(length) <= box.end else { throw CocoaError(.fileReadCorruptFile) }
                try handle.seek(toOffset: box.content + 4)
                try handle.write(contentsOf: Data(count: length))
            default:
                break
            }
        }
    }

    private static func boxes(in handle: FileHandle, _ range: Range<UInt64>) throws -> [Box] {
        var found: [Box] = [], start = range.lowerBound
        while start + 8 <= range.upperBound {
            let head = try bytes(8, at: start, of: handle)
            var length = number(head.prefix(4)), content = start + 8
            if length == 1 {
                length = try number(bytes(8, at: start + 8, of: handle))
                content += 8
            } else if length == 0 {
                // The last one can go on to the end of the file.
                length = range.upperBound - start
            }
            guard length >= content - start, length <= range.upperBound - start else { throw CocoaError(.fileReadCorruptFile) }
            found.append(Box(kind: String(bytes: head.suffix(4), encoding: .ascii) ?? "", content: content, end: start + length))
            start += length
        }
        return found
    }

    private static func bytes(_ count: Int, at offset: UInt64, of handle: FileHandle) throws -> Data {
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    private static func number(_ bytes: Data) -> UInt64 { bytes.reduce(0) { $0 << 8 | UInt64($1) } }
}
