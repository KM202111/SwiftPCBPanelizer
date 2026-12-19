# SwiftPCBPanelizer app icon

A semi-flat icon with two connected circuit boards as its only foreground motifs. The palette uses three color families: teal, warm yellow and ivory. Broad traces and rounded pads identify the boards, while two short attachment tabs convey panelization. Gentle gradients and soft shadows add depth.

## Files

- `SwiftPCBPanelizer.svg`: editable vector master.
- `SwiftPCBPanelizer-1024.png`: 1024 × 1024 PNG master with transparency outside the tile.
- `SwiftPCBPanelizer-Dock-preview.png`: macOS Dock mockups on light and dark wallpaper, with the icon rendered at actual 40, 64 and 100 pixel sizes.
- `RenderIcon.swift`: shared SVG geometry and PNG renderer using AppKit and Core Graphics.
- `../../Resources/Assets.xcassets/AppIcon.appiconset`: all ten macOS 1x/2x icon slots, from 16 to 1024 pixels.
- `Previous/`: earlier artwork retained as design history, excluded from app resources.

The Xcode resource build phase compiles the catalog into AppIcon.icns and Assets.car. Both Debug and Release use AppIcon. The sidebar displays the application's bundled icon.

## Regenerate

From the project root on macOS:

```sh
swift Design/AppIcon/RenderIcon.swift
```

The script creates the SVG, renders each PNG directly at its required size, and creates the Dock preview. Edit the shared geometry and palette in the script to update both formats. Inspect the 40, 64 and 100 pixel previews at their original image scale when changing the design.
