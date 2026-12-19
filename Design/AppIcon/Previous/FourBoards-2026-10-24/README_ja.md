# SwiftPCBPanelizerのアプリアイコン

現在のアイコンは、ユーザー提供の比較画像の右上にある、黒と金の4枚面付けパネルです。組み込みのimage_genツールでパネルを透過背景の単独画像に整えました。4枚の基板、金色の回路、明るい加工線、外周の破線を維持し、比較用の文字や壁紙はアイコンに含めません。

## ファイル

- `Reference.jpg`：ユーザー提供の元の比較画像。
- `SwiftPCBPanelizer-source.png`：image_genが出力した1254 × 1254ピクセルの透過PNG。
- `SwiftPCBPanelizer-1024.png`：アプリ用に整えた1024 × 1024ピクセルのPNGマスター。
- `SwiftPCBPanelizer-Dock-preview.png`：40・64・100ピクセルの実寸アイコンを、明暗の壁紙とmacOSのDockへ合成した確認画像。
- `ImageEditPrompt.txt`：使用ツール、入力、実際の画像編集指示、出力形式。
- `RenderIcon.swift`：AppKit / Core Graphicsによる、入出力チェック付きのサイズ展開・プレビュー生成スクリプト。元PNGを縮小し、絵柄の再生成はしません。
- `../../Resources/Assets.xcassets/AppIcon.appiconset`：16〜1024ピクセルのmacOS用全10スロット（1x・2x）。
- `Previous/TealYellow-2026-10-24`：以前のベクター画像・描画スクリプト・説明・アイコンカタログを保管した履歴。

現在のマスターはラスター画像です。以前のSVGは履歴へ移動し、今回のアイコンの生成には使用しません。Debug・ReleaseともにAppIconを使い、サイドバーにもアプリのアイコンが表示されます。

## 再生成

macOSでプロジェクトのルートから実行します。

```sh
swift Design/AppIcon/RenderIcon.swift
```

1024pxマスター・全10スロット・Dockプレビューを更新します。元画像を変更した際は、Dockプレビューを画像の原寸で確認してください。
