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

import Foundation

// EN: Gerber (RS-274X / X2) and Excellon syntax tokens stay next to the grammar that uses them; user-facing text is in
//     TextConstants.Gerber. Written from the public Gerber Layer Format Specification.
// JA: ガーバー（RS-274X / X2）とExcellonの構文記号は、それを使う文法の処理と同じ場所に置く。画面に出す文は
//     TextConstants.Gerberに置く。公開されているGerber Layer Format Specificationをもとに実装している。
// DE: Gerber- und Excellon-Syntaxzeichen stehen direkt bei der Grammatik; sichtbare Texte in TextConstants.Gerber.
//     Grundlage ist die öffentliche Gerber Layer Format Specification.

/// EN: Aperture with all lengths in mm. Macros are evaluated to literal numbers, so units, D-codes and macro names of
///     different boards cannot conflict.
/// JA: 長さをすべてmmにしたアパーチャ。マクロは数値へ展開するため、基板ごとの単位・Dコード・マクロ名が衝突しない。
/// DE: Blende mit allen Längen in mm. Makros werden zu Zahlen ausgewertet, damit Einheiten, D-Codes und Makronamen
///     verschiedener Platinen nicht kollidieren.
enum GerberAperture: Hashable {
    case standard(Character, [Double])
    case macro([[Double]])
}

enum GerberOperation {
    case select(Int)
    case move(RoutePoint)
    case line(RoutePoint)
    case arc(RoutePoint, center: RoutePoint, clockwise: Bool)
    case flash(RoutePoint)
    case region(Bool)
    case polarity(dark: Bool)
    case transform(String)
    case stepRepeat(x: Int, y: Int, dx: Double, dy: Double)
}

struct GerberLayer {
    var apertures: [GerberAperture] = []
    var operations: [GerberOperation] = []
    var fileFunction: String?

    /// EN: Bounds of drawn centerlines [mm]. JA: 描画の中心線の範囲 [mm]。DE: Grenzen der gezeichneten Mittellinien [mm].
    var bounds: RouteRect? {
        var box: RouteRect?
        func add(_ p: RoutePoint) {
            guard let b = box else { box = RouteRect(minX: p.x, minY: p.y, maxX: p.x, maxY: p.y); return }
            box = RouteRect(minX: min(b.minX, p.x), minY: min(b.minY, p.y), maxX: max(b.maxX, p.x), maxY: max(b.maxY, p.y))
        }
        var current = RoutePoint(x: 0, y: 0)
        for operation in operations {
            switch operation {
            case .move(let p): current = p
            case .line(let p), .arc(let p, _, _): add(current); add(p); current = p
            case .flash(let p): add(p); current = p
            default: break
            }
        }
        return box
    }

    var flashes: [RoutePoint] {
        operations.compactMap { if case .flash(let p) = $0 { return p }; return nil }
    }
}

// MARK: - Gerber parser

struct GerberParser {
    private var layer = GerberLayer()
    private var unit: Double?
    private var digits: (x: (Int, Int), y: (Int, Int))?
    private var trailingSuppressed = false
    private var incremental = false
    private var interpolation = 1
    private var multiQuadrant = false
    private var inRegion = false
    private var position: RoutePoint?
    private var lastOperation: Int?
    private var selected = false
    private var macros: [String: [String]] = [:]
    private var definitions: [Int: Int] = [:]
    private var indices: [GerberAperture: Int] = [:]

    static func looksLikeGerber(_ data: Data) -> Bool {
        data.prefix(65_536).range(of: Data("%FS".utf8)) != nil
    }

    static func parse(_ data: Data) throws -> GerberLayer {
        try PanelValidation.document(data, field: "Gerber")
        var parser = GerberParser()
        try parser.run([UInt8](data))
        return parser.layer
    }

    private static func unsupported(_ command: String) -> RoutingError {
        .invalid(TextConstants.Gerber.unsupportedCommand(String(command.prefix(40))))
    }

    private mutating func run(_ bytes: [UInt8]) throws {
        let percent = UInt8(ascii: "%"), star = UInt8(ascii: "*")
        var index = 0, finished = false
        while index < bytes.count && !finished {
            let byte = bytes[index]
            if byte <= 32 || byte == star { index += 1; continue }
            let isExtended = byte == percent
            let start = isExtended ? index + 1 : index
            guard let end = bytes[start...].firstIndex(of: isExtended ? percent : star) else {
                throw RoutingError.invalid(TextConstants.Gerber.truncatedFile())
            }
            let text = String(decoding: bytes[start..<end].filter { $0 > 31 }, as: UTF8.self)
            index = end + 1
            if isExtended {
                try extended(text)
            } else {
                finished = try word(text)
            }
            guard layer.operations.count <= PanelLimits.maxSyntaxNodes * 4 else {
                throw RoutingError.invalid(TextConstants.Gerber.tooComplex())
            }
            if layer.operations.count & 0xFFFF == 0 { try Task.checkCancellation() }
        }
        guard finished else { throw RoutingError.invalid(TextConstants.Gerber.truncatedFile()) }
        guard !inRegion else { throw Self.unsupported("G36") }
    }

    private mutating func attribute(_ text: String) {
        let prefix = "TF.FileFunction,"
        if text.hasPrefix(prefix) { layer.fileFunction = String(text.dropFirst(prefix.count)) }
    }

    private mutating func extended(_ text: String) throws {
        let blocks = text.split(separator: "*").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = blocks.first else { return }
        if first.hasPrefix("AM") {
            macros[String(first.dropFirst(2))] = Array(blocks.dropFirst())
            return
        }
        for block in blocks {
            let body = String(block.dropFirst(2))
            switch block.prefix(2) {
            case "FS": try format(body)
            case "MO":
                guard body == "MM" || body == "IN" else { throw Self.unsupported(block) }
                try setUnit(body == "MM" ? 1 : 25.4)
            case "AD": try defineAperture(body)
            case "LP":
                guard body == "D" || body == "C" else { throw Self.unsupported(block) }
                layer.operations.append(.polarity(dark: body == "D"))
            case "LM", "LR", "LS": layer.operations.append(.transform(block))
            case "SR": try stepRepeat(body)
            case "TF": attribute(block)
            case "TA", "TO", "TD", "IN", "LN": break
            // EN: Obsolete image commands are accepted only when they change nothing.
            // JA: 廃止された画像全体の命令は、何も変えない値の場合だけ受け付ける。
            // DE: Veraltete Bildbefehle nur akzeptieren, wenn sie nichts verändern.
            case "IP": guard body == "POS" else { throw Self.unsupported(block) }
            case "AS": guard body == "AXBY" else { throw Self.unsupported(block) }
            case "OF", "MI", "IR", "SF":
                let expected = block.hasPrefix("SF") ? 1.0 : 0.0
                let values = body.split(whereSeparator: { $0 == "A" || $0 == "B" })
                guard values.allSatisfy({ Double($0) == expected }) else { throw Self.unsupported(block) }
            default: throw Self.unsupported(block)
            }
        }
    }

    private mutating func setUnit(_ value: Double) throws {
        guard unit == nil || unit == value else { throw Self.unsupported("MO / G70 / G71") }
        unit = value
    }

    private mutating func format(_ body: String) throws {
        let characters = Array(body)
        func pair(_ axis: Character) -> (Int, Int)? {
            guard let i = characters.firstIndex(of: axis), i + 2 < characters.count,
                let whole = characters[i + 1].wholeNumberValue, let fraction = characters[i + 2].wholeNumberValue
            else { return nil }
            return (whole, fraction)
        }
        guard let x = pair("X"), let y = pair("Y") else { throw Self.unsupported("FS" + body) }
        digits = (x, y)
        trailingSuppressed = characters.first == "T"
        incremental = characters.prefix(2).contains("I")
    }

    private func length(_ text: Substring) throws -> Double {
        guard let value = Double(text), value.isFinite else { throw Self.unsupported(String(text)) }
        guard let unit else { throw RoutingError.invalid(TextConstants.Gerber.missingUnits()) }
        return value * unit
    }

    private mutating func stepRepeat(_ body: String) throws {
        guard !body.isEmpty else {
            layer.operations.append(.stepRepeat(x: 1, y: 1, dx: 0, dy: 0))
            return
        }
        var values: [Character: Substring] = [:]
        var rest = body[...]
        while let axis = rest.popFirst() {
            let value = rest.prefix { !$0.isLetter }
            values[axis] = value
            rest = rest.dropFirst(value.count)
        }
        guard let x = Int(values["X"] ?? "1"), let y = Int(values["Y"] ?? "1"), x > 0, y > 0,
            x <= PanelLimits.maxBoardPositions / y
        else { throw Self.unsupported("SR" + body) }
        layer.operations.append(
            .stepRepeat(x: x, y: y, dx: try length(values["I"] ?? "0"), dy: try length(values["J"] ?? "0")))
    }

    // MARK: Apertures

    private mutating func defineAperture(_ body: String) throws {
        let failure = Self.unsupported("AD" + body)
        guard body.first == "D" else { throw failure }
        let number = body.dropFirst().prefix { $0.isNumber }
        let rest = body.dropFirst(1 + number.count)
        guard let code = Int(number), code >= 10 else { throw failure }
        let parts = rest.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first.map(String.init), !name.isEmpty else { throw failure }
        let values = try (parts.count > 1 ? parts[1].split(whereSeparator: { $0 == "X" || $0 == "x" }) : []).map {
            text -> Double in
            guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value.isFinite else { throw failure }
            return value
        }
        guard let unit else { throw RoutingError.invalid(TextConstants.Gerber.missingUnits()) }
        let aperture: GerberAperture
        if let macro = macros[name] {
            aperture = .macro(try GerberMacro.evaluate(macro, parameters: values, unit: unit))
        } else {
            switch name {
            case "C" where (1...3).contains(values.count), "R" where (2...4).contains(values.count),
                "O" where (2...4).contains(values.count):
                aperture = .standard(Character(name), values.map { $0 * unit })
            case "P" where (2...5).contains(values.count):
                aperture = .standard("P", values.enumerated().map { [1, 2].contains($0.offset) ? $0.element : $0.element * unit })
            default: throw failure
            }
        }
        if let known = indices[aperture] {
            definitions[code] = known
        } else {
            indices[aperture] = layer.apertures.count
            definitions[code] = layer.apertures.count
            layer.apertures.append(aperture)
        }
    }

    // MARK: Function codes and coordinates

    private func coordinate(_ text: Substring, _ size: (Int, Int)?) throws -> Double {
        guard let unit else { throw RoutingError.invalid(TextConstants.Gerber.missingUnits()) }
        if text.contains(".") {
            guard let value = Double(text), value.isFinite else { throw Self.unsupported(String(text)) }
            return value * unit
        }
        guard let size else { throw Self.unsupported("FS") }
        let negative = text.hasPrefix("-")
        var number = String(text.drop { $0 == "-" || $0 == "+" })
        if trailingSuppressed { number += String(repeating: "0", count: max(0, size.0 + size.1 - number.count)) }
        guard let value = Int(number), value >= 0 else { throw Self.unsupported(String(text)) }
        return (negative ? -1 : 1) * Double(value) / pow(10, Double(size.1)) * unit
    }

    /// EN: Return true at end of file. JA: ファイル終端でtrueを返す。DE: Am Dateiende true zurückgeben.
    private mutating func word(_ raw: String) throws -> Bool {
        if raw.hasPrefix("G04") || raw.hasPrefix("G4 ") || raw == "G4" {
            if let marker = raw.range(of: "#@!") {
                attribute(raw[marker.upperBound...].trimmingCharacters(in: .whitespaces))
            }
            return false
        }
        var rest = raw.filter { $0 != " " }[...]
        var axes: [Character: Substring] = [:]
        var operation: Int?
        while let letter = rest.popFirst() {
            let value = rest.prefix { $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }
            rest = rest.dropFirst(value.count)
            switch letter {
            case "G":
                switch Int(value) {
                case 0, 1: interpolation = 1
                case 2: interpolation = 2
                case 3: interpolation = 3
                case 36: inRegion = true; layer.operations.append(.region(true))
                case 37: inRegion = false; layer.operations.append(.region(false))
                case 54, 55: break
                case 70: try setUnit(25.4)
                case 71: try setUnit(1)
                case 74: multiQuadrant = false
                case 75: multiQuadrant = true
                case 90: incremental = false
                case 91: incremental = true
                default: throw Self.unsupported(raw)
                }
            case "X", "Y", "I", "J": axes[letter] = value
            case "D":
                guard let code = Int(value) else { throw Self.unsupported(raw) }
                if code >= 10 {
                    guard let aperture = definitions[code] else {
                        throw RoutingError.invalid(TextConstants.Gerber.undefinedAperture("D\(code)"))
                    }
                    layer.operations.append(.select(aperture))
                    selected = true
                } else {
                    operation = code
                }
            case "M":
                guard [0, 1, 2].contains(Int(value) ?? -1) else { throw Self.unsupported(raw) }
                if Int(value) == 1 { return false }
                return true
            case "N": break
            default: throw Self.unsupported(raw)
            }
        }
        guard operation != nil || !axes.isEmpty else { return false }
        // EN: Coordinates without D01-D03 repeat the previous operation (obsolete but common).
        // JA: D01〜D03のない座標は直前の操作を繰り返す（廃止されたが古いデータに多い）。
        // DE: Koordinaten ohne D01-D03 wiederholen die vorherige Operation (veraltet, aber verbreitet).
        guard let code = operation ?? lastOperation else { throw Self.unsupported(raw) }
        lastOperation = code
        let previous = position ?? RoutePoint(x: 0, y: 0)
        var target = previous
        if let x = axes["X"] { target.x = try coordinate(x, digits?.x) + (incremental ? previous.x : 0) }
        if let y = axes["Y"] { target.y = try coordinate(y, digits?.y) + (incremental ? previous.y : 0) }
        try PanelRouting.validatePoints([target])
        switch code {
        case 1:
            guard selected || inRegion else {
                throw RoutingError.invalid(TextConstants.Gerber.undefinedAperture(raw))
            }
            if position == nil { layer.operations.append(.move(previous)) }
            if interpolation == 1 {
                layer.operations.append(.line(target))
            } else {
                let offset = RoutePoint(
                    x: try axes["I"].map { try coordinate($0, digits?.x) } ?? 0,
                    y: try axes["J"].map { try coordinate($0, digits?.y) } ?? 0)
                try appendArc(from: previous, to: target, offset: offset)
            }
        case 2: layer.operations.append(.move(target))
        case 3:
            guard selected && !inRegion else {
                throw RoutingError.invalid(TextConstants.Gerber.undefinedAperture(raw))
            }
            layer.operations.append(.flash(target))
        default: throw Self.unsupported(raw)
        }
        position = target
        return false
    }

    /// EN: Convert single-quadrant (G74) arcs, whose center offsets are unsigned, to multi-quadrant centers.
    /// JA: 中心位置に符号がない単一象限（G74）の円弧を、複数象限用の中心へ変換する。
    /// DE: Einquadrantenbögen (G74) mit vorzeichenlosen Mittelpunktsabständen in Mehrquadrantenbögen umwandeln.
    private mutating func appendArc(from start: RoutePoint, to end: RoutePoint, offset: RoutePoint) throws {
        let clockwise = interpolation == 2
        guard !multiQuadrant else {
            layer.operations.append(.arc(end, center: start + offset, clockwise: clockwise))
            return
        }
        guard (end - start).length > 1e-9 else { layer.operations.append(.line(end)); return }
        let candidates = [(1.0, 1.0), (1, -1), (-1, 1), (-1, -1)].map {
            RoutePoint(x: start.x + abs(offset.x) * $0.0, y: start.y + abs(offset.y) * $0.1)
        }.filter { abs(Self.sweep(center: $0, start: start, end: end, clockwise: clockwise)) <= .pi / 2 + 0.02 }
        guard let center = candidates.min(by: {
            abs((start - $0).length - (end - $0).length) < abs((start - $1).length - (end - $1).length)
        }) else { throw Self.unsupported("G74") }
        layer.operations.append(.arc(end, center: center, clockwise: clockwise))
    }

    /// EN: Signed angle [rad]; equal endpoints mean a full circle. JA: 符号付き角度 [rad]。始点と終点が同じなら全円。
    /// DE: Vorzeichenbehafteter Winkel [rad]; gleiche Endpunkte bedeuten einen Vollkreis.
    static func sweep(center: RoutePoint, start: RoutePoint, end: RoutePoint, clockwise: Bool) -> Double {
        var angle = atan2(end.y - center.y, end.x - center.x) - atan2(start.y - center.y, start.x - center.x)
        if (end - start).length < 1e-9 { return clockwise ? -2 * .pi : 2 * .pi }
        if clockwise { while angle >= 0 { angle -= 2 * .pi } } else { while angle <= 0 { angle += 2 * .pi } }
        return angle
    }
}

// MARK: - Aperture macros

private enum GerberMacro {
    static func evaluate(_ blocks: [String], parameters: [Double], unit: Double) throws -> [[Double]] {
        var variables = Dictionary(uniqueKeysWithValues: parameters.enumerated().map { ($0.offset + 1, $0.element) })
        var result: [[Double]] = []
        for block in blocks {
            let text = block.filter { !$0.isWhitespace }
            func failure() -> RoutingError { .invalid(TextConstants.Gerber.unsupportedCommand("AM " + text.prefix(36))) }
            if text.hasPrefix("$") {
                let sides = text.split(separator: "=", maxSplits: 1)
                guard sides.count == 2, let index = Int(sides[0].dropFirst()) else { throw failure() }
                variables[index] = try Expression.value(sides[1], variables)
                continue
            }
            // EN: Primitive 0 is a comment. JA: プリミティブ0はコメント。DE: Primitive 0 ist ein Kommentar.
            if text.first == "0" { continue }
            var values = try text.split(separator: ",").map { try Expression.value($0, variables) }
            guard let code = values.first, values.allSatisfy(\.isFinite) else { throw failure() }
            let lengths: [Int], counts: ClosedRange<Int>
            switch code {
            case 1: lengths = [2, 3, 4]; counts = 5...6
            case 2, 20: lengths = [2, 3, 4, 5, 6]; counts = 8...8
            case 21, 22: lengths = [2, 3, 4, 5]; counts = 7...7
            case 4:
                guard values.count > 2, values[2] >= 1, values[2] <= 10_000 else { throw failure() }
                let points = 2 * (Int(values[2]) + 1)
                lengths = Array(3..<(3 + points)); counts = (4 + points)...(4 + points)
            case 5: lengths = [3, 4, 5]; counts = 7...7
            case 6: lengths = [1, 2, 3, 4, 5, 7, 8]; counts = 10...10
            case 7: lengths = [1, 2, 3, 4, 5]; counts = 7...7
            default: throw failure()
            }
            guard counts.contains(values.count) else { throw failure() }
            for index in lengths { values[index] *= unit }
            result.append(values)
        }
        return result
    }

    private struct Expression {
        var text: [Character]
        var index = 0
        let variables: [Int: Double]

        static func value(_ text: Substring, _ variables: [Int: Double]) throws -> Double {
            var expression = Expression(text: Array(text), variables: variables)
            let result = try expression.sum(depth: 0)
            guard expression.index == expression.text.count else { throw expression.failure }
            return result
        }

        var failure: RoutingError { .invalid(TextConstants.Gerber.unsupportedCommand("AM " + String(text.prefix(36)))) }
        var next: Character? { index < text.count ? text[index] : nil }

        mutating func sum(depth: Int) throws -> Double {
            var result = try product(depth: depth)
            while let sign = next, sign == "+" || sign == "-" {
                index += 1
                let value = try product(depth: depth)
                result += sign == "+" ? value : -value
            }
            return result
        }

        mutating func product(depth: Int) throws -> Double {
            var result = try factor(depth: depth)
            while let sign = next, "xX/".contains(sign) {
                index += 1
                let value = try factor(depth: depth)
                result = sign == "/" ? result / value : result * value
            }
            return result
        }

        mutating func factor(depth: Int) throws -> Double {
            guard depth < PanelLimits.maxParserDepth, let character = next else { throw failure }
            if character == "+" || character == "-" {
                index += 1
                let value = try factor(depth: depth + 1)
                return character == "-" ? -value : value
            }
            if character == "(" {
                index += 1
                let value = try sum(depth: depth + 1)
                guard next == ")" else { throw failure }
                index += 1
                return value
            }
            let isVariable = character == "$"
            if isVariable { index += 1 }
            let start = index
            while let digit = next, digit.isNumber || digit == "." { index += 1 }
            let number = String(text[start..<index])
            if isVariable {
                guard let key = Int(number) else { throw failure }
                return variables[key] ?? 0
            }
            guard let value = Double(number) else { throw failure }
            return value
        }
    }
}

// MARK: - Gerber writer

/// EN: Merge translated copies into one mm / 4.6 Gerber file with a shared, renumbered aperture table.
/// JA: 移動した複製を1つのガーバー（mm・4.6形式）へまとめ、アパーチャを共通の番号へ振り直す。
/// DE: Verschobene Kopien in einer Gerber-Datei (mm, 4.6) mit gemeinsamer, neu nummerierter Blendentabelle vereinen.
struct GerberWriter {
    private var apertures: [GerberAperture: Int] = [:]
    private var definitions = String()
    private var body = String()
    private var macroCount = 0
    private var mode = 1

    static func decimal(_ value: Double) -> String {
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    private func units(_ value: Double) -> Int { Int((value * 1e6).rounded()) }

    private mutating func code(for aperture: GerberAperture) -> Int {
        if let known = apertures[aperture] { return known }
        let code = apertures.count + 10
        apertures[aperture] = code
        switch aperture {
        case .standard(let name, let values):
            definitions += "%ADD\(code)\(name)," + values.map(Self.decimal).joined(separator: "X") + "*%\n"
        case .macro(let primitives):
            macroCount += 1
            definitions += "%AMPNL\(macroCount)*\n"
            definitions += primitives.map { $0.map(Self.decimal).joined(separator: ",") + "*" }.joined(separator: "\n")
            definitions += "%\n%ADD\(code)PNL\(macroCount)*%\n"
        }
        return code
    }

    private mutating func interpolate(_ value: Int) {
        if mode != value { body += "G0\(value)*\n"; mode = value }
    }

    mutating func append(_ layer: GerberLayer, offset: RoutePoint) {
        body += "%LPD*%\n"
        var transformed = false
        var current = RoutePoint(x: 0, y: 0)
        func at(_ p: RoutePoint) -> String { "X\(units(p.x + offset.x))Y\(units(p.y + offset.y))" }
        for operation in layer.operations {
            switch operation {
            case .select(let index): body += "D\(code(for: layer.apertures[index]))*\n"
            case .move(let p): body += at(p) + "D02*\n"; current = p
            case .line(let p): interpolate(1); body += at(p) + "D01*\n"; current = p
            case .arc(let p, let center, let clockwise):
                interpolate(clockwise ? 2 : 3)
                body += at(p) + "I\(units(center.x - current.x))J\(units(center.y - current.y))D01*\n"
                current = p
            case .flash(let p): body += at(p) + "D03*\n"; current = p
            case .region(let begin): body += begin ? "G36*\n" : "G37*\n"
            case .polarity(let dark): body += dark ? "%LPD*%\n" : "%LPC*%\n"
            case .transform(let command): body += "%\(command)*%\n"; transformed = true
            case .stepRepeat(let x, let y, let dx, let dy):
                body += x == 1 && y == 1 ? "%SR*%\n" : "%SRX\(x)Y\(y)I\(Self.decimal(dx))J\(Self.decimal(dy))*%\n"
            }
        }
        if transformed { body += "%LMN*%\n%LR0*%\n%LS1*%\n" }
    }

    func file(function: String, polarity: String) -> Data {
        var text = "G04 SwiftPCBPanelizer*\n"
        text += "G04 #@! TF.GenerationSoftware,SwiftPCBPanelizer*\nG04 #@! TF.Part,Array*\n"
        text += "G04 #@! TF.FileFunction,\(function)*\nG04 #@! TF.FilePolarity,\(polarity)*\n"
        text += "%FSLAX46Y46*%\n%MOMM*%\nG75*\nG01*\n"
        return Data((text + definitions + body + "M02*\n").utf8)
    }
}

// MARK: - Excellon

enum DrillPlating { case plated, nonPlated, mixed }

struct DrillFeature {
    let diameter: Double
    let start: RoutePoint
    /// EN: Slot end, or nil for a round hole. JA: 長穴の終点。丸穴ならnil。DE: Langlochende, bei Rundlöchern nil.
    let end: RoutePoint?
}

struct DrillLayer {
    var features: [DrillFeature] = []
    var plating: DrillPlating?
    /// EN: False when digits had to be assumed. JA: 桁数を推定した場合はfalse。DE: False bei angenommenen Stellen.
    var hasExplicitFormat = true
}

struct ExcellonFormat: Equatable {
    var whole: Int
    var fraction: Int
    var leadingIncluded: Bool
}

enum ExcellonParser {
    static func looksLikeDrill(_ data: Data) -> Bool {
        let text = String(decoding: data.prefix(65_536), as: UTF8.self)
        return text.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "M48" }
    }

    private static func unsupported(_ line: String) -> RoutingError {
        .invalid(TextConstants.Gerber.unsupportedCommand(String(line.prefix(40))))
    }

    static func parse(_ data: Data, assuming override: ExcellonFormat? = nil) throws -> DrillLayer {
        try PanelValidation.document(data, field: "Excellon")
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.filter { !$0.isEmpty }
        var result = DrillLayer()
        let units = Set(lines.compactMap { line -> Double? in
            if line.hasPrefix("METRIC") || line == "M71" { return 1 }
            if line.hasPrefix("INCH") || line == "M72" { return 25.4 }
            return nil
        })
        guard units.count == 1, let unit = units.first else {
            throw RoutingError.invalid(TextConstants.Gerber.missingUnits())
        }
        var format = ExcellonFormat(whole: unit == 1 ? 3 : 2, fraction: unit == 1 ? 3 : 4, leadingIncluded: false)
        var hasDigits = false, hasZeros = false, usedDigits = false
        func digits(after marker: String, in line: String) -> (Int, Int)? {
            guard let range = line.range(of: marker) else { return nil }
            let parts = line[range.upperBound...].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let whole = Int(parts[0]), let fraction = Int(parts[1].prefix { $0.isNumber })
            else { return nil }
            return (whole, fraction)
        }
        var tools: [Int: Double] = [:]
        var tool: Double?
        var position = RoutePoint(x: 0, y: 0)
        var isHeader = lines.contains("M48"), isRouting = false, isDown = false

        func number(_ text: Substring) throws -> Double {
            if text.contains(".") {
                guard let value = Double(text), value.isFinite else { throw unsupported(String(text)) }
                return value * unit
            }
            usedDigits = true
            let digits = text.drop { $0 == "+" || $0 == "-" }
            guard let value = Double(digits), value.isFinite else { throw unsupported(String(text)) }
            let used = override ?? format
            let fraction = used.leadingIncluded ? digits.count - used.whole : used.fraction
            return (text.hasPrefix("-") ? -1 : 1) * value / pow(10, Double(fraction)) * unit
        }
        /// EN: Parse only X/Y words. JA: XとYだけを解釈する。DE: Nur X-/Y-Wörter auswerten.
        func point(_ text: Substring, from origin: RoutePoint) throws -> RoutePoint {
            var rest = text, target = origin
            while let axis = rest.popFirst() {
                let value = rest.prefix { $0.isNumber || "+-.".contains($0) }
                rest = rest.dropFirst(value.count)
                switch axis {
                case "X": target.x = try number(value)
                case "Y": target.y = try number(value)
                default: throw unsupported(String(text))
                }
            }
            try PanelRouting.validatePoints([target])
            return target
        }
        func add(_ start: RoutePoint, _ end: RoutePoint?) throws {
            guard let tool else { throw RoutingError.invalid(TextConstants.Gerber.undefinedTool()) }
            guard result.features.count < PanelLimits.maxGeneratedHoles else {
                throw RoutingError.invalid(TextConstants.Gerber.tooComplex())
            }
            result.features.append(DrillFeature(diameter: tool, start: start, end: end))
        }

        for line in lines {
            if line.hasPrefix(";") {
                if let size = digits(after: "FILE_FORMAT=", in: line) ?? digits(after: "FORMAT={", in: line) {
                    (format.whole, format.fraction) = size
                    hasDigits = true
                }
                if line.contains("SUPPRESS LEADING") { format.leadingIncluded = false; hasZeros = true }
                if line.contains("SUPPRESS TRAILING") { format.leadingIncluded = true; hasZeros = true }
                if line.contains("BLIND") || line.contains("BURIED") { throw unsupported(line) }
                if line.contains("NON_PLATED") || line.contains("NONPLATED") {
                    result.plating = .nonPlated
                } else if line.contains("MIXEDPLATING") {
                    result.plating = .mixed
                } else if line.contains("TYPE=PLATED") || line.contains("FILEFUNCTION,PLATED") {
                    // EN: Both comments in one file mean mixed. JA: 両方の記載があれば混在。DE: Beides bedeutet gemischt.
                    result.plating = result.plating == .nonPlated ? .mixed : .plated
                }
                continue
            }
            if line == "M30" || line == "M00" { break }
            if line == "M48" { isHeader = true; continue }
            if line == "%" || line == "M95" { isHeader = false; continue }
            if line.hasPrefix("METRIC") || line.hasPrefix("INCH") {
                for part in line.split(separator: ",").dropFirst() {
                    if part == "LZ" || part == "TZ" {
                        // EN: The keyword names the zeros that are kept. JA: 指定名は「残す側」のゼロを表す。
                        // DE: Das Schlüsselwort bezeichnet die beibehaltenen Nullen.
                        format.leadingIncluded = part == "LZ"
                        hasZeros = true
                    } else {
                        let sides = part.split(separator: ".", omittingEmptySubsequences: false)
                        guard sides.count == 2, part.allSatisfy({ $0 == "0" || $0 == "." }) else {
                            throw unsupported(line)
                        }
                        (format.whole, format.fraction) = (sides[0].count, sides[1].count)
                        hasDigits = true
                    }
                }
                continue
            }
            if line.hasPrefix("T"), let code = Int(line.dropFirst().prefix { $0.isNumber }) {
                let rest = line.dropFirst(1 + line.dropFirst().prefix { $0.isNumber }.count)
                if let start = rest.firstIndex(of: "C") {
                    guard let size = Double(rest[rest.index(after: start)...].prefix { $0.isNumber || $0 == "." }),
                        size.isFinite, size > 0
                    else { throw unsupported(line) }
                    tools[code] = size * unit
                }
                if !isHeader {
                    guard code == 0 || tools[code] != nil else {
                        throw RoutingError.invalid(TextConstants.Gerber.undefinedTool())
                    }
                    tool = tools[code]
                }
                continue
            }
            if isHeader {
                if line.hasPrefix("ICI,ON") { throw unsupported(line) }
                continue
            }
            if ["G90", "M71", "M72", "G40", "M08", "M09", "M06", "M47"].contains(line) || line.hasPrefix("FMAT") {
                continue
            }
            if line == "G05" || line == "G81" { isRouting = false; isDown = false; continue }
            if line == "M15" { isDown = true; continue }
            if line == "M16" || line == "M17" { isDown = false; continue }
            if let marker = line.range(of: "G85") {
                let start = try point(line[..<marker.lowerBound], from: position)
                position = try point(line[marker.upperBound...], from: start)
                try add(start, position)
                continue
            }
            if line.hasPrefix("G00") {
                position = try point(line.dropFirst(3), from: position)
                isRouting = true
                continue
            }
            if line.hasPrefix("G01") {
                let target = try point(line.dropFirst(3), from: position)
                if isDown { try add(position, target) }
                position = target
                continue
            }
            if line.hasPrefix("R"), let count = Int(line.dropFirst().prefix { $0.isNumber }) {
                let step = try point(
                    line.dropFirst(1 + line.dropFirst().prefix { $0.isNumber }.count), from: RoutePoint(x: 0, y: 0))
                guard count <= PanelLimits.maxGeneratedHoles else {
                    throw RoutingError.invalid(TextConstants.Gerber.tooComplex())
                }
                for _ in 0..<count { position = position + step; try add(position, nil) }
                continue
            }
            guard line.hasPrefix("X") || line.hasPrefix("Y") else { throw unsupported(line) }
            let target = try point(line[...], from: position)
            if isRouting {
                if isDown { try add(position, target) }
            } else {
                try add(target, nil)
            }
            position = target
        }
        result.hasExplicitFormat = !usedDigits || (hasDigits && hasZeros)
        return result
    }

    /// EN: Write metric coordinates with decimal points, so zero suppression cannot be misread.
    /// JA: 小数点付きのmm座標で書き、ゼロ省略の読み違いを防ぐ。
    /// DE: Metrische Koordinaten mit Dezimalpunkt schreiben, damit Nullunterdrückung nicht falsch gelesen wird.
    static func write(_ features: [DrillFeature], function: String) -> Data {
        func key(_ value: Double) -> Int { Int((value * 1e4).rounded()) }
        func text(_ value: Double) -> String {
            let rounded = String(format: "%.4f", value)
            return rounded == "-0.0000" ? "0.0000" : rounded
        }
        func at(_ p: RoutePoint) -> String { "X\(text(p.x))Y\(text(p.y))" }
        let groups = Dictionary(grouping: features) { key($0.diameter) }.sorted { $0.key < $1.key }
        var result = "M48\n; SwiftPCBPanelizer\n; #@! TF.FileFunction,\(function)\n"
        result += "; FORMAT={-:-/ absolute / metric / decimal}\nFMAT,2\nMETRIC\n"
        for (index, group) in groups.enumerated() {
            result += "T\(index + 1)C" + String(format: "%.4f", Double(group.key) / 1e4) + "\n"
        }
        result += "%\nG90\nG05\n"
        for (index, group) in groups.enumerated() {
            result += "T\(index + 1)\n"
            for feature in group.value {
                result += at(feature.start) + (feature.end.map { "G85" + at($0) } ?? "") + "\n"
            }
        }
        return Data((result + "M30\n").utf8)
    }
}
