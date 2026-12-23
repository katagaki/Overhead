import Foundation
import Compression
import Testing
@testable import Backbone

@Suite("TarGzipArchive")
struct TarGzipArchiveTests {

    private func makeTarBlock(name: String, typeFlag: UInt8, content: Data, prefix: String = "") -> Data {
        var header = Data(count: 512)
        header.replaceSubrange(0..<min(name.utf8.count, 100), with: name.utf8.prefix(100))
        let sizeOctal = String(format: "%011o\0", content.count)
        header.replaceSubrange(124..<(124 + sizeOctal.utf8.count), with: sizeOctal.utf8)
        header[156] = typeFlag
        header.replaceSubrange(257..<263, with: "ustar\0".utf8)
        if !prefix.isEmpty {
            header.replaceSubrange(345..<(345 + min(prefix.utf8.count, 155)), with: prefix.utf8.prefix(155))
        }
        var block = header
        block.append(content)
        let remainder = content.count % 512
        if remainder != 0 {
            block.append(Data(count: 512 - remainder))
        }
        return block
    }

    private func gzip(_ input: Data, fileName: String? = nil) throws -> Data {
        var flags: UInt8 = 0
        if fileName != nil { flags |= 0x08 }
        var out = Data([0x1f, 0x8b, 0x08, flags, 0, 0, 0, 0, 0, 0xff])
        if let fileName {
            out.append(contentsOf: fileName.utf8)
            out.append(0)
        }

        let dstCapacity = max(input.count + 1024, 4096)
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCapacity)
        defer { dst.deallocate() }
        let compressedSize = input.withUnsafeBytes { raw in
            compression_encode_buffer(
                dst, dstCapacity,
                raw.bindMemory(to: UInt8.self).baseAddress!, input.count,
                nil, COMPRESSION_ZLIB
            )
        }
        #expect(compressedSize > 0)
        out.append(dst, count: compressedSize)
        // Trailer: 4-byte CRC32 placeholder + 4-byte ISIZE
        var isize = UInt32(truncatingIfNeeded: input.count).littleEndian
        out.append(Data(count: 4))
        withUnsafeBytes(of: &isize) { out.append(contentsOf: $0) }
        return out
    }

    @Test func extractsFilesAndStripsRootDirectory() throws {
        var tar = Data()
        tar.append(makeTarBlock(name: "OverheadData-main/pax_global_header",
                                typeFlag: UInt8(ascii: "g"),
                                content: Data("52 comment=deadbeef\n".utf8)))
        tar.append(makeTarBlock(name: "OverheadData-main/Lines/Ginza/Line.json",
                                typeFlag: UInt8(ascii: "0"),
                                content: Data("[{\"id\":\"ginza\"}]".utf8)))
        tar.append(makeTarBlock(name: "OverheadData-main/Lines/Ginza/Badge.json",
                                typeFlag: UInt8(ascii: "0"),
                                content: Data("{\"lines\":{}}".utf8)))
        tar.append(Data(count: 1024))

        let gz = try gzip(tar, fileName: "OverheadData-main.tar")
        let files = try TarGzipArchive.extract(gz)

        #expect(files.count == 2)
        #expect(files["Lines/Ginza/Line.json"] == Data("[{\"id\":\"ginza\"}]".utf8))
        #expect(files["Lines/Ginza/Badge.json"] == Data("{\"lines\":{}}".utf8))
    }

    @Test func extractsPaxLongPath() throws {
        let longPath = "OverheadData-main/Lines/" + String(repeating: "あ", count: 40) + "/Line.json"
        let recordBody = " path=\(longPath)\n"
        var totalLen = recordBody.utf8.count + 2
        while "\(totalLen)\(recordBody)".utf8.count != totalLen {
            totalLen = "\(totalLen)\(recordBody)".utf8.count
        }
        let paxData = Data("\(totalLen)\(recordBody)".utf8)

        var tar = Data()
        tar.append(makeTarBlock(name: "PaxHeader", typeFlag: UInt8(ascii: "x"), content: paxData))
        tar.append(makeTarBlock(name: "truncated", typeFlag: UInt8(ascii: "0"), content: Data("ok".utf8)))
        tar.append(Data(count: 1024))

        let files = try TarGzipArchive.extract(try gzip(tar))
        let expectedKey = "Lines/" + String(repeating: "あ", count: 40) + "/Line.json"
        #expect(files[expectedKey] == Data("ok".utf8))
    }

    @Test func rejectsInvalidGzip() {
        #expect(throws: TarGzipError.self) {
            _ = try TarGzipArchive.extract(Data("not a gzip file at all".utf8))
        }
    }

    private func makePendingLine(id: String, bytes: Int, needsLine: Bool) -> PendingLine {
        let json = """
        {"id":"\(id)","folder":"\(id)","operatorId":"op","colorHex":"#000000","isLoop":false,"symbol":"A","badgeStyle":"jr","stationCount":1,"bytes":\(bytes),"sha256":"a","badgeSha256":"b","connects":[],"name":{"ja":"\(id)","en":"\(id)"}}
        """
        let line = try! JSONDecoder().decode(CatalogLine.self, from: Data(json.utf8))
        return PendingLine(line: line, needsLine: needsLine, needsBadge: true)
    }

    @Test func bulkThresholdExcludesBadgeOnlyAndSmallUpdates() {
        let catalogBytes = 50_000_000
        let badgeOnly = (0..<30).map { makePendingLine(id: "b\($0)", bytes: 500_000, needsLine: false) }
        #expect(!LineDataInstaller.shouldUseBulkArchive(for: badgeOnly, catalogBytes: catalogBytes))

        let smallUpdate = (0..<25).map { makePendingLine(id: "s\($0)", bytes: 100_000, needsLine: true) }
        #expect(!LineDataInstaller.shouldUseBulkArchive(for: smallUpdate, catalogBytes: catalogBytes))

        let bulkUpdate = (0..<25).map { makePendingLine(id: "l\($0)", bytes: 1_200_000, needsLine: true) }
        #expect(LineDataInstaller.shouldUseBulkArchive(for: bulkUpdate, catalogBytes: catalogBytes))
    }
}
