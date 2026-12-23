import Foundation
import Compression

enum TarGzipError: Error {
    case invalidGzipHeader
    case decompressionFailed
    case invalidTarArchive
}

enum TarGzipArchive {

    static func extract(_ gzipData: Data) throws -> [String: Data] {
        let tarData = try gunzip(gzipData)
        return try untar(tarData)
    }

    static func gunzip(_ data: Data) throws -> Data {
        guard data.count >= 18 else { throw TarGzipError.invalidGzipHeader }
        var output = Data()
        output.reserveCapacity(data.count * 4)

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                throw TarGzipError.invalidGzipHeader
            }
            let total = rawBuffer.count
            var offset = 0

            while offset < total {
                guard offset + 18 <= total,
                      base[offset] == 0x1f,
                      base[offset + 1] == 0x8b,
                      base[offset + 2] == 0x08 else {
                    throw TarGzipError.invalidGzipHeader
                }
                let flags = base[offset + 3]
                offset += 10

                if (flags & 0x04) != 0 {
                    guard offset + 2 <= total else { throw TarGzipError.invalidGzipHeader }
                    let extraLen = Int(base[offset]) | (Int(base[offset + 1]) << 8)
                    offset += 2 + extraLen
                }
                if (flags & 0x08) != 0 {
                    while offset < total && base[offset] != 0 { offset += 1 }
                    offset += 1
                }
                if (flags & 0x10) != 0 {
                    while offset < total && base[offset] != 0 { offset += 1 }
                    offset += 1
                }
                if (flags & 0x02) != 0 {
                    offset += 2
                }
                guard offset < total - 8 else { throw TarGzipError.invalidGzipHeader }

                let dummyDst = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
                defer { dummyDst.deallocate() }
                var stream = compression_stream(
                    dst_ptr: dummyDst, dst_size: 0,
                    src_ptr: base, src_size: 0,
                    state: nil
                )
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                    throw TarGzipError.decompressionFailed
                }
                defer { compression_stream_destroy(&stream) }

                let srcLength = total - offset - 8
                stream.src_ptr = base.advanced(by: offset)
                stream.src_size = srcLength

                let chunkSize = 256 * 1024
                let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
                defer { dstBuffer.deallocate() }

                var finishedMember = false
                while !finishedMember {
                    stream.dst_ptr = dstBuffer
                    stream.dst_size = chunkSize
                    let status = compression_stream_process(&stream, 0)
                    let produced = chunkSize - stream.dst_size
                    if produced > 0 {
                        output.append(dstBuffer, count: produced)
                    }
                    switch status {
                    case COMPRESSION_STATUS_OK:
                        if stream.src_size == 0 && produced == 0 {
                            throw TarGzipError.decompressionFailed
                        }
                    case COMPRESSION_STATUS_END:
                        finishedMember = true
                    default:
                        throw TarGzipError.decompressionFailed
                    }
                }

                let consumed = (total - offset - 8) - stream.src_size
                offset += consumed + 8
                // Skip trailing zero padding if any, otherwise loop for concatenated members.
                while offset < total && base[offset] == 0 { offset += 1 }
            }
        }
        return output
    }

    static func untar(_ data: Data) throws -> [String: Data] {
        var files: [String: Data] = [:]
        var offset = 0
        let total = data.count
        var nextPaxPath: String?
        var nextPaxSize: Int?
        var nextGnuLongName: String?

        while offset + 512 <= total {
            let header = data.subdata(in: offset..<(offset + 512))
            if header.allSatisfy({ $0 == 0 }) { break }

            let name = parseString(header, offset: 0, length: 100)
            let size = parseOctal(header, offset: 124, length: 12)
            let typeFlag = header[156]
            let prefix = parseString(header, offset: 345, length: 155)

            offset += 512
            let fileSize = nextPaxSize ?? size
            guard fileSize >= 0, offset + fileSize <= total else {
                throw TarGzipError.invalidTarArchive
            }

            let contentRange = offset..<(offset + fileSize)
            let padded = ((fileSize + 511) / 512) * 512
            offset += padded

            switch typeFlag {
            case UInt8(ascii: "x"):
                let pax = parsePax(data.subdata(in: contentRange))
                nextPaxPath = pax["path"]
                if let sizeStr = pax["size"], let parsedSize = Int(sizeStr) {
                    nextPaxSize = parsedSize
                }
            case UInt8(ascii: "g"):
                break
            case UInt8(ascii: "L"):
                let raw = data.subdata(in: contentRange)
                let trimmed = raw.prefix { $0 != 0 }
                nextGnuLongName = String(decoding: trimmed, as: UTF8.self)
            case 0, UInt8(ascii: "0"):
                let fullPath: String
                if let paxPath = nextPaxPath {
                    fullPath = paxPath
                } else if let gnuName = nextGnuLongName {
                    fullPath = gnuName
                } else if !prefix.isEmpty {
                    fullPath = "\(prefix)/\(name)"
                } else {
                    fullPath = name
                }
                nextPaxPath = nil
                nextPaxSize = nil
                nextGnuLongName = nil

                let normalized = stripRootComponent(fullPath)
                if !normalized.isEmpty {
                    files[normalized] = data.subdata(in: contentRange)
                }
            default:
                nextPaxPath = nil
                nextPaxSize = nil
                nextGnuLongName = nil
            }
        }
        return files
    }

    private static func stripRootComponent(_ path: String) -> String {
        var s = path
        while s.hasPrefix("./") { s.removeFirst(2) }
        if let slash = s.firstIndex(of: "/") {
            return String(s[s.index(after: slash)...])
        }
        return ""
    }

    private static func parseString(_ header: Data, offset: Int, length: Int) -> String {
        let slice = header[offset..<(offset + length)]
        let trimmed = slice.prefix { $0 != 0 }
        return String(decoding: trimmed, as: UTF8.self)
    }

    private static func parseOctal(_ header: Data, offset: Int, length: Int) -> Int {
        // GNU tar base-256 encoding for sizes >= 8 GB
        if (header[offset] & 0x80) != 0 {
            var value = Int(header[offset] & 0x7f)
            for i in 1..<length {
                value = (value << 8) | Int(header[offset + i])
            }
            return value
        }
        let str = parseString(header, offset: offset, length: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(str, radix: 8) ?? 0
    }

    private static func parsePax(_ data: Data) -> [String: String] {
        var result: [String: String] = [:]
        let text = String(decoding: data, as: UTF8.self)
        var idx = text.startIndex
        while idx < text.endIndex {
            guard let space = text[idx...].firstIndex(of: " "),
                  let length = Int(text[idx..<space]),
                  length > 0 else { break }
            let recordEnd = text.utf8.index(idx, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
            let bodyStart = text.index(after: space)
            if bodyStart < recordEnd {
                var body = String(text[bodyStart..<recordEnd])
                if body.hasSuffix("\n") { body.removeLast() }
                if let eq = body.firstIndex(of: "=") {
                    let key = String(body[..<eq])
                    let value = String(body[body.index(after: eq)...])
                    result[key] = value
                }
            }
            idx = recordEnd
        }
        return result
    }
}
