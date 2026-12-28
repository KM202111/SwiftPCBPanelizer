// SPDX-License-Identifier: MIT
/*
MIT License

Copyright (c) 2026 SwiftPCBPanelizer contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/

import Compression
import Foundation

struct ZipEntry {
    let name: String
    let data: Data
}

/// EN: Minimal in-memory ZIP reader/writer (stored and deflate). Nothing is extracted to disk, so entry names cannot
///     escape a directory. Sizes and CRC-32 are checked before data is returned.
///
/// JA: メモリ上だけで処理する最小限のZIP読み書き（無圧縮・deflate）。ディスクへ展開しないため、エントリ名で
///     別の場所へ書き込まれることはない。サイズとCRC-32を確認してから返す。
///
/// DE: Minimaler ZIP-Leser/-Schreiber im Speicher (unkomprimiert und Deflate). Es wird nichts auf die Festplatte
///     entpackt; Größen und CRC-32 werden vor der Rückgabe geprüft.
enum ZipArchive {
    private static let maxEntries = 4_096
    private static let localSignature: UInt32 = 0x0403_4b50
    private static let centralSignature: UInt32 = 0x0201_4b50
    private static let endSignature: UInt32 = 0x0605_4b50

    private static let crcTable: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(UInt32.max) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    private static var damaged: RoutingError { .invalid(TextConstants.Gerber.damagedZip()) }

    static func read(_ data: Data) throws -> [ZipEntry] {
        try PanelValidation.document(data, field: "ZIP")
        let bytes = [UInt8](data)
        func number(_ offset: Int, _ count: Int) throws -> Int {
            guard offset >= 0, offset <= bytes.count - count else { throw damaged }
            return (0..<count).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        guard bytes.count >= 22 else { throw damaged }
        var end = bytes.count - 22
        let earliest = max(0, end - 65_535)
        while try number(end, 4) != Int(endSignature) {
            guard end > earliest else { throw damaged }
            end -= 1
        }
        let count = try number(end + 10, 2)
        var cursor = try number(end + 16, 4)
        // EN: 0xFFFF / 0xFFFFFFFF mark ZIP64. JA: この値はZIP64を示す。DE: Diese Werte kennzeichnen ZIP64.
        guard count != 0xFFFF, cursor != 0xFFFF_FFFF, count <= maxEntries else {
            throw RoutingError.invalid(TextConstants.Gerber.unsupportedZip())
        }
        var entries: [ZipEntry] = []
        var total = 0
        for _ in 0..<count {
            guard try number(cursor, 4) == Int(centralSignature) else { throw damaged }
            let flags = try number(cursor + 8, 2), method = try number(cursor + 10, 2)
            let crc = try number(cursor + 16, 4)
            let packed = try number(cursor + 20, 4), size = try number(cursor + 24, 4)
            let nameLength = try number(cursor + 28, 2)
            let extra = try number(cursor + 30, 2), comment = try number(cursor + 32, 2)
            let local = try number(cursor + 42, 4)
            guard cursor + 46 + nameLength <= bytes.count else { throw damaged }
            let nameData = Data(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            let name =
                String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .shiftJIS)
                ?? String(decoding: nameData, as: UTF8.self)
            cursor += 46 + nameLength + extra + comment
            if name.hasSuffix("/") { continue }
            guard flags & 1 == 0, method == 0 || method == 8, size != 0xFFFF_FFFF else {
                throw RoutingError.invalid(TextConstants.Gerber.unsupportedZip())
            }
            total += size
            guard total <= PanelLimits.maxDocumentBytes else {
                throw RoutingError.invalid(TextConstants.Gerber.unsupportedZip())
            }
            guard try number(local, 4) == Int(localSignature) else { throw damaged }
            let start = try local + 30 + number(local + 26, 2) + number(local + 28, 2)
            guard start <= bytes.count - packed else { throw damaged }
            let input = Array(bytes[start..<(start + packed)])
            let output = method == 0 ? input : try inflate(input, size: size)
            guard output.count == size, Int(crc32(output)) == crc else { throw damaged }
            entries.append(ZipEntry(name: name, data: Data(output)))
        }
        return entries
    }

    static func write(_ entries: [ZipEntry]) throws -> Data {
        var result = Data(), directory = Data()
        func append(_ value: Int, _ count: Int, to data: inout Data) {
            for index in 0..<count { data.append(UInt8(truncatingIfNeeded: value >> (8 * index))) }
        }
        let now = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: Date())
        let time = now.hour! << 11 | now.minute! << 5 | now.second! / 2
        let date = max(0, now.year! - 1980) << 9 | now.month! << 5 | now.day!
        for entry in entries {
            let raw = [UInt8](entry.data), name = Data(entry.name.utf8)
            let compressed = deflate(raw)
            let body = compressed ?? raw
            let offset = result.count
            var header = Data()
            append(20, 2, to: &header)
            append(0x0800, 2, to: &header)
            append(compressed == nil ? 0 : 8, 2, to: &header)
            append(time, 2, to: &header); append(date, 2, to: &header)
            append(Int(crc32(raw)), 4, to: &header)
            append(body.count, 4, to: &header); append(raw.count, 4, to: &header)
            append(name.count, 2, to: &header); append(0, 2, to: &header)
            append(Int(localSignature), 4, to: &result)
            result.append(header); result.append(name); result.append(contentsOf: body)
            append(Int(centralSignature), 4, to: &directory)
            append(20, 2, to: &directory)
            directory.append(header)
            append(0, 10, to: &directory)
            append(offset, 4, to: &directory)
            directory.append(name)
        }
        let start = result.count
        guard start + directory.count < Int(UInt32.max), entries.count < 0xFFFF else {
            throw RoutingError.invalid(TextConstants.Gerber.unsupportedZip())
        }
        result.append(directory)
        append(Int(endSignature), 4, to: &result)
        append(0, 4, to: &result)
        append(entries.count, 2, to: &result); append(entries.count, 2, to: &result)
        append(directory.count, 4, to: &result); append(start, 4, to: &result)
        append(0, 2, to: &result)
        return result
    }

    private static func inflate(_ input: [UInt8], size: Int) throws -> [UInt8] {
        guard size > 0 else { return [] }
        // EN: One spare byte exposes streams longer than declared. JA: 1バイト余分に確保し、申告より長いデータを検出する。
        // DE: Ein Reservebyte deckt Datenströme auf, die länger als angegeben sind.
        var output = [UInt8](repeating: 0, count: size + 1)
        let written = compression_decode_buffer(
            &output, output.count, input, input.count, nil, COMPRESSION_ZLIB)
        guard written == size else { throw damaged }
        output.removeLast()
        return output
    }

    private static func deflate(_ input: [UInt8]) -> [UInt8]? {
        guard input.count > 64 else { return nil }
        var output = [UInt8](repeating: 0, count: input.count)
        let written = compression_encode_buffer(
            &output, output.count, input, input.count, nil, COMPRESSION_ZLIB)
        return written > 0 && written < input.count ? Array(output[..<written]) : nil
    }
}
