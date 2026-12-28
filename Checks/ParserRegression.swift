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

// EN: Compile alongside the engine, routing and composition sources. Fixtures cover document parsing, output
//     geometry, language selection and failure handling.
// JA: エンジン・加工線・配置処理のソースと一緒にコンパイルする。フィクスチャで文書解析・出力形状・言語選択・エラー処理を確認する。
// DE: Zusammen mit den Engine-, Fräs- und Anordnungsquellen kompilieren. Die Testdaten decken Dokumentparsing,
//     Ausgabegeometrie, Sprachauswahl und Fehlerbehandlung ab.
@main
struct ParserRegression {
    static func main() async throws {
        if CommandLine.arguments.contains("--v-score-only") {
            try verifyVScore()
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--gerber") {
            try exportGerberSample(Array(CommandLine.arguments.dropFirst(index + 1)))
            return
        }
        if CommandLine.arguments.contains("--expect-en") {
            precondition(L10n.text("English", "日本語", "Deutsch") == "English")
        }
        if CommandLine.arguments.contains("--expect-ja") {
            precondition(L10n.text("English", "日本語", "Deutsch") == "日本語")
        }
        if CommandLine.arguments.contains("--expect-de") {
            precondition(L10n.text("English", "日本語", "Deutsch") == "Deutsch")
        }
        try verifyInputValidation()
        try verifyVScore()
        try verifyGerber()
        try verifySafetyFixes()
        try verifyContracts()
        try verifyMultilayerPanels()
        await verifyPreviewCancellation()
        if CommandLine.arguments.contains("--input-validation-only") { return }
        try verifySilkPreservation()
        if CommandLine.arguments.contains("--samples") { try verifySampleExports() }
        let eagle = """
            <?xml version="1.0" encoding="UTF-8"?>
            <eagle version="9.6.2"><drawing>
              <settings><setting alwaysvectorfont="yes"/></settings>
              <grid distance="1"/>
              <board><plain>
                <wire x1="0" y1="0" x2="20" y2="0" width="0" layer="20"/>
                <wire x1="20" y1="0" x2="20" y2="30" width="0" layer="20"/>
                <wire x1="20" y1="30" x2="0" y2="30" width="0" layer="20"/>
                <wire x1="0" y1="30" x2="0" y2="0" width="0" layer="20"/>
              </plain><elements><element name="U1" x="5" y="6"/></elements>
              <signals><signal name="GND"><contactref element="U1" pad="1"/></signal></signals>
              </board></drawing></eagle>
            """
        let (eagleOutput, eagleSummary) = try EaglePanelEngine.panelize(
            data: Data(eagle.utf8), options: legacyLayoutOptions())
        precondition(eagleSummary.boardWidthMM == 20 && eagleSummary.boardHeightMM == 30)
        let document = try XMLDocument(data: eagleOutput)
        let boards = try document.nodes(forXPath: "/eagle/drawing/board")
        let grids = try document.nodes(forXPath: "/eagle/drawing/grid")
        precondition(boards.count == 1 && grids.count == 1)
        let elements = try document.nodes(forXPath: "/eagle/drawing/board/elements/element")
        precondition(elements.count == 4)
        let names = Set(elements.compactMap { ($0 as? XMLElement)?.attribute(forName: "name")?.stringValue })
        for reference in try document.nodes(forXPath: "/eagle/drawing/board/signals/signal/contactref") {
            let target = (reference as! XMLElement).attribute(forName: "element")!.stringValue!
            precondition(names.contains(target))
        }

        let kicad = """
            (kicad_pcb (version 20260206) (generator "pcbnew")
              (footprint "Fixture" (at 12 22)
                (uuid "11111111-1111-4111-8111-111111111111")
                (property "Reference" "U1" (at 0 -2))
                (pad "1" smd rect (at 1 2) (size 1 1) (layers "F.Cu")))
              (gr_rect (start 10 20) (end 30 50) (layer "Edge.Cuts")
                (uuid "22222222-2222-4222-8222-222222222222")))
            """
        let (kiCadOutput, kiCadSummary) = try KiCadPanelEngine.panelize(
            data: Data(kicad.utf8), options: legacyLayoutOptions())
        precondition(kiCadSummary.boardWidthMM == 20 && kiCadSummary.boardHeightMM == 30)
        precondition(kiCadSummary.panelWidthMM == 40 && kiCadSummary.panelHeightMM == 60)
        let outputText = String(decoding: kiCadOutput, as: UTF8.self)
        precondition(
            outputText.components(separatedBy: "(at 1 2)").count - 1 == 4,
            "Pad positions must remain local to their footprints")
        let (_, roundTripSummary) = try KiCadPanelEngine.panelize(
            data: kiCadOutput, options: PanelOptions(columns: 1, rows: 1))
        precondition(roundTripSummary.boardWidthMM == 40 && roundTripSummary.boardHeightMM == 60)
        var routedOptions = legacyLayoutOptions()
        routedOptions.panelCornerRadiusMM = 0
        routedOptions.horizontalFrameMM = 5; routedOptions.verticalFrameMM = 5
        routedOptions.frameGapMM = 2; routedOptions.columnGapMM = 3; routedOptions.rowGapMM = 3
        routedOptions.addTabs = true; routedOptions.tabWidthMM = 2; routedOptions.tabsPerEdge = 1
        let bounds = RouteRect(minX: 0, minY: 0, maxX: 20, maxY: 30)
        let routed = try PanelRouting.make(contours: [bounds.points], bounds: bounds, options: routedOptions)
        let loops = try PanelRouting.closedLoops(routed)
        func solid(_ p: RoutePoint) -> Bool { loops.filter { PanelRouting.pointInside(p, loop: $0) }.count % 2 == 1 }
        precondition(solid(RoutePoint(x: -4, y: 15)), "Frame rail must retain material")
        precondition(solid(RoutePoint(x: -1, y: 15)), "The tab must connect across the frame clearance")
        precondition(!solid(RoutePoint(x: -1, y: 5)), "The frame clearance must be routed away from tabs")
        precondition(solid(RoutePoint(x: 21.5, y: 15)), "Adjacent board tabs must retain material")
        precondition(!solid(RoutePoint(x: 21.5, y: 5)), "Board gaps must be routed away from tabs")
        let area = routed.reduce(0.0) { $0 + ($1.a.x * $1.b.y - $1.b.x * $1.a.y) / 2 }
        precondition(abs(area - 3696) < 0.0001, "Routing must preserve the exact frame, board and tab area")
        let hole = RouteRect(minX: 0.5, minY: 14.5, maxX: 1.5, maxY: 15.5)
        let withHole = try PanelRouting.make(
            contours: [bounds.points, hole.points], bounds: bounds, options: routedOptions)
        let holeLoops = try PanelRouting.closedLoops(withHole)
        precondition(
            holeLoops.filter { PanelRouting.pointInside(RoutePoint(x: 1, y: 15), loop: $0) }.count % 2 == 0,
            "Tabs must not fill board cutouts")
        let (_, routedSummary) = try KiCadPanelEngine.panelize(data: Data(kicad.utf8), options: routedOptions)
        precondition(routedSummary.panelWidthMM == 57 && routedSummary.panelHeightMM == 77)
        let perforated = try PanelRouting.plan(contours: [bounds.points], bounds: bounds, options: routedOptions)
        precondition(
            perforated.mouseBites.count == 72, "Each bridge needs two perforation rows with the configured pitch")
        precondition(perforated.mouseBites.contains(RoutePoint(x: -2, y: 15)))
        precondition(perforated.mouseBites.contains(RoutePoint(x: 0, y: 15)))
        precondition(perforated.mouseBites.contains(RoutePoint(x: 20, y: 15)))
        var unperforated = routedOptions; unperforated.perforateTabs = false
        precondition(tryPlan(bounds: bounds, options: unperforated).mouseBites.isEmpty)
        var roundedOptions = routedOptions; roundedOptions.panelCornerRadiusMM = 2
        let rounded = try PanelRouting.plan(contours: [bounds.points], bounds: bounds, options: roundedOptions)
        let roundedLoops = try PanelRouting.closedLoops(rounded.segments)
        precondition(
            roundedLoops.filter { PanelRouting.pointInside(RoutePoint(x: -6.9, y: -6.9), loop: $0) }.count % 2 == 0)
        precondition(
            roundedLoops.filter { PanelRouting.pointInside(RoutePoint(x: -5, y: -6.9), loop: $0) }.count % 2 == 1)
        let roundedArea = rounded.segments.reduce(0.0) { $0 + ($1.a.x * $1.b.y - $1.b.x * $1.a.y) / 2 }
        precondition(
            abs(roundedArea - (3696 - 4 * (4 - Double.pi))) < 0.1, "R2 corners must remove the expected corner area")
        let (roundedBoard, _) = try KiCadPanelEngine.panelize(data: Data(kicad.utf8), options: roundedOptions)
        let roundedText = String(decoding: roundedBoard, as: UTF8.self)
        precondition(roundedText.components(separatedBy: "np_thru_hole").count - 1 == 72)
        let (eagleWithHoles, _) = try EaglePanelEngine.panelize(data: Data(eagle.utf8), options: roundedOptions)
        let holeXML = try XMLDocument(data: eagleWithHoles)
        let biteHoles = try holeXML.nodes(forXPath: "/eagle/drawing/board/plain/hole[@drill='0.5']")
        precondition(biteHoles.count == 72)
        print("PASS: mouse-bite positions, NPTH/XML drill outputs and R2 corner geometry")
        print("PASS: routing topology, frame/board clearance, bridge material, dimensions and area")
        print(
            "PASS: EAGLE XML siblings, component references, KiCad root, layout, local coordinates and output re-reading"
        )
    }

    /// EN: `--gerber <zip> <output.zip> [vscore]`: panelize a real board 2 x 2 for an external Gerber viewer.
    /// JA: 実際の基板を2×2で面付けし、外部のガーバービューアで確認できるようにする。
    /// DE: Eine echte Platine 2 x 2 anordnen, um sie in einem externen Gerber-Viewer zu prüfen.
    static func exportGerberSample(_ arguments: [String]) throws {
        let input = URL(fileURLWithPath: arguments[0])
        let board = try GerberInput.groups([input])[0].load()
        for file in board.files { print(file.name, "->", file.role) }
        board.warnings.forEach { print("WARNING:", $0) }
        var options = PanelOptions()
        options.useVScore = arguments.contains("vscore")
        let panel = try GerberPanelEngine.compose(boards: [board], options: options, name: "panel")
        try ZipArchive.write(panel.entries).write(to: URL(fileURLWithPath: arguments[1]))
        print("PASS: Gerber sample panel", panel.summary.panelWidthMM, "x", panel.summary.panelHeightMM, "mm")
    }

    static func verifyGerber() throws {
        // EN: Non-autoclosure variant for throwing expressions. JA: throwする式を渡せる確認関数。
        // DE: Prüfung für werfende Ausdrücke.
        func expect(_ condition: Bool, line: UInt = #line) { precondition(condition, "Gerber check failed", line: line) }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        func rejects(_ operation: () throws -> Void) -> Bool {
            do { try operation(); return false } catch { return true }
        }

        // EN: Inches, macro arithmetic, modal coordinates, trailing-zero omission and single-quadrant arcs.
        // JA: インチ、マクロの計算、座標の省略、末尾ゼロ省略、単一象限の円弧。
        // DE: Zoll, Makroarithmetik, modale Koordinaten, weggelassene Endnullen und Einquadrantenbögen.
        let inch = try GerberParser.parse(Data("""
            G04 #@! TF.FileFunction,Copper,L1,Top*
            %FSLAX24Y24*%
            %MOIN*%
            %AMBOX*
            0 comment*
            $3=$1x2-(1+$2)/2*
            21,1,$1,$3,0,0,45*%
            %ADD10C,0.01*%
            %ADD11BOX,1.5X0.5*%
            G54D10*
            G01X10000Y0D02*
            G74*
            G03X0Y10000I10000J0D01*
            G01Y20000D01*
            X5000*
            D11*
            Y0D03*
            M02*
            """.utf8))
        precondition(inch.fileFunction == "Copper,L1,Top")
        precondition(inch.apertures[0] == .standard("C", [0.01 * 25.4]))
        guard case .macro(let primitives) = inch.apertures[1] else { preconditionFailure() }
        precondition(near(primitives[0][2], 38.1) && near(primitives[0][3], 2.25 * 25.4) && primitives[0][6] == 45)
        guard case .arc(let end, let center, let clockwise) = inch.operations[2] else { preconditionFailure() }
        precondition(near(end.y, 25.4) && near(center.x, 0) && near(center.y, 0) && !clockwise)
        guard case .line(let modal) = inch.operations[4], case .flash(let flash) = inch.operations.last! else {
            preconditionFailure()
        }
        precondition(near(modal.x, 12.7) && near(modal.y, 50.8) && near(flash.x, 12.7) && near(flash.y, 0))
        let trailing = try GerberParser.parse(
            Data("%FSTAX23Y23*%%MOMM*%%ADD10C,1*%D10*X01Y-015D03*M02*".utf8))
        precondition(near(trailing.flashes[0].x, 1))
        precondition(near(trailing.flashes[0].y, -1.5))
        for bad in [
            "%FSLAX23Y23*%%MOMM*%%ADD10C,1*%D10*X0Y0D03*", "%FSLAX23Y23*%%MOMM*%D10*X0Y0D03*M02*",
            "%FSLAX23Y23*%%ADD10C,1*%D10*M02*", "%FSLAX23Y23*%%MOMM*%%IPNEG*%M02*",
        ] {
            precondition(rejects { _ = try GerberParser.parse(Data(bad.utf8)) }, "Must reject: " + bad)
        }

        // EN: A writer round trip keeps geometry and converts units. JA: 書き出して読み直しても形状が変わらない。
        // DE: Schreiben und erneutes Lesen erhält die Geometrie.
        var writer = GerberWriter()
        writer.append(inch, offset: RoutePoint(x: 1, y: 2))
        writer.append(trailing, offset: RoutePoint(x: 100, y: 0))
        let again = try GerberParser.parse(writer.file(function: "Copper,L1,Top", polarity: "Positive"))
        precondition(again.apertures.count == 3 && again.flashes.count == 2)
        precondition(near(again.flashes[0].x, 13.7) && near(again.flashes[0].y, 2) && near(again.flashes[1].x, 101))
        precondition(again.operations.contains {
            if case .arc(let p, let c, false) = $0 { return near(p.y, 27.4) && near(c.x, 1) && near(c.y, 2) }
            return false
        })

        // EN: Drill number formats. JA: ドリルの数値形式。DE: Zahlenformate der Bohrdaten.
        func drill(_ text: String) throws -> DrillLayer { try ExcellonParser.parse(Data(text.utf8)) }
        let eagle = try drill("M48\nMETRIC,TZ,000.0000\nT1C0.35\n%\nG90\nM71\nT1\nX13970Y90424\nY5\nM30")
        precondition(near(eagle.features[0].start.x, 1.397) && near(eagle.features[1].start.x, 1.397))
        precondition(near(eagle.features[1].start.y, 0.0005) && eagle.hasExplicitFormat)
        let leading = try drill("M48\nINCH,LZ,00.0000\nT1C0.01\n%\nT1\nX01Y0025\nM30")
        precondition(near(leading.features[0].start.x, 25.4) && near(leading.features[0].start.y, 6.35))
        let altium = try drill(
            "M48\n;FILE_FORMAT=4:4\nMETRIC,LZ\n;TYPE=NON_PLATED\nT1F00S00C0.5\n%\nT01\nX00125Y-0012\nM30")
        precondition(near(altium.features[0].start.x, 12.5) && near(altium.features[0].start.y, -12))
        precondition(altium.plating == .nonPlated)
        let slots = try drill(
            "M48\nMETRIC\nT1C1.0\n%\nG90\nG05\nT1\nX1.0Y2.0G85X3.0Y2.0\nG00X5.0Y5.0\nM15\nG01X6.0Y5.0\nM16\nG05\nX7.0\nM30")
        precondition(slots.features.count == 3 && slots.features[0].end == RoutePoint(x: 3, y: 2))
        precondition(slots.features[1].end == RoutePoint(x: 6, y: 5) && slots.features[2].end == nil)
        try expect(!(drill("M48\nMETRIC,TZ\nT1C1\n%\nT1\nX1000Y1000\nM30")).hasExplicitFormat)
        precondition(rejects { _ = try drill("M48\nMETRIC\nT1C1\n%\nT2\nX1.0Y1.0\nM30") })
        precondition(rejects { _ = try drill("M48\nMETRIC\nT1C1\n%\nT1\nG02X1.0Y1.0A1.0\nM30") })

        // EN: ZIP round trip and damage detection. JA: ZIPの往復と破損検出。DE: ZIP-Umlauf und Schadenserkennung.
        let payload = [
            ZipEntry(name: "表.txt", data: Data(repeating: 65, count: 10_000)), ZipEntry(name: "b", data: Data([1, 2])),
        ]
        var archive = try ZipArchive.write(payload)
        let restored = try ZipArchive.read(archive)
        precondition(restored.map(\.name) == ["表.txt", "b"] && restored.map(\.data) == payload.map(\.data))
        archive[45] ^= 0xFF
        precondition(rejects { _ = try ZipArchive.read(archive) })
        precondition(rejects { _ = try ZipArchive.read(archive.prefix(60)) })

        // EN: Panels. The second board is offset, taller and uses inches with the same D-codes.
        // JA: 面付け。2枚目は原点と高さが違い、同じDコードをインチで使う。
        // DE: Nutzen. Die zweite Platine ist verschoben, höher und nutzt dieselben D-Codes in Zoll.
        func board(_ name: String, x: Int, height: Int, inches: Bool, inner: Bool = false) throws -> GerberBoard {
            let unit = inches ? "%MOIN*%" : "%MOMM*%"
            func n(_ mm: Int) -> String { String(Int((Double(mm) / (inches ? 25.4 : 1) * 1e6).rounded())) }
            func file(_ body: String) -> Data {
                Data(("%FSLAX36Y36*%" + unit + "%ADD10C,0.1*%D10*" + body + "M02*").utf8)
            }
            let pad = "X\(n(x + 5))Y\(n(5))D03*"
            var entries = [
                ZipEntry(name: "b.gtl", data: file(pad)), ZipEntry(name: "b.gbl", data: file(pad)),
                ZipEntry(name: "b.gts", data: file(pad)), ZipEntry(name: "b.gbs", data: file(pad)),
                ZipEntry(
                    name: "b.gko",
                    data: file(
                        "X\(n(x))Y0D02*X\(n(x + 20))D01*Y\(n(height))D01*X\(n(x))D01*Y0D01*")),
                ZipEntry(name: "b-PTH.drl", data: Data("M48\nMETRIC\nT1C0.3\n%\nT1\nX\(x + 5).0Y5.0\nM30".utf8)),
                ZipEntry(name: "readme.txt", data: Data("ignored".utf8)),
            ]
            if inner { entries += [ZipEntry(name: "b.g2l", data: file(pad)), ZipEntry(name: "b.g3l", data: file(pad))] }
            return try GerberPanelEngine.board(zip: ZipArchive.write(entries), name: name)
        }
        let metric = try board("metric", x: 0, height: 30, inches: false)
        precondition(metric.warnings.isEmpty && metric.files.count == 6)
        var options = PanelOptions()
        let grid = try GerberPanelEngine.compose(boards: [metric], options: options, name: "p")
        precondition(grid.summary.panelWidthMM == 66 && grid.summary.panelHeightMM == 86)
        func entry(_ panel: GerberPanel, _ suffix: String) -> Data { panel.entries.first { $0.name.hasSuffix(suffix) }!.data }
        let copper = try GerberParser.parse(entry(grid, ".gtl"))
        precondition(copper.flashes == [(17, 17), (39, 17), (17, 49), (39, 49)].map { RoutePoint(x: $0.0, y: $0.1) })
        try expect(ExcellonParser.parse(entry(grid, "-PTH.drl")).features.map(\.start) == copper.flashes)
        let tooling = try ExcellonParser.parse(entry(grid, "-NPTH.drl")).features
        precondition(tooling.filter { $0.diameter == 3.2 }.count == 4 && tooling.count > 4)
        let mask = try GerberParser.parse(entry(grid, ".gts"))
        precondition(mask.flashes.count == 4 + tooling.count)

        let mixed = try GerberPanelEngine.compose(
            boards: [metric, board("inch", x: 100, height: 40, inches: true)], options: options, name: "p")
        let merged = try GerberParser.parse(entry(mixed, ".gtl"))
        precondition(Set(merged.apertures) == [.standard("C", [0.1]), .standard("C", [2.54])])
        precondition(merged.flashes.count == 2 && abs(merged.flashes[1].x - 39) < 1e-4 && abs(merged.flashes[1].y - 17) < 1e-4)
        let four = try board("four", x: 0, height: 30, inches: false, inner: true)
        precondition(four.copperRoles == [.copperTop, .copperInner(1), .copperInner(2), .copperBottom])
        precondition(rejects { _ = try GerberPanelEngine.compose(boards: [metric, four], options: options, name: "p") })
        let layered = try GerberPanelEngine.compose(boards: [four], options: options, name: "p")
        try expect(GerberParser.parse(entry(layered, ".g2")).fileFunction == "Copper,L3,Inr")

        // EN: Frame tabs only at the top must end up at the top (positive Y). JA: 上だけのタブが上側（Y正）に付く。
        // DE: Nur oben aktivierte Stege müssen oben (positives Y) liegen.
        options.columns = 1; options.rows = 1; options.addMountingHoles = false
        options.tabsLeft = false; options.tabsRight = false; options.tabsBottom = false
        let top = try GerberPanelEngine.compose(boards: [metric], options: options, name: "p")
        try expect(ExcellonParser.parse(entry(top, "-NPTH.drl")).features.allSatisfy { $0.start.y > 27 })
        options = PanelOptions(); options.useVScore = true
        let scored = try GerberPanelEngine.compose(boards: [metric], options: options, name: "p")
        try expect(GerberParser.parse(entry(scored, "-VCUT.gbr")).operations.filter {
            if case .line = $0 { return true }; return false
        }.count == 6)

        // EN: Near-touching rounded corners stay separate; a 0.008 mm gap between loose ends is closed.
        // JA: ほぼ接する角丸は結合せず、端点どうしの0.008 mmの隙間は閉じる。
        // DE: Fast berührende Rundungen bleiben getrennt; eine Lücke von 0,008 mm zwischen losen Enden wird geschlossen.
        func outline(_ body: String) throws -> PanelBoardShape {
            try GerberBoard.outline(
                GerberParser.parse(Data(("%FSLAX33Y33*%%MOMM*%%ADD10C,0.1*%D10*" + body + "M02*").utf8)))
        }
        let touching = "X0Y0D02*X10000D01*Y5000D01*X0D01*Y0D01*X10005Y0D02*X20000D01*Y5000D01*X10005D01*Y0D01*"
        precondition(try! outline(touching).contours.count == 2)
        precondition(try! outline("X0Y0D02*X10000D01*Y5000D01*X0D01*X0Y0008D01*").contours[0].count == 4)
        precondition(rejects { _ = try outline("X0Y0D02*X10000D01*Y5000D01*X0D01*X0Y0100D01*") })

        // EN: Reassigning a layer releases the previous holder; removing the outline is refused.
        // JA: 役割を変えると前のファイルは外れ、外形をなくす変更は拒否される。
        // DE: Eine neue Zuordnung gibt die vorherige frei; das Entfernen der Kontur wird abgelehnt.
        let topID = metric.files.first { $0.role == .copperTop }!.id
        let bottomID = metric.files.first { $0.role == .copperBottom }!.id
        let swapped = try metric.assigning(.copperTop, to: bottomID)
        precondition(swapped.files[topID].role == .ignored && swapped.files[bottomID].role == .copperTop)
        let outlineID = metric.files.first { $0.role == .outline }!.id
        precondition(rejects { _ = try metric.assigning(.ignored, to: outlineID) })
        for (name, role) in [
            ("a-F_Cu.gbr", GerberLayerRole.copperTop), ("a-In2_Cu.gbr", .copperInner(2)), ("a-B_Mask.gbr", .maskBottom),
            ("a-Edge_Cuts.gbr", .outline), ("soldermask_top.gbr", .maskTop), ("copper_bottom_l2.gbr", .copperBottom),
            ("copper_inner_l3.gbr", .copperInner(2)), ("silkscreen_bottom.gbr", .silkBottom), ("a-B_Paste.gbp", .pasteBottom),
        ] { precondition(GerberLayerRole.detect(name: name, fileFunction: nil) == role, name) }
        print("PASS: Gerber/Excellon formats, ZIP, layer detection, unit merging, panel placement and V-score")
    }

    static func verifyVScore() throws {
        let kicad = """
            (kicad_pcb (version 20260206) (generator "pcbnew")
              (layers (0 "F.Cu" signal) (2 "B.Cu" signal) (25 "Edge.Cuts" user) (39 "User.1" user))
              (setup (pad_to_mask_clearance 0))
              (gr_rect (start 10 20) (end 30 50) (layer "Edge.Cuts"))
              (gr_rect (start 12 22) (end 15 25) (layer "Edge.Cuts"))
              (gr_line (start 13 28) (end 14 28) (layer "User.1"))
              (footprint "Keepout" (layer "F.Cu") (at 16 27 90)
                (pad "1" smd rect (at 1 2) (size 1 1) (layers "F.Cu"))
                (zone (layer "F.Cu") (keepout (tracks not_allowed))
                  (polygon (pts (xy 16 27) (xy 17 27) (xy 17 28) (xy 16 28))))))
            """
        let eagle = """
            <eagle><drawing><layers>
              <layer number="20" name="Dimension" color="15" fill="1" visible="yes" active="yes"/>
              <layer number="102" name="Vscore" color="7" fill="1" visible="yes" active="yes"/>
            </layers><board><plain>
              <wire x1="0" y1="0" x2="20" y2="0" width="0" layer="20"/>
              <wire x1="20" y1="0" x2="20" y2="30" width="0" layer="20"/>
              <wire x1="20" y1="30" x2="0" y2="30" width="0" layer="20"/>
              <wire x1="0" y1="30" x2="0" y2="0" width="0" layer="20"/>
              <wire x1="4" y1="0" x2="4" y2="30" width="0.1" layer="102"/>
            </plain></board></drawing></eagle>
            """
        let kiCadSource = PanelSource(name: "fixture.kicad_pcb", data: Data(kicad.utf8), kind: .kicad)
        let eagleSource = PanelSource(name: "fixture.brd", data: Data(eagle.utf8), kind: .eagle)
        var options = PanelOptions()
        options.useVScore = true
        options.addVScoreSeparators = true

        let kiCadPanel = try PanelComposer.compose(sources: [kiCadSource], options: options)
        precondition(kiCadPanel.summary.panelWidthMM == 60 && kiCadPanel.summary.panelHeightMM == 80)
        let output = String(decoding: kiCadPanel.data, as: UTF8.self)
        precondition(output.contains("(41 \"User.2\" user \"V-CUT\")"))
        precondition(output.components(separatedBy: "(layer \"User.2\")").count - 1 == 6)
        precondition(output.components(separatedBy: "(layer \"User.1\")").count - 1 == 4)
        precondition(!output.contains("(layer \"Dwgs.User\")"))
        for point in ["6 7", "26 7", "6 37", "26 37"] {
            precondition(output.contains("(xy " + point + ")"))
        }
        precondition(!output.contains("(xy 16 27)"), "Footprint zones use board coordinates")
        precondition(output.components(separatedBy: "(at 1 2)").count - 1 == 4, "Pads stay footprint-local")
        let repeated = try KiCadPanelEngine.panelize(data: kiCadSource.data, options: PanelOptions())
        let repeatedText = String(decoding: repeated.0, as: UTF8.self)
        precondition(repeatedText.contains("(xy 38 59)"), "The legacy repeat path also moves footprint zones")
        let kiCadShape = try KiCadPanelEngine.shape(data: kiCadPanel.data)
        precondition(kiCadShape.contours.count == 5)
        precondition(kiCadPanel.scores.count == 6)

        let eaglePanel = try PanelComposer.compose(sources: [eagleSource], options: options)
        let eagleShape = try EaglePanelEngine.shape(data: eaglePanel.data)
        precondition(eagleShape.contours.count == 1)
        let xml = try XMLDocument(data: eaglePanel.data)
        let scores = try xml.nodes(forXPath: "/eagle/drawing/board/plain/wire[@layer='102']")
        precondition(scores.count == 6)
        let seams = try xml.nodes(forXPath:
            "/eagle/drawing/board/plain/wire[@layer='102'][@x1='20'][@x2='20'][@y1='-10'][@y2='70']")
        precondition(seams.count == 1)
        let holes = try xml.nodes(forXPath: "/eagle/drawing/board/plain/hole")
        precondition(holes.count == 4)

        let shape = try KiCadPanelEngine.shape(data: kiCadSource.data)
        var frameless = options
        frameless.verticalFrameMM = 0
        frameless.horizontalFrameMM = 0
        frameless.addMountingHoles = false
        let layout = try PanelCompositionLayout(bounds: [shape.bounds], options: frameless)
        let machining = try layout.machining(shapes: [shape], options: frameless)
        precondition(machining.guides.count == 2)
        precondition(machining.guides[0].a == RoutePoint(x: 20, y: 0))
        precondition(machining.guides[0].b == RoutePoint(x: 20, y: 60))
        precondition(machining.routing.mouseBites.isEmpty)

        let roundedOutline = try PanelRouting.roundedRectangle(shape.bounds, radius: 2)
        let straightSides = PanelRouting.edges(roundedOutline).filter {
            abs($0.a.x - $0.b.x) < 1e-8 || abs($0.a.y - $0.b.y) < 1e-8
        }
        let rounded = PanelBoardShape(bounds: shape.bounds, contours: [roundedOutline], straightEdges: straightSides)
        for settings in [options, frameless] {
            let layout = try PanelCompositionLayout(bounds: [rounded.bounds], options: settings)
            let result = try layout.machining(shapes: [rounded], options: settings)
            let cutouts = try PanelRouting.closedLoops(result.routing.segments)
            func solid(_ x: Double, _ y: Double) -> Bool {
                cutouts.filter { PanelRouting.pointInside(RoutePoint(x: x, y: y), loop: $0) }.count % 2 == 1
            }
            precondition(result.guides.count == (settings.verticalFrameMM > 0 ? 6 : 2))
            precondition(!solid(19.9, 29.9), "Rounded corners must remain routed at score intersections")
            precondition(solid(19.9, 25), "Straight score seams must retain material")
        }

        func rejects(_ shapes: [PanelBoardShape], options: PanelOptions) throws {
            let layout = try PanelCompositionLayout(bounds: shapes.map(\.bounds), options: options)
            do {
                _ = try layout.machining(shapes: shapes, options: options)
                preconditionFailure("Invalid V-score geometry was accepted")
            } catch is RoutingError {}
        }
        let skewed = shape.bounds.points.dropLast() + [RoutePoint(x: 12, y: 50)]
        let nonrectangular = PanelBoardShape(
            bounds: shape.bounds, contours: [Array(skewed)], straightEdges: PanelRouting.edges(Array(skewed)))
        try rejects([nonrectangular], options: options)
        try rejects([shape, shape, shape], options: options)
        func rectangle(width: Double) -> PanelBoardShape {
            let bounds = RouteRect(minX: 0, minY: 0, maxX: width, maxY: 30)
            return PanelBoardShape(bounds: bounds, contours: [bounds.points], straightEdges: PanelRouting.edges(bounds.points))
        }
        try rejects([rectangle(width: 15), rectangle(width: 25), shape, shape], options: options)
        var holeOnSeam = options
        holeOnSeam.mountingHoleOffsetXMM = 10
        try rejects([shape], options: holeOnSeam)

        if CommandLine.arguments.contains("--samples") {
            try verifyKiCadReload(kiCadPanel.data, label: "V-score layer", layer: "User.2")
            let mixed = try PanelComposer.compose(sources: [kiCadSource, eagleSource], options: options)
            try verifyKiCadReload(mixed.data, label: "Mixed V-score panel", layer: "Edge.Cuts")
        }
        print("PASS: V-score outline, cutouts, seam locations, dedicated layers and invalid layouts")
    }

    static func verifyInputValidation() throws {
        let board = "(kicad_pcb (version 20260206) (gr_rect (start 0 0) (end 20 30) (layer \"Edge.Cuts\")))"
        var failures: [String] = []
        func rejects(_ name: String, _ operation: () throws -> Void) {
            do { try operation(); failures.append(name); print("FAIL: " + name) } catch { print("PASS: " + name) }
        }
        rejects("reject trailing tokens") { _ = try KiCadPanelEngine.shape(data: Data((board + " garbage").utf8)) }
        rejects("reject a second root board") { _ = try KiCadPanelEngine.shape(data: Data((board + board).utf8)) }
        rejects("reject invalid UTF-8 without replacing text") {
            var bytes = Data("(kicad_pcb (title_block (title \"broken".utf8)
            bytes.append(0xff)
            bytes.append(contentsOf: "\")) (gr_rect (start 0 0) (end 20 30) (layer \"Edge.Cuts\")))".utf8)
            _ = try KiCadPanelEngine.shape(data: bytes)
        }
        rejects("reject excessive parser nesting") {
            let nested =
                "(kicad_pcb " + String(repeating: "(nested ", count: 300) + "x" + String(repeating: ")", count: 300)
                + ")"
            _ = try KiCadPanelEngine.normalizeLayers(data: Data(nested.utf8))
        }
        rejects("reject non-finite layout measurements") {
            var options = PanelOptions(); options.columnGapMM = .nan
            try PanelRouting.validate(options)
        }
        rejects("reject zero rows before creating a range") {
            var options = PanelOptions(); options.rows = 0
            try PanelRouting.validate(options)
        }
        rejects("reject overflowing array counts") {
            var options = PanelOptions(); options.columns = Int.max; options.rows = 2
            try PanelRouting.validate(options)
        }
        rejects("reject unbounded perforation density") {
            var options = PanelOptions(); options.addTabs = true
            options.verticalFrameMM = 5; options.horizontalFrameMM = 5; options.frameGapMM = 2
            options.columnGapMM = 2; options.rowGapMM = 2
            options.mouseBiteDiameterMM = 1e-309; options.mouseBitePitchMM = 2e-309
            try PanelRouting.validate(options)
        }
        if !failures.isEmpty { print("Input validation failures: \(failures.count)"); exit(1) }
    }

    static func verifySafetyFixes() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("SwiftPCBPanelizer-safety-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let original = directory.appendingPathComponent("Board.kicad_pcb")
        let hardLink = directory.appendingPathComponent("other-name.kicad_pcb")
        let symbolic = directory.appendingPathComponent("symbolic.kicad_pcb")
        try Data("source board".utf8).write(to: original)
        try fm.linkItem(at: original, to: hardLink)
        try fm.createSymbolicLink(at: symbolic, withDestinationURL: original)
        precondition(
            PanelFileAccess.isSameFile(original, hardLink), "Hard-linked inputs must not be output destinations")
        precondition(PanelFileAccess.isSameFile(original, symbolic), "Symbolic links must not bypass source protection")
        precondition(!PanelFileAccess.isSameFile(original, directory.appendingPathComponent("new.kicad_pcb")))
        let variant = directory.appendingPathComponent("board.kicad_pcb")
        if fm.fileExists(atPath: variant.path) { precondition(PanelFileAccess.isSameFile(original, variant)) }
        print("PASS: source-file identity, hard links, symbolic links and available case aliases")

        let bounds = RouteRect(minX: 0, minY: 0, maxX: 20, maxY: 30)
        var automatic = PanelOptions(); automatic.rows = 0
        let layout = try PanelCompositionLayout(bounds: [bounds, bounds], options: automatic)
        precondition(layout.rowCount == 1 && layout.placements.count == 2)
        do {
            _ = try PanelRouting.arc(center: RoutePoint(x: 0, y: 0), start: RoutePoint(x: 10, y: 0), sweep: .infinity)
            preconditionFailure("Non-finite arc angles must be rejected")
        } catch is RoutingError {}
        do {
            _ = try PanelRouting.arc(center: RoutePoint(x: 0, y: 0), start: RoutePoint(x: 10, y: 0), sweep: 1e300)
            preconditionFailure("Huge arc angles must not reach Int conversion")
        } catch is RoutingError {}
        do {
            _ = try PanelRouting.closedLoops(
                [RouteSegment(a: RoutePoint(x: .nan, y: 0), b: RoutePoint(x: 1, y: 1))]
                    + PanelRouting.edges(bounds.points))
            preconditionFailure("Invalid geometry must not be silently discarded")
        } catch is RoutingError {}
        // EN: Tab capacity used to convert this enormous quotient directly to Int.
        // JA: 以前はタブの収容数の計算で、この極端に大きな商を直接Intへ変換していた。
        // DE: Bei der Stegkapazitätsberechnung wurde dieser extrem große Quotient früher direkt in Int umgewandelt.
        var tiny = PanelOptions(); tiny.columns = 1; tiny.rows = 1
        tiny.addTabs = true; tiny.perforateTabs = false; tiny.tabWidthMM = 1e-100
        tiny.horizontalFrameMM = 5; tiny.verticalFrameMM = 5; tiny.frameGapMM = 2
        do {
            _ = try PanelRouting.plan(boards: [[bounds.points]], arrayBounds: bounds, options: tiny)
            preconditionFailure("Sub-tolerance tabs must not be treated as material connections")
        } catch is RoutingError {}
        print("PASS: automatic rows, arc-angle rejection, invalid coordinates and tiny tab widths")

        let worker = Process()
        worker.executableURL = URL(fileURLWithPath: "/bin/sh")
        worker.arguments = ["-c", "trap '' TERM; printf ready; while :; do :; done"]
        let ready = Pipe(); worker.standardOutput = ready
        let finished = DispatchSemaphore(value: 0)
        worker.terminationHandler = { _ in finished.signal() }
        try worker.run()
        defer { if worker.isRunning { KiCadImporter.terminateAndWait(worker, finished: finished, gracePeriod: 0.05) } }
        _ = try ready.fileHandleForReading.read(upToCount: 5)
        KiCadImporter.terminateAndWait(worker, finished: finished, gracePeriod: 0.05)
        precondition(!worker.isRunning, "A timed-out child must exit before deleting its temporary directory")
        print("PASS: terminate and reap a child that ignores SIGTERM")
    }

    static func verifyPreviewCancellation() async {
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        let worker = Task.detached { () -> Bool in
            for await _ in gate {}

            let bounds = RouteRect(minX: 0, minY: 0, maxX: 20, maxY: 30)
            var options = PanelOptions(); options.columns = 1; options.rows = 1
            do {
                _ = try PanelRouting.plan(boards: [[bounds.points]], arrayBounds: bounds, options: options)
                return false
            } catch is CancellationError { return true } catch { return false }
        }
        worker.cancel(); continuation.finish()
        let cancelled = await worker.value
        precondition(cancelled, "Obsolete preview geometry jobs must stop when cancelled")
        print("PASS: cancellation propagates to background routing work")
    }

    /// EN: Check that threshold boundaries and inconsistent return values can be caught as errors.
    ///
    /// JA: 閾値の境界・戻り値の不整合を、例外として捕捉できるか確認する。
    ///
    /// DE: Prüfen, dass Grenzwertfälle und inkonsistente Rückgabewerte als Fehler abgefangen werden können.
    static func verifyContracts() throws {
        func rejects(_ operation: () throws -> Void) {
            do { try operation(); preconditionFailure("An invalid function contract was accepted") } catch {}
        }
        rejects { try PanelValidation.document(Data(), field: "empty.input") }
        rejects {
            try PanelValidation.rectangle(RouteRect(minX: 20, minY: 0, maxX: 10, maxY: 10), field: "reversed.bounds")
        }
        let invalid = PanelSummary(
            boardWidthMM: 20, boardHeightMM: 10, panelWidthMM: 5, panelHeightMM: 10, columns: 1, rows: 1,
            dimensionLineWidthMM: 0.05)
        rejects { try PanelValidation.summary(invalid) }
        let invalidHole = PanelPreviewDrill(
            center: RoutePoint(x: 0, y: 0), width: .infinity, height: 1, angle: 0, front: true, back: true)
        rejects { try PanelValidation.drills([invalidHole]) }
        var options = PanelOptions(); options.addMountingHoles = true
        options.mountingHoleOffsetXMM = 1
        rejects { try PanelValidation.mountingHoles(width: 20, height: 20, options: options) }
        options.mountingHoleOffsetXMM = 2; options.mountingHoleOffsetYMM = 2
        try PanelValidation.mountingHoles(width: 20, height: 20, options: options)
        let boundary = RouteRect(minX: 0, minY: 0, maxX: 20, maxY: 20)
        let invalidRoute = RoutingPlan(
            segments: PanelRouting.edges(boundary.points), mouseBites: [RoutePoint(x: 100, y: 100)])
        rejects { try PanelValidation.routing(invalidRoute, inside: boundary) }
        let lower = RoutePoint(x: -PanelLimits.maxCoordinateMM, y: -PanelLimits.maxCoordinateMM)
        let upper = RoutePoint(x: PanelLimits.maxCoordinateMM, y: PanelLimits.maxCoordinateMM)
        try PanelRouting.validatePoints([lower, upper])
        rejects { try PanelRouting.validatePoints([RoutePoint(x: PanelLimits.maxCoordinateMM + 1, y: 0)]) }
        let malformedEagle =
            #"<eagle><drawing><board><plain><text x="nan" y="0" size="1">bad</text></plain></board></drawing></eagle>"#
        do {
            _ = try EaglePanelEngine.preparedForKiCadImport(data: Data(malformedEagle.utf8))
            preconditionFailure("Non-finite EAGLE coordinates must be rejected")
        } catch {
            precondition(
                error.localizedDescription.contains("EAGLE.xMM"),
                "The original field-level validation error must be retained")
        }
        print("PASS: unit-specific thresholds, boundary values and invalid function results")
    }

    /// EN: Preserve inner-layer tracks in 4-/6-layer boards and reject merging different layer counts or orders.
    ///
    /// JA: 4/6層の内層配線を保持し、異なる層数・順序の統合を拒否する。
    ///
    /// DE: Leiterbahnen auf Innenlagen von 4-/6-lagigen Platinen erhalten und das Zusammenführen unterschiedlicher
    ///     Lagenanzahlen oder -reihenfolgen ablehnen.
    static func verifyMultilayerPanels() throws {
        func fixtures(_ count: Int, reversed: Bool = false) -> (PanelSource, PanelSource) {
            let eagleLayers = count == 4 ? [1, 2, 15, 16] : [1, 2, 3, 14, 15, 16]
            let table = eagleLayers.map {
                "<layer number=\"\($0)\" name=\"L\($0)\" color=\"1\" fill=\"1\" visible=\"yes\" active=\"yes\"/>"
            }.joined()
            let wires = eagleLayers.dropFirst().dropLast().map {
                "<wire x1=\"2\" y1=\"2\" x2=\"8\" y2=\"2\" width=\"0.2\" layer=\"\($0)\"/>"
            }.joined()
            let setup = "(" + eagleLayers.map(String.init).joined(separator: "*") + ")"
            let eagle = """
                <eagle version="9.6.2"><drawing><layers>\(table)<layer number="20" name="Dimension" color="15" fill="1" visible="yes" active="yes"/></layers>
                <board><plain><wire x1="0" y1="0" x2="20" y2="0" width="0" layer="20"/><wire x1="20" y1="0" x2="20" y2="10" width="0" layer="20"/><wire x1="20" y1="10" x2="0" y2="10" width="0" layer="20"/><wire x1="0" y1="10" x2="0" y2="0" width="0" layer="20"/></plain><libraries/><elements/><signals><signal name="GND">\(wires)</signal></signals><designrules name="default"><param name="layerSetup" value="\(setup)"/></designrules></board></drawing></eagle>
                """
            let names = (1...(count - 2)).map { "In\($0).Cu" }
            var rows = names.enumerated().map { "(\(4+$0.offset*2) \"\($0.element)\" signal)" }
            if reversed { rows.reverse() }
            let tracks = names.map {
                "(segment (start 2 2) (end 8 2) (width 0.2) (layer \"\($0)\") (net \"GND\") (uuid \"\(UUID().uuidString)\"))"
            }.joined(separator: "\n")
            let kicad = """
                (kicad_pcb (version 20260206) (generator "pcbnew") (general (thickness 1.6)) (paper "A4")
                  (layers (0 "F.Cu" signal) \(rows.joined(separator: " ")) (2 "B.Cu" signal) (25 "Edge.Cuts" user))
                  (setup) \(tracks)
                  (gr_rect (start 0 0) (end 20 10) (stroke (width 0.05) (type default)) (fill none) (layer "Edge.Cuts") (uuid "\(UUID().uuidString)")))
                """
            return (
                PanelSource(name: "fixture\(count).brd", data: Data(eagle.utf8), kind: .eagle),
                PanelSource(name: "fixture\(count).kicad_pcb", data: Data(kicad.utf8), kind: .kicad)
            )
        }
        var options = PanelOptions(); options.rows = 1; options.columns = 2
        for count in [4, 6] {
            let (eagle, kicad) = fixtures(count)
            let nativeEagle = try PanelComposer.compose(sources: [eagle, eagle], options: options)
            let xml = try XMLDocument(data: nativeEagle.data)
            let innerWires = try xml.nodes(forXPath: "/eagle/drawing/board/signals/signal/wire[@layer='2']")
            precondition(innerWires.count == 2, "EAGLE inner-layer traces must be duplicated")
            let nativeKiCad = try PanelComposer.compose(sources: [kicad, kicad], options: options)
            let text = String(decoding: nativeKiCad.data, as: UTF8.self)
            for layer in 1...(count - 2) {
                precondition(text.components(separatedBy: "(layer \"In\(layer).Cu\")").count - 1 == 2)
            }
            if CommandLine.arguments.contains("--samples") {
                let nativeEagleKiCad = try KiCadImporter.convertEagle(
                    PanelSource(name: "native-panel.brd", data: nativeEagle.data, kind: .eagle))
                try verifyKiCadReload(nativeEagleKiCad, label: "multilayer-EAGLE")
                try verifyKiCadReload(nativeKiCad.data, label: "multilayer-KiCad")
                let mixed = try PanelComposer.compose(sources: [eagle, kicad], options: options)
                try verifyKiCadReload(mixed.data, label: "multilayer-mixed")
                let mixedText = String(decoding: mixed.data, as: UTF8.self)
                for layer in 1...(count - 2) {
                    precondition(
                        mixedText.components(separatedBy: "(layer \"In\(layer).Cu\")").count - 1 == 2,
                        "Mixed conversion must keep each inner copper trace")
                }
            }
            print("PASS: \(count)-layer native panels and inner copper preservation")
        }
        let (e4, k4) = fixtures(4); let (e6, k6) = fixtures(6)
        do {
            _ = try PanelComposer.compose(sources: [e4, e6], options: options);
            preconditionFailure("Incompatible EAGLE stacks must be rejected")
        } catch is RoutingError {}
        do {
            _ = try PanelComposer.compose(sources: [k4, k6], options: options);
            preconditionFailure("Incompatible KiCad layer counts must be rejected")
        } catch is KiCadPanelError {}
        let (_, reversed) = fixtures(4, reversed: true)
        do {
            _ = try PanelComposer.compose(sources: [k4, reversed], options: options);
            preconditionFailure("Different copper order must be rejected")
        } catch is KiCadPanelError {}
        print("PASS: mismatched copper layer counts and order are rejected")
    }

    /// EN: Check that KiCad itself can load the returned multilayer board and generate SVGs of its inner layers.
    ///
    /// JA: 返却された多層基板をKiCad自身で読み込み、内層のSVGを生成できるか確認する。
    ///
    /// DE: Prüfen, dass KiCad selbst die zurückgegebene mehrlagige Platine laden und SVGs ihrer Innenlagen erzeugen
    ///     kann.
    static func verifyKiCadReload(_ data: Data, label: String, layer: String = "In1.Cu") throws {
        guard let executable = KiCadImporter.executable else {
            preconditionFailure("KiCad is required for sample checks")
        }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(
            "SwiftPCBPanelizer-multilayer-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let board = directory.appendingPathComponent("panel.kicad_pcb")
        let svg = directory.appendingPathComponent("inner.svg")
        let log = directory.appendingPathComponent("kicad.log")
        try data.write(to: board)
        _ = fm.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = executable
        process.arguments = [
            "pcb", "export", "svg", "--layers", layer, "--mode-single", "--exclude-drawing-sheet", "--output",
            svg.path, board.path,
        ]
        process.standardOutput = handle
        process.standardError = handle
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + 120) == .timedOut {
            KiCadImporter.terminateAndWait(process, finished: finished)
            preconditionFailure("KiCad multilayer reload timed out")
        }
        let details = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        precondition(process.terminationStatus == 0 && fm.fileExists(atPath: svg.path), label + ": " + details)
    }

    static func verifySampleExports() throws {
        let args = CommandLine.arguments
        guard let e = args.firstIndex(of: "--eagle"), e + 1 < args.count,
            let k = args.firstIndex(of: "--kicad"), k + 1 < args.count,
            let executable = KiCadImporter.executable
        else {
            fatalError("--samples requires --eagle path, --kicad path and installed KiCad")
        }
        let eagle = PanelSource(
            name: "EAGLE.brd", data: try Data(contentsOf: URL(fileURLWithPath: args[e + 1])), kind: .eagle)
        let kicad = PanelSource(
            name: "KiCad.kicad_pcb", data: try Data(contentsOf: URL(fileURLWithPath: args[k + 1])), kind: .kicad)
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("SwiftPCBPanelizer-export-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        var options = PanelOptions(); options.horizontalFrameMM = 5; options.verticalFrameMM = 5
        options.frameGapMM = 2; options.columnGapMM = 2; options.rowGapMM = 2
        options.addTabs = true; options.tabsPerEdge = 1; options.tabWidthMM = 2
        options.addMountingHoles = true; options.mountingHoleOffsetXMM = 2.5; options.mountingHoleOffsetYMM = 2.5
        for (name, sources) in [("EAGLE", [eagle]), ("KiCad", [kicad]), ("mixed", [eagle, kicad])] {
            let output = try PanelComposer.compose(sources: sources, options: options)
            let data =
                output.fileExtension == "brd"
                ? try KiCadImporter.convertEagle(PanelSource(name: "panel.brd", data: output.data, kind: .eagle))
                : output.data
            let board = directory.appendingPathComponent(name + ".kicad_pcb")
            let svg = directory.appendingPathComponent(name + ".svg")
            try data.write(to: board)
            let process = Process(); process.executableURL = executable
            process.arguments = [
                "pcb", "export", "svg", "--layers", "Edge.Cuts", "--mode-single", "--exclude-drawing-sheet", "--output",
                svg.path, board.path,
            ]
            let log = directory.appendingPathComponent(name + ".log")
            _ = fm.createFile(atPath: log.path, contents: nil)
            let handle = try FileHandle(forWritingTo: log); defer { try? handle.close() }
            process.standardOutput = handle; process.standardError = handle
            let finished = DispatchSemaphore(value: 0); process.terminationHandler = { _ in finished.signal() }
            try process.run()
            if finished.wait(timeout: .now() + 120) == .timedOut {
                KiCadImporter.terminateAndWait(process, finished: finished)
                preconditionFailure("KiCad sample export timed out")
            }
            let details = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            precondition(
                process.terminationStatus == 0 && fm.fileExists(atPath: svg.path),
                "KiCad rejected " + name + " output: " + details)
            print("PASS: real " + name + " sample panel, tabs, drills and KiCad reload / SVG export")
        }
    }

    /// EN: Plain 2 x 2 layout without gaps, frame, tabs or mounting holes. Fixtures that check exact coordinates
    ///     and counts use this so that they do not depend on the application's default panel settings.
    ///
    /// JA: 隙間・外枠・タブ・取付穴のない2×2の配置。座標や個数を厳密に確認するフィクスチャで使い、
    ///     アプリの初期設定の変更に影響されないようにする。
    ///
    /// DE: Einfache 2 x 2-Anordnung ohne Abstände, Rahmen, Stege oder Befestigungsbohrungen. Testdaten, die exakte
    ///     Koordinaten und Anzahlen prüfen, verwenden sie, damit sie nicht von den Standardeinstellungen abhängen.
    static func legacyLayoutOptions() -> PanelOptions {
        var options = PanelOptions(columns: 2, rows: 2)
        options.columnGapMM = 0; options.rowGapMM = 0
        options.horizontalFrameMM = 0; options.verticalFrameMM = 0
        options.frameGapMM = 0; options.addTabs = false
        options.addMountingHoles = false
        return options
    }

    static func tryPlan(bounds: RouteRect, options: PanelOptions) -> RoutingPlan {
        try! PanelRouting.plan(contours: [bounds.points], bounds: bounds, options: options)
    }

    static func verifySilkPreservation() throws {
        let eagle = """
            <eagle version="9.6.2"><drawing><board><plain>
              <wire x1="0" y1="0" x2="20" y2="30" width="0" layer="20"/>
            </plain><libraries>
              <library name="A"><packages><package name="P">
                <text x="1" y="2" size="1" layer="25" font="vector" ratio="17">&gt;NAME</text>
                <text x="0" y="-1" size="1" layer="27">&gt;VALUE</text>
              </package></packages></library>
              <library name="B"><packages><package name="P">
                <text x="3" y="4" size="2" layer="25">&gt;NAME</text>
              </package></packages></library>
            </libraries><elements>
              <element name="U1" library="A" package="P" value="VALUE1" x="5" y="6" rot="R90"/>
              <element name="U2" x="8" y="9" smashed="yes">
                <attribute name="NAME" x="9.25" y="12.5" size="1.2" layer="26" font="vector" ratio="20" rot="MR270" align="bottom-right"/>
              </element>
              <element name="U3" x="1" y="1" smashed="yes">
                <attribute name="NAME" x="1" y="1" size="1" layer="25" display="off"/>
              </element>
              <element name="U4" x="2" y="2" smashed="yes"/>
              <element name="U5" library="B" package="P" x="7" y="9"/>
              <element name="U6" x="3" y="3" smashed="yes">
                <attribute name="NAME" x="3" y="3" size="1" layer="25" display="name"/>
              </element>
              <element name="U7" x="4" y="4" smashed="yes">
                <attribute name="NAME" x="4" y="4" size="1" layer="25" display="both"/>
              </element>
            </elements><signals><signal name="GND"><contactref element="U2" pad="1"/></signal></signals>
            </board></drawing></eagle>
            """
        let (eagleOutput, _) = try EaglePanelEngine.panelize(data: Data(eagle.utf8), options: legacyLayoutOptions())
        let xml = try XMLDocument(data: eagleOutput)
        let texts = try xml.nodes(forXPath: "/eagle/drawing/board/plain/text").compactMap { $0 as? XMLElement }
        for text in ["U1", "U2", "U5", "VALUE1", "NAME", "NAME = U7"] {
            precondition(texts.filter { $0.stringValue == text }.count == 4)
        }
        precondition(!texts.contains { ["U3", "U4"].contains($0.stringValue ?? "") })
        for label in texts.filter({ $0.stringValue == "U2" }) {
            precondition(label.attribute(forName: "layer")?.stringValue == "26")
            precondition(label.attribute(forName: "rot")?.stringValue == "MR270")
            precondition(label.attribute(forName: "size")?.stringValue == "1.2")
            precondition(label.attribute(forName: "align")?.stringValue == "bottom-right")
            let x = Double(label.attribute(forName: "x")!.stringValue!)!,
                y = Double(label.attribute(forName: "y")!.stringValue!)!
            precondition([9.25, 29.25].contains(x) && [12.5, 42.5].contains(y))
        }
        for label in texts.filter({ $0.stringValue == "U5" }) {
            precondition(label.attribute(forName: "size")?.stringValue == "2")
        }
        let dynamicNames = try xml.nodes(forXPath: "/eagle/drawing/board/elements/element/attribute[@name='NAME']")
        precondition(dynamicNames.isEmpty, "EAGLE NAME attributes must not render suffixed identities")
        let elements = try xml.nodes(forXPath: "/eagle/drawing/board/elements/element")
        let names = elements.compactMap { ($0 as? XMLElement)?.attribute(forName: "name")?.stringValue }
        precondition(names.count == 28 && Set(names).count == 28)

        let kicad = """
            (kicad_pcb (version 20260206) (generator "pcbnew")
              (footprint "Visible" (at 12 22 90)
                (property "Reference" "U1" (at 0 -2 90) (layer "F.SilkS")
                  (uuid "11111111-1111-4111-8111-111111111111") (effects (font (size 1 1) (thickness 0.15))))
                (fp_text user "ID=${REFERENCE}" (at 1 2 90) (layer "B.SilkS")
                  (effects (font (size 1 1) (thickness 0.15)) (justify mirror))))
              (footprint "Hidden" (at 15 25)
                (property "Reference" "U2" (at 0 -2) (layer "F.SilkS") (hide yes)))
              (footprint "Legacy" (at 16 26 180)
                (fp_text reference "U3" (at -1 2 180) (layer "B.SilkS")
                  (effects (font (size 1 1) (thickness 0.15)) (justify mirror))))
              (gr_rect (start 10 20) (end 30 50) (layer "Edge.Cuts")))
            """
        let (output, _) = try KiCadPanelEngine.panelize(data: Data(kicad.utf8), options: legacyLayoutOptions())
        let text = String(decoding: output, as: UTF8.self)
        func count(_ value: String) -> Int { text.components(separatedBy: value).count - 1 }
        precondition(count("(fp_text user \"U1\"") == 3)
        precondition(count("(fp_text user \"U3\"") == 3)
        precondition(count("(fp_text user \"U2\"") == 0, "Hidden references must stay hidden")
        precondition(count("(fp_text user \"ID=U1\"") == 3, "Reference variables must use the source spelling")
        precondition(count("(property \"Reference\" \"U1_R1C2\"") == 1)
        precondition(count("(at 0 -2 90)") == 7 && count("(at -1 2 180)") == 7)
        precondition(count("(justify mirror)") == 11)
        print(
            "PASS: original silk text, hidden/mirrored labels, moved EAGLE names, library lookup, values and unique component identities"
        )
    }
}
