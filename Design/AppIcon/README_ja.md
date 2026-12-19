# SwiftPCBPanelizerのアプリアイコン

最新のユーザー提供比較画像の、上段右 **100px** にある黒と金の単一基板デザインを使用しています。内蔵image_genで透過背景の単独アイコンに整えました。中央の金色IC、端子、配線、明るい連続した内側の外形線、黒い角丸の本体を維持しています。以前の4枚面付けパネルは保管しています。

## ファイル

- `Reference.jpg`: ユーザー提供の最新比較画像。
- `SwiftPCBPanelizer-source.png`: image_genが出力した1254 × 1254ピクセルの透過PNG原本。
- `SwiftPCBPanelizer-1024.png`: 外側の余白を除いた、アプリ用1024 × 1024ピクセルのマスターPNG。
- `SwiftPCBPanelizer-Dock-preview.png`: 明暗のmacOS Dockで40・64・100ピクセルの実寸を確認する画像。
- `ImageEditPrompt.txt`: 使用ツール、入力画像、編集プロンプト全文、サイズ展開の条件。
- `RenderIcon.swift`: 英語・日本語・ドイツ語のコメントを備えたAppKit/Core Graphicsのサイズ展開スクリプト。
- `../../Resources/Assets.xcassets/AppIcon.appiconset`: 16〜1024ピクセルのmacOS用1x/2x全10サイズ。
- `../../Resources/Assets.xcassets/PanelizerArtwork.imageset`: サイドバーと起動中のDockアイコンで直接読み込む、512/1024ピクセルの通常画像アセット。
- `Previous/FourBoards-2026-10-24`: 直前の4枚面付けデザイン、原本、スクリプト、説明書、アイコンセット一式。
- `Previous/TealYellow-2026-10-24`: さらに以前の青緑・黄色のベクターデザインと関連ファイル。

## 余白のないサイズ展開

アルファ値16以上（最大255）の可視領域を検出し、外側の透過余白を除いて各サイズの正方形に拡大縮小します。現在の原本の可視領域は1211 × 1198ピクセルです。外側の空白や影のための余白を加えず、黒い本体をキャンバスの四辺まで広げます。角丸部分の透過は保持します。Dock確認画像にもアプリ用素材と同じ余白除去済みマスターを使用します。

現在のデザインはラスター画像を原本とします。Debug・Releaseの両方でファイルアイコン用のAppIconカタログを使用します。サイドバーは`PanelizerArtwork`を直接読み込み、アプリのデリゲートは起動完了時に同じ画像を`NSApplication.applicationIconImage`へ設定します。起動中はFinderやLaunch Services側に残る古いアイコンキャッシュに依存しません。

## 再生成

macOSでプロジェクトのルートから実行してください。

```sh
swift Design/AppIcon/RenderIcon.swift
```

1024ピクセルのマスター、全10サイズ、サイドバー・Dock用の通常画像アセット、Dock確認画像を更新します。原本を変更した場合は、確認画像をピクセル等倍で確認してください。
