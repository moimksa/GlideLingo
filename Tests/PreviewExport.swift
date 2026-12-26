import Foundation

/// Strip optional metadata segments from the system JPEG encoder without
/// recompressing image data. Keep JFIF and the ICC profile for color accuracy.
func previewJPEG(_ encoded: Data) throws -> Data {
    let bytes = [UInt8](encoded)
    guard bytes.starts(with: [0xff, 0xd8]) else { throw Issue("Invalid JPEG header") }
    var result = Data(bytes.prefix(2))
    var position = 2
    while position + 4 <= bytes.count, bytes[position] == 0xff {
        let marker = bytes[position + 1]
        if marker == 0xda {
            result.append(contentsOf: bytes[position...])
            return result
        }
        let length = Int(bytes[position + 2]) * 256 + Int(bytes[position + 3])
        let end = position + length + 2
        guard length >= 2, end <= bytes.count else { break }
        if marker != 0xfe && (!(0xe0...0xef).contains(marker) || marker == 0xe0 || marker == 0xe2) {
            result.append(contentsOf: bytes[position..<end])
        }
        position = end
    }
    throw Issue("Malformed JPEG metadata")
}
