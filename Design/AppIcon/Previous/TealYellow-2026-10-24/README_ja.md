# SwiftPCBPanelizerのアプリアイコン

前景のモチーフを接続された2枚の基板に絞ったセミフラットデザインです。配色はティール・温かい黄色・アイボリーの3系統です。太い配線と丸いパッドで基板を表し、2つの短いタブで面付けを表現しています。控えめなグラデーションと柔らかな影で奥行きを付けています。

## ファイル

- `SwiftPCBPanelizer.svg`：編集可能なベクターマスター。
- `SwiftPCBPanelizer-1024.png`：タイルの外側が透過した1024 × 1024ピクセルのPNGマスター。
- `SwiftPCBPanelizer-Dock-preview.png`：明暗2種類の壁紙にmacOSのDockを合成した画像。アイコンは40・64・100ピクセルの実寸で描画しています。
- `RenderIcon.swift`：AppKitとCore GraphicsでSVGとPNGを共通の形状から生成するスクリプト。
- `../../Resources/Assets.xcassets/AppIcon.appiconset`：16〜1024ピクセルのmacOS用全10サイズ（1x・2x）。
- `Previous/`：以前の画像を保管する制作履歴。アプリのリソースには含めません。

Xcodeのリソースビルドで、カタログからAppIcon.icnsとAssets.carを生成します。Debug・ReleaseともにAppIconを使用し、サイドバーにもアプリのアイコンを表示します。

## 再生成

macOSでプロジェクトのルートから実行します。

```sh
swift Design/AppIcon/RenderIcon.swift
```

SVG・各サイズのPNG・Dockの合成プレビューを生成します。スクリプト内の共通の形状や配色を変更すると、両形式に反映されます。デザイン変更時は、40・64・100ピクセルのプレビューを画像の原寸で確認してください。
