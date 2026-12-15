import Foundation

/// Decodes a byte stream that arrives in arbitrary chunks. A pipe read can end
/// in the middle of a multi-byte character; the incomplete tail is kept for the
/// next chunk instead of becoming U+FFFD on both sides of the cut.
public struct DockerUTF8Decoder: Sendable {
    private var pending = Data()

    public init() {}

    public mutating func decode(_ chunk: Data) -> String {
        pending.append(chunk)
        let keep = Self.incompleteTailLength(pending)
        let end = pending.count - keep
        let text = String(decoding: pending.prefix(end), as: UTF8.self)
        pending = Data(pending.suffix(keep))
        return text
    }

    /// Whatever is left at the end of the stream, decoded leniently.
    public mutating func finish() -> String {
        defer { pending = Data() }
        return pending.isEmpty ? "" : String(decoding: pending, as: UTF8.self)
    }

    /// Number of trailing bytes that start a character which is not complete.
    static func incompleteTailLength(_ data: Data) -> Int {
        let bytes = [UInt8](data.suffix(3))
        var index = bytes.count - 1
        var continuation = 0
        while index >= 0 {
            let byte = bytes[index]
            if byte & 0b1100_0000 == 0b1000_0000 {
                continuation += 1
                index -= 1
                continue
            }
            let needed: Int
            if byte & 0b1110_0000 == 0b1100_0000 { needed = 1 }
            else if byte & 0b1111_0000 == 0b1110_0000 { needed = 2 }
            else if byte & 0b1111_1000 == 0b1111_0000 { needed = 3 }
            else { return 0 }
            return continuation < needed ? continuation + 1 : 0
        }
        return 0
    }
}
