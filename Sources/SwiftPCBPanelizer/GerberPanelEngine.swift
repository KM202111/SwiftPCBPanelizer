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

// EN: File-format tokens stay in this file; user-facing text is in TextConstants.Gerber.
// JA: ファイル形式の識別子はこのファイルに置き、画面に出す文はTextConstants.Gerberに置く。
// DE: Dateiformatkennungen stehen in dieser Datei, sichtbare Texte in TextConstants.Gerber.

enum GerberLayerRole: Hashable {
    case copperTop
    /// EN: Inner copper counted from the top, starting at 1. JA: 表面側から数えた内層（1始まり）。
    /// DE: Von oben gezählte Innenlage, beginnend bei 1.
    case copperInner(Int)
    case copperBottom
    case maskTop, maskBottom, pasteTop, pasteBottom, silkTop, silkBottom
    case outline
    case drillPlated, drillNonPlated, drillMixed
    case ignored

    var isDrill: Bool { [.drillPlated, .drillNonPlated, .drillMixed].contains(self) }
    var isCopper: Bool {
        if case .copperInner = self { return true }
        return self == .copperTop || self == .copperBottom
    }

    static func choices(innerCount: Int) -> [GerberLayerRole] {
        [.copperTop] + (1...max(4, innerCount + 1)).map { .copperInner($0) } + [
            .copperBottom, .maskTop, .maskBottom, .pasteTop, .pasteBottom, .silkTop, .silkBottom, .outline, .ignored,
        ]
    }
    static let drillChoices: [GerberLayerRole] = [.drillPlated, .drillNonPlated, .drillMixed, .ignored]

    var title: String {
        typealias Text = TextConstants.Gerber
        switch self {
        case .copperTop: return Text.copperTop()
        case .copperInner(let index): return Text.copperInner(index)
        case .copperBottom: return Text.copperBottom()
        case .maskTop: return Text.maskTop()
        case .maskBottom: return Text.maskBottom()
        case .pasteTop: return Text.pasteTop()
        case .pasteBottom: return Text.pasteBottom()
        case .silkTop: return Text.silkTop()
        case .silkBottom: return Text.silkBottom()
        case .outline: return Text.outline()
        case .drillPlated: return Text.drillPlated()
        case .drillNonPlated: return Text.drillNonPlated()
        case .drillMixed: return Text.drillMixed()
        case .ignored: return Text.ignored()
        }
    }

    /// EN: Classify from X2 metadata first, then well-known extensions and file names; nil if unknown.
    /// JA: まずX2の情報、次によく使われる拡張子とファイル名で判別する。不明ならnil。
    /// DE: Zuerst X2-Metadaten, dann verbreitete Endungen und Dateinamen auswerten; unbekannt ergibt nil.
    static func detect(name: String, fileFunction: String?) -> GerberLayerRole? {
        if let fields = fileFunction?.lowercased().split(separator: ",").map(String.init), let kind = fields.first {
            let isTop = fields.contains("top"), isBottom = fields.contains("bot")
            switch kind {
            case "copper":
                if isTop { return .copperTop }
                if isBottom { return .copperBottom }
                if fields.count > 1, let layer = Int(fields[1].dropFirst()), layer > 1 { return .copperInner(layer - 1) }
            case "soldermask": return isBottom ? .maskBottom : .maskTop
            case "paste": return isBottom ? .pasteBottom : .pasteTop
            case "legend": return isBottom ? .silkBottom : .silkTop
            case "profile": return .outline
            default: return .ignored
            }
        }
        let lower = (name as NSString).lastPathComponent.lowercased()
        let suffix = (lower as NSString).pathExtension
        switch suffix {
        case "gtl", "cmp": return .copperTop
        case "gbl", "sol": return .copperBottom
        case "gts", "stc": return .maskTop
        case "gbs", "sts": return .maskBottom
        case "gtp", "crc": return .pasteTop
        case "gbp", "crs": return .pasteBottom
        case "gto", "plc": return .silkTop
        case "gbo", "pls": return .silkBottom
        case "gko", "gm1", "gml", "oln": return .outline
        default: break
        }
        // EN: G1/GP1/IN1 count inner layers; G2L counts all copper layers.
        // JA: G1・GP1・IN1は内層の番号、G2Lは全銅箔層の番号。
        // DE: G1/GP1/IN1 zählen Innenlagen, G2L zählt alle Kupferlagen.
        for prefix in ["gp", "in", "g"] where suffix.hasPrefix(prefix) {
            let rest = suffix.dropFirst(prefix.count)
            if let index = Int(rest), index > 0 { return .copperInner(index) }
            if prefix == "g", rest.hasSuffix("l"), let layer = Int(rest.dropLast()), layer > 1 {
                return .copperInner(layer - 1)
            }
        }
        let stem = (lower as NSString).deletingPathExtension
        func has(_ words: String...) -> Bool { words.contains { stem.contains($0) } }
        if has("edge_cuts", "edge.cuts", "profile", "outline", "boardoutline") { return .outline }
        let isTop = has("top", "f_", "f."), isBottom = has("bottom", "b_", "b.", "_bot", "-bot")
        guard isTop || isBottom || has("inner", "in1", "in2", "in3", "in4", "in5", "in6") else { return nil }
        if has("mask") { return isBottom ? .maskBottom : .maskTop }
        if has("paste") { return isBottom ? .pasteBottom : .pasteTop }
        if has("silk", "legend") { return isBottom ? .silkBottom : .silkTop }
        if has("inner"), let marker = stem.range(of: "_l"), let layer = Int(stem[marker.upperBound...].prefix { $0.isNumber }),
            layer > 1
        {
            return .copperInner(layer - 1)
        }
        for index in (1...30).reversed() where has("in\(index)_cu", "in\(index).cu") { return .copperInner(index) }
        if has("copper", "_cu", ".cu") { return isBottom ? .copperBottom : .copperTop }
        return nil
    }
}

struct GerberFile: Identifiable {
    enum Content {
        case gerber(GerberLayer)
        case drill(DrillLayer)
        case unreadable(String)
    }
    let id: Int
    let name: String
    var role: GerberLayerRole
    let content: Content

    var isDrill: Bool { if case .drill = content { return true }; return false }
    var isUnreadable: Bool { if case .unreadable = content { return true }; return false }
    var layer: GerberLayer? { if case .gerber(let layer) = content { return layer }; return nil }
    var drill: DrillLayer? { if case .drill(let drill) = content { return drill }; return nil }
}

/// EN: One board: every fabrication file with its role, the outline derived from them, and points to check.
/// JA: 1枚の基板。全製造ファイルと役割、そこから求めた外形、確認が必要な点を保持する。
/// DE: Eine Platine: alle Fertigungsdateien mit Rolle, die daraus abgeleitete Kontur und Prüfhinweise.
struct GerberBoard {
    let name: String
    private(set) var files: [GerberFile]
    private(set) var shape: PanelBoardShape
    private(set) var warnings: [String] = []
    private var guessedOutline = false

    var copperRoles: Set<GerberLayerRole> { Set(files.map(\.role).filter(\.isCopper)) }

    func layers(_ role: GerberLayerRole) -> [GerberLayer] { files.filter { $0.role == role }.compactMap(\.layer) }
    func drills(_ role: GerberLayerRole) -> [DrillFeature] {
        files.filter { $0.role == role }.compactMap(\.drill).flatMap(\.features)
    }

    init(name: String, entries: [ZipEntry]) throws {
        self.name = name
        var found: [GerberFile] = [], implicitDrills: [Int: Data] = [:]
        for entry in entries.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            let base = (entry.name as NSString).lastPathComponent
            guard !entry.name.contains("__MACOSX"), !base.hasPrefix("."), !entry.data.isEmpty else { continue }
            let id = found.count
            if GerberParser.looksLikeGerber(entry.data) {
                do {
                    let layer = try GerberParser.parse(entry.data)
                    // EN: Gerber-format drill files are not converted. JA: ガーバー形式のドリルは変換しない。
                    // DE: Bohrdateien im Gerber-Format werden nicht umgewandelt.
                    let function = layer.fileFunction?.lowercased() ?? ""
                    if ["plated", "nonplated", "mixedplating"].contains(where: { function.hasPrefix($0 + ",") }) {
                        throw RoutingError.invalid(TextConstants.Gerber.gerberDrill(base))
                    }
                    let role = GerberLayerRole.detect(name: base, fileFunction: layer.fileFunction) ?? .ignored
                    found.append(GerberFile(id: id, name: base, role: role, content: .gerber(layer)))
                } catch let error as RoutingError {
                    // EN: A known layer must not disappear silently. JA: 必要なレイヤーを黙って落とさない。
                    // DE: Eine bekannte Lage darf nicht stillschweigend entfallen.
                    let role = GerberLayerRole.detect(name: base, fileFunction: nil)
                    guard role == nil || role == .ignored else {
                        throw RoutingError.invalid(TextConstants.Gerber.fileFailure(base, error.localizedDescription))
                    }
                    found.append(
                        GerberFile(id: id, name: base, role: .ignored, content: .unreadable(error.localizedDescription)))
                }
            } else if ExcellonParser.looksLikeDrill(entry.data) {
                do {
                    let drill = try ExcellonParser.parse(entry.data)
                    let lower = base.lowercased()
                    let role: GerberLayerRole
                    switch drill.plating {
                    case .plated: role = .drillPlated
                    case .nonPlated: role = .drillNonPlated
                    case .mixed: role = .drillMixed
                    case nil:
                        role =
                            lower.contains("npth") || lower.contains("nonplated") || lower.contains("non-plated")
                            ? .drillNonPlated : lower.contains("pth") ? .drillPlated : .drillMixed
                    }
                    if !drill.hasExplicitFormat { implicitDrills[id] = entry.data }
                    found.append(GerberFile(id: id, name: base, role: role, content: .drill(drill)))
                } catch {
                    throw RoutingError.invalid(TextConstants.Gerber.fileFailure(base, error.localizedDescription))
                }
            }
        }
        guard found.contains(where: { $0.layer != nil }) else {
            throw RoutingError.invalid(TextConstants.Gerber.noGerberFiles())
        }
        // EN: Renumber inner layers consecutively and let the first file win when a role is claimed twice.
        // JA: 内層を連番に直し、同じ役割のファイルが重なったら最初のファイルを使う。
        // DE: Innenlagen fortlaufend nummerieren; bei doppelter Rolle gilt die erste Datei.
        let inner = Set(found.compactMap { file -> Int? in
            if case .copperInner(let index) = file.role { return index }; return nil
        }).sorted()
        var used = Set<GerberLayerRole>()
        for index in found.indices {
            if case .copperInner(let number) = found[index].role {
                found[index].role = .copperInner(inner.firstIndex(of: number)! + 1)
            }
            if !found[index].role.isDrill && !used.insert(found[index].role).inserted { found[index].role = .ignored }
        }
        // EN: Without a recognizable outline, take the unassigned file enclosing the largest area.
        // JA: 外形と分かるファイルがなければ、未割り当てのファイルのうち最も広い範囲を囲むものを使う。
        // DE: Ohne erkennbare Kontur die nicht zugeordnete Datei mit der größten umschlossenen Fläche verwenden.
        func area(_ shape: PanelBoardShape) -> Double {
            (shape.bounds.maxX - shape.bounds.minX) * (shape.bounds.maxY - shape.bounds.minY)
        }
        var outline: PanelBoardShape?
        if let file = found.first(where: { $0.role == .outline }), let layer = file.layer {
            do {
                outline = try Self.outline(layer)
            } catch let error as RoutingError {
                throw RoutingError.invalid(TextConstants.Gerber.fileFailure(file.name, error.localizedDescription))
            }
        } else {
            let candidates = found.indices.filter { found[$0].role == .ignored }.compactMap { index in
                found[index].layer.flatMap { try? Self.outline($0) }.map { (index, $0) }
            }
            if let best = candidates.max(by: { area($0.1) < area($1.1) }) {
                found[best.0].role = .outline
                outline = best.1
                guessedOutline = true
            }
        }
        guard let outline else { throw RoutingError.invalid(TextConstants.Gerber.noOutline()) }
        files = found
        shape = outline
        for (id, data) in implicitDrills {
            files[id] = GerberFile(
                id: id, name: files[id].name, role: files[id].role, content: .drill(bestDrill(data, files[id].drill!)))
        }
        updateWarnings()
    }

    /// EN: Assign a role; another file holding the same non-drill role becomes unused.
    /// JA: 役割を割り当てる。同じ役割（ドリル以外）を持つ別のファイルは「使わない」になる。
    /// DE: Eine Rolle zuweisen; eine andere Datei mit derselben Rolle (außer Bohrungen) wird nicht mehr verwendet.
    func assigning(_ role: GerberLayerRole, to id: Int) throws -> GerberBoard {
        var result = self
        guard result.files.indices.contains(id) else { return self }
        if !role.isDrill && role != .ignored {
            for index in result.files.indices where result.files[index].role == role { result.files[index].role = .ignored }
        }
        result.files[id].role = role
        guard let layer = result.layers(.outline).first else {
            throw RoutingError.invalid(TextConstants.Gerber.noOutline())
        }
        result.shape = try Self.outline(layer)
        result.guessedOutline = false
        result.updateWarnings()
        return result
    }

    // MARK: Outline

    /// EN: Build closed contours from drawn centerlines and regions. Repeated segments are removed. Only
    ///     loose ends within 0.01 mm are joined, so distinct corners that nearly touch stay separate.
    /// JA: 線の中心と塗り領域から閉じた輪郭を作り、重複線を除く。つながっていない端点だけを0.01 mm以内でつなぎ、
    ///     ごく近い別々の角は結合しない。
    /// DE: Geschlossene Konturen aus Mittellinien und Flächen bilden und doppelte Segmente entfernen. Nur lose Enden
    ///     innerhalb von 0,01 mm verbinden, damit beinahe berührende Ecken getrennt bleiben.
    static func outline(_ layer: GerberLayer) throws -> PanelBoardShape {
        var straight: [RouteSegment] = [], curved: [RouteSegment] = []
        var current = RoutePoint(x: 0, y: 0)
        for operation in layer.operations {
            switch operation {
            case .move(let p), .flash(let p): current = p
            case .line(let p):
                straight.append(RouteSegment(a: current, b: p)); current = p
            case .arc(let p, let center, let clockwise):
                let sweep = GerberParser.sweep(center: center, start: current, end: p, clockwise: clockwise)
                var points = try PanelRouting.arc(center: center, start: current, sweep: sweep)
                points[points.count - 1] = p
                curved += zip(points, points.dropFirst()).map { RouteSegment(a: $0, b: $1) }
                current = p
            case .stepRepeat(let x, let y, _, _) where x * y > 1:
                throw RoutingError.invalid(TextConstants.Gerber.unsupportedCommand("SR"))
            default: break
            }
        }
        guard straight.count + curved.count <= PanelLimits.maxArcSegments else {
            throw RoutingError.invalid(TextConstants.Gerber.tooComplex())
        }
        let tolerance = 0.0002
        struct Cell: Hashable { let x: Int; let y: Int }
        var cells: [Cell: [Int]] = [:], nodes: [RoutePoint] = []
        func node(_ p: RoutePoint) -> Int {
            let x = Int((p.x / tolerance).rounded(.down)), y = Int((p.y / tolerance).rounded(.down))
            for dx in -1...1 {
                for dy in -1...1 {
                    if let hit = cells[Cell(x: x + dx, y: y + dy)]?.first(where: { (nodes[$0] - p).length <= tolerance }) {
                        return hit
                    }
                }
            }
            nodes.append(p)
            cells[Cell(x: x, y: y), default: []].append(nodes.count - 1)
            return nodes.count - 1
        }
        struct Edge: Hashable { let a: Int; let b: Int }
        var seen = Set<Edge>()
        func clean(_ segments: [RouteSegment]) -> [Edge] {
            segments.compactMap { segment in
                let a = node(segment.a), b = node(segment.b)
                guard a != b, seen.insert(Edge(a: min(a, b), b: max(a, b))).inserted else { return nil }
                return Edge(a: a, b: b)
            }
        }
        let lineEdges = clean(straight), arcEdges = clean(curved)
        var degree: [Int: Int] = [:]
        for edge in lineEdges + arcEdges { degree[edge.a, default: 0] += 1; degree[edge.b, default: 0] += 1 }
        var loose = degree.filter { $0.value % 2 == 1 }.keys.sorted()
        while let end = loose.popLast() {
            guard let index = loose.indices.min(by: {
                (nodes[loose[$0]] - nodes[end]).length < (nodes[loose[$1]] - nodes[end]).length
            }), (nodes[loose[index]] - nodes[end]).length <= PanelLimits.boundsToleranceMM else { continue }
            nodes[end] = nodes[loose.remove(at: index)]
        }
        func segments(_ edges: [Edge]) -> [RouteSegment] {
            edges.map { RouteSegment(a: nodes[$0.a], b: nodes[$0.b]) }.filter { ($0.b - $0.a).length > 1e-7 }
        }
        let lines = segments(lineEdges), arcs = segments(arcEdges)
        let contours = try PanelRouting.closedLoops(lines + arcs)
        let points = contours.flatMap { $0 }
        let bounds = RouteRect(
            minX: points.map(\.x).min()!, minY: points.map(\.y).min()!, maxX: points.map(\.x).max()!,
            maxY: points.map(\.y).max()!)
        let shape = PanelBoardShape(bounds: bounds, contours: contours, straightEdges: lines)
        try PanelValidation.shape(shape, field: "Gerber outline")
        return shape
    }

    // MARK: Checks

    private static func key(_ p: RoutePoint) -> Int64 {
        Int64((p.x * 20).rounded()) << 32 ^ Int64((p.y * 20).rounded()) & 0xFFFF_FFFF
    }

    /// EN: Share of holes whose center is a flashed copper pad (0.05 mm), or nil without flashed copper.
    /// JA: 銅箔パッドの中心と一致する穴の割合（0.05 mm単位）。フラッシュされた銅箔がなければnil。
    /// DE: Anteil der Bohrungen auf geblitzten Kupferpads (0,05 mm); ohne geblitztes Kupfer nil.
    private func padMatch(_ features: [DrillFeature]) -> Double? {
        let pads = Set(files.filter { $0.role.isCopper }.compactMap(\.layer).flatMap(\.flashes).map(Self.key))
        guard !pads.isEmpty, !features.isEmpty else { return nil }
        let hits = features.filter { feature in
            let end = feature.end ?? feature.start
            let center = RoutePoint(x: (feature.start.x + end.x) / 2, y: (feature.start.y + end.y) / 2)
            return [-0.05, 0, 0.05].contains { dx in
                [-0.05, 0, 0.05].contains { dy in pads.contains(Self.key(RoutePoint(x: center.x + dx, y: center.y + dy))) }
            }
        }
        return Double(hits.count) / Double(features.count)
    }

    private func bestDrill(_ data: Data, _ fallback: DrillLayer) -> DrillLayer {
        var best = fallback, score = padMatch(fallback.features) ?? 0
        for whole in 2...4 {
            for fraction in 2...5 {
                for leading in [false, true] {
                    let format = ExcellonFormat(whole: whole, fraction: fraction, leadingIncluded: leading)
                    guard var candidate = try? ExcellonParser.parse(data, assuming: format),
                        let match = padMatch(candidate.features), match > score + 0.01
                    else { continue }
                    candidate.hasExplicitFormat = false
                    best = candidate; score = match
                }
            }
        }
        return best
    }

    private mutating func updateWarnings() {
        typealias Text = TextConstants.Gerber
        var result: [String] = []
        if guessedOutline, let file = files.first(where: { $0.role == .outline }) {
            result.append(Text.guessedOutline(file.name))
        }
        let roles = Set(files.map(\.role))
        for role in [GerberLayerRole.copperTop, .copperBottom, .maskTop, .maskBottom] where !roles.contains(role) {
            result.append(Text.missingLayer(role.title))
        }
        if !roles.contains(where: \.isDrill) { result.append(Text.missingLayer(Text.drill())) }
        let b = shape.bounds, margin = 0.5
        func isOutside(_ p: RoutePoint) -> Bool {
            p.x < b.minX - margin || p.x > b.maxX + margin || p.y < b.minY - margin || p.y > b.maxY + margin
        }
        for file in files where file.role != .ignored {
            if let drill = file.drill {
                if !drill.hasExplicitFormat { result.append(Text.implicitDrill(file.name)) }
                if drill.features.contains(where: { isOutside($0.start) || isOutside($0.end ?? $0.start) }) {
                    result.append(Text.drillOutside(file.name))
                } else if file.role == .drillPlated, let match = padMatch(drill.features), match < 0.5 {
                    result.append(Text.drillMisaligned(file.name))
                }
            } else if file.role != .outline, let extent = file.layer?.bounds,
                isOutside(RoutePoint(x: extent.minX, y: extent.minY))
                    || isOutside(RoutePoint(x: extent.maxX, y: extent.maxY))
            {
                result.append(Text.drawingOutside(file.name))
            }
        }
        for file in files where file.role == .ignored { result.append(Text.unusedFile(file.name)) }
        warnings = result
    }
}

/// EN: Files that form one board: a ZIP, a folder, or loose files from the same folder.
/// JA: 1枚の基板を構成するファイル。ZIP・フォルダ・同じフォルダ内の個別ファイルのいずれか。
/// DE: Dateien einer Platine: ZIP, Ordner oder Einzeldateien aus demselben Ordner.
struct GerberInput {
    let url: URL
    private let files: [URL]

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    static func groups(_ urls: [URL]) -> [GerberInput] {
        var result: [GerberInput] = [], loose: [URL: Int] = [:]
        for url in urls {
            if isDirectory(url) || url.pathExtension.lowercased() == TextConstants.Gerber.tokenZip {
                result.append(GerberInput(url: url, files: []))
            } else {
                let folder = url.deletingLastPathComponent().standardizedFileURL
                if let index = loose[folder] {
                    result[index] = GerberInput(url: result[index].url, files: result[index].files + [url])
                } else {
                    loose[folder] = result.count
                    result.append(GerberInput(url: url, files: [url]))
                }
            }
        }
        return result
    }

    func load() throws -> GerberBoard {
        let accessed = ([url] + files).filter { $0.startAccessingSecurityScopedResource() }
        defer { accessed.forEach { $0.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        if files.isEmpty && !Self.isDirectory(url) {
            return try GerberPanelEngine.board(zip: Data(contentsOf: url), name: name)
        }
        var paths = files
        if paths.isEmpty {
            // EN: Do not descend into subfolders, which often hold other boards or revisions.
            // JA: 別の基板や旧版が入っていることが多いため、下位フォルダは読まない。
            // DE: Unterordner nicht lesen, da sie oft andere Platinen oder Revisionen enthalten.
            paths = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: .skipsHiddenFiles
            ).filter { !Self.isDirectory($0) }
        }
        var total = 0
        let entries = try paths.compactMap { path -> ZipEntry? in
            let size = try path.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            // EN: Skip empty and oversized unrelated files. JA: 空や巨大な無関係のファイルは読まない。
            // DE: Leere und übergroße fremde Dateien überspringen.
            guard size > 0, total + size <= PanelLimits.maxDocumentBytes else { return nil }
            total += size
            return ZipEntry(name: path.lastPathComponent, data: try Data(contentsOf: path))
        }
        return try GerberBoard(name: name, entries: entries)
    }
}

struct GerberPanel {
    let entries: [ZipEntry]
    let summary: PanelSummary
}

enum GerberPanelEngine {
    /// EN: Read a ZIP or loose files as one board. JA: ZIPまたは個別ファイルを1枚の基板として読み込む。
    /// DE: Eine ZIP-Datei oder Einzeldateien als eine Platine lesen.
    static func board(zip data: Data, name: String) throws -> GerberBoard {
        try GerberBoard(name: name, entries: ZipArchive.read(data))
    }

    /// EN: Place boards, merge each layer and drill class, and generate the machined outline. Coordinates are shifted so
    ///     the panel's lower-left corner is (0, 0).
    /// JA: 基板を配置し、レイヤーとドリルの種類ごとにまとめ、加工外形を作る。パネル左下が(0, 0)になるよう移動する。
    /// DE: Platinen platzieren, Lagen und Bohrarten zusammenführen und die Fräskontur erzeugen. Die linke untere Ecke
    ///     des Panels liegt bei (0, 0).
    static func compose(boards: [GerberBoard], options source: PanelOptions, name: String) throws -> GerberPanel {
        typealias Text = TextConstants.Gerber
        guard let first = boards.first, boards.count <= PanelLimits.maxBoardPositions else {
            throw RoutingError.invalid(Text.noGerberFiles())
        }
        let masks: Set<GerberLayerRole> = [.maskTop, .maskBottom]
        for board in boards {
            guard board.copperRoles == first.copperRoles else {
                throw RoutingError.invalid(Text.copperMismatch(first.name, board.name))
            }
            guard Set(board.files.map(\.role)).intersection(masks) == Set(first.files.map(\.role)).intersection(masks)
            else { throw RoutingError.invalid(Text.maskMismatch(first.name, board.name)) }
        }
        let options = source.forSourceCount(boards.count).machiningOptions
        let shapes = boards.map(\.shape)
        let layout = try PanelCompositionLayout(bounds: shapes.map(\.bounds), options: options)
        // EN: Gerber Y points up while the shared routing treats positive Y as the bottom side.
        // JA: ガーバーのYは上向き。共通の加工処理は正のY側を「下」とみなすため、上下を入れ替える。
        // DE: Bei Gerber zeigt Y nach oben; die gemeinsame Fräslogik behandelt positives Y als Unterseite.
        var routingOptions = options
        routingOptions.tabsTop = options.tabsBottom; routingOptions.tabsBottom = options.tabsTop
        let (routing, guides) = try layout.machining(shapes: shapes, options: routingOptions)
        let panel = layout.panelBounds
        let shift = RoutePoint(x: -panel.minX, y: -panel.minY)
        let width = panel.maxX - panel.minX, height = panel.maxY - panel.minY
        // EN: 4.6 coordinates hold less than 10 m. JA: 4.6形式の座標は10 m未満。DE: 4.6-Koordinaten reichen bis 10 m.
        guard width < 5_000, height < 5_000 else { throw RoutingError.invalid(Text.tooLarge()) }

        var tooling = routing.mouseBites.map {
            DrillFeature(diameter: options.mouseBiteDiameterMM, start: $0 + shift, end: nil)
        }
        if options.addMountingHoles {
            let dx = options.mountingHoleOffsetXMM, dy = options.mountingHoleOffsetYMM
            for (x, y) in [(dx, dy), (width - dx, dy), (dx, height - dy), (width - dx, height - dy)] {
                tooling.append(
                    DrillFeature(diameter: options.mountingHoleDrillMM, start: RoutePoint(x: x, y: y), end: nil))
            }
        }

        let copperCount = first.copperRoles.count
        let innerCount = first.copperRoles.filter { if case .copperInner = $0 { return true }; return false }.count
        var layerFiles: [(role: GerberLayerRole, suffix: String, function: String, polarity: String)] = [
            (.copperTop, ".gtl", "Copper,L1,Top", "Positive")
        ]
        for index in 0..<innerCount {
            layerFiles.append((.copperInner(index + 1), ".g\(index + 1)", "Copper,L\(index + 2),Inr", "Positive"))
        }
        layerFiles += [
            (.copperBottom, ".gbl", "Copper,L\(max(2, copperCount)),Bot", "Positive"),
            (.maskTop, ".gts", "Soldermask,Top", "Negative"), (.maskBottom, ".gbs", "Soldermask,Bot", "Negative"),
            (.pasteTop, ".gtp", "Paste,Top", "Positive"), (.pasteBottom, ".gbp", "Paste,Bot", "Positive"),
            (.silkTop, ".gto", "Legend,Top", "Positive"), (.silkBottom, ".gbo", "Legend,Bot", "Positive"),
        ]
        var entries: [ZipEntry] = []
        for file in layerFiles {
            let layers = boards.map { $0.layers(file.role) }
            guard layers.contains(where: { !$0.isEmpty }) else { continue }
            var writer = GerberWriter()
            for placement in layout.placements {
                try Task.checkCancellation()
                for layer in layers[placement.sourceIndex] { writer.append(layer, offset: placement.offset + shift) }
            }
            if masks.contains(file.role) && !tooling.isEmpty { writer.append(maskOpenings(tooling), offset: RoutePoint(x: 0, y: 0)) }
            entries.append(
                ZipEntry(name: name + file.suffix, data: writer.file(function: file.function, polarity: file.polarity)))
        }

        func lines(_ paths: [[RoutePoint]], width: Double) -> GerberWriter {
            var layer = GerberLayer(apertures: [.standard("C", [max(0.01, width)])], operations: [.select(0)])
            for path in paths {
                layer.operations.append(.move(path[0]))
                layer.operations += path.dropFirst().map { .line($0) }
            }
            var writer = GerberWriter()
            writer.append(layer, offset: shift)
            return writer
        }
        let loops = try PanelRouting.closedLoops(routing.segments).map { $0 + [$0[0]] }
        entries.append(
            ZipEntry(
                name: name + ".gko",
                data: lines(loops, width: options.dimensionLineWidthMM).file(function: "Profile,NP", polarity: "Positive")))
        if !guides.isEmpty {
            let writer = lines(guides.map { [$0.a, $0.b] }, width: options.vScoreLineWidthMM)
            entries.append(
                options.useVScore
                    ? ZipEntry(name: name + "-VCUT.gbr", data: writer.file(function: "Vcut", polarity: "Positive"))
                    : ZipEntry(
                        name: name + "-GUIDE.gbr",
                        data: writer.file(function: "Other,Separation guides", polarity: "Positive")))
        }

        func placed(_ role: GerberLayerRole) -> [DrillFeature] {
            layout.placements.flatMap { placement -> [DrillFeature] in
                let offset = placement.offset + shift
                return boards[placement.sourceIndex].drills(role).map {
                    DrillFeature(diameter: $0.diameter, start: $0.start + offset, end: $0.end.map { $0 + offset })
                }
            }
        }
        let span = "1,\(max(2, copperCount))"
        for (role, suffix, function, extra) in [
            (GerberLayerRole.drillPlated, "-PTH.drl", "Plated,\(span),PTH", [DrillFeature]()),
            (.drillMixed, ".drl", "MixedPlating,\(span)", []),
            (.drillNonPlated, "-NPTH.drl", "NonPlated,\(span),NPTH", tooling),
        ] {
            let features = placed(role) + extra
            guard features.count <= PanelLimits.maxGeneratedHoles * 2 else {
                throw RoutingError.invalid(Text.tooComplex())
            }
            if features.isEmpty && !boards.contains(where: { $0.files.contains { $0.role == role } }) { continue }
            entries.append(ZipEntry(name: name + suffix, data: ExcellonParser.write(features, function: function)))
        }

        let isSingle = boards.count == 1
        let board = first.shape.bounds, array = layout.arrayBounds
        let summary = PanelSummary(
            boardWidthMM: isSingle ? board.maxX - board.minX : array.maxX - array.minX,
            boardHeightMM: isSingle ? board.maxY - board.minY : array.maxY - array.minY,
            panelWidthMM: width, panelHeightMM: height, columns: options.columns, rows: layout.rowCount,
            dimensionLineWidthMM: options.dimensionLineWidthMM)
        let result = GerberPanel(entries: entries, summary: summary)
        try validate(result, boards: boards, placements: layout.placements, tooling: tooling.count)
        return result
    }

    private static func maskOpenings(_ holes: [DrillFeature]) -> GerberLayer {
        var layer = GerberLayer()
        for (diameter, group) in Dictionary(grouping: holes, by: \.diameter).sorted(by: { $0.key < $1.key }) {
            layer.operations.append(.select(layer.apertures.count))
            layer.apertures.append(.standard("C", [diameter + 0.1]))
            layer.operations += group.map { .flash($0.start) }
        }
        return layer
    }

    /// EN: Reread the generated files: outline size, drawing/flash counts and hole counts must match the inputs.
    /// JA: 生成したファイルを読み直し、外形寸法・描画数・穴数が入力と一致するか確認する。
    /// DE: Erzeugte Dateien erneut lesen; Konturmaße, Zeichenoperationen und Bohrungszahl müssen übereinstimmen.
    private static func validate(
        _ panel: GerberPanel, boards: [GerberBoard], placements: [PanelPlacement], tooling: Int
    ) throws {
        let failure = RoutingError.invalid(TextConstants.Gerber.verificationFailed())
        func drawings(_ layer: GerberLayer) -> Int {
            layer.operations.reduce(0) { count, operation in
                switch operation {
                case .line, .arc, .flash: return count + 1
                default: return count
                }
            }
        }
        var drawn = 0, holes = 0, maskFiles = 0
        for entry in panel.entries {
            if entry.name.hasSuffix(".drl") {
                holes += try ExcellonParser.parse(entry.data).features.count
                continue
            }
            let layer = try GerberParser.parse(entry.data)
            if entry.name.hasSuffix(".gko") {
                let b = try GerberBoard.outline(layer).bounds, e = PanelLimits.boundsToleranceMM
                guard abs(b.minX) <= e, abs(b.minY) <= e, abs(b.maxX - panel.summary.panelWidthMM) <= e,
                    abs(b.maxY - panel.summary.panelHeightMM) <= e
                else { throw failure }
            } else if !entry.name.hasSuffix(".gbr") {
                drawn += drawings(layer)
                if entry.name.hasSuffix(".gts") || entry.name.hasSuffix(".gbs") { maskFiles += 1 }
            }
        }
        let perBoard = boards.map { board -> (Int, Int) in
            let used = board.files.filter { $0.role != .ignored && $0.role != .outline }
            return (
                used.compactMap(\.layer).map(drawings).reduce(0, +), used.compactMap(\.drill).map(\.features.count).reduce(0, +)
            )
        }
        let expected = placements.reduce((0, 0)) {
            ($0.0 + perBoard[$1.sourceIndex].0, $0.1 + perBoard[$1.sourceIndex].1)
        }
        guard drawn == expected.0 + tooling * maskFiles, holes == expected.1 + tooling else { throw failure }
    }
}
