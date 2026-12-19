# SwiftPCBPanelizer app icon

The current icon is the black-and-gold four-board panel from the upper-right example in the user-provided comparison sheet. The built-in image_gen tool isolated the panel on a transparent background. The design retains four circuit boards, gold circuitry, pale routed outlines and the dashed perimeter guide. Comparison captions and wallpaper are excluded from the app icon.

## Files

- `Reference.jpg`: original comparison sheet provided by the user.
- `SwiftPCBPanelizer-source.png`: transparent 1254 × 1254 raster source returned by image_gen.
- `SwiftPCBPanelizer-1024.png`: 1024 × 1024 PNG master packaged for the app.
- `SwiftPCBPanelizer-Dock-preview.png`: actual 40, 64 and 100 pixel icons in macOS Dock mockups on light and dark wallpaper.
- `ImageEditPrompt.txt`: tool, input, exact editing instructions and output details.
- `RenderIcon.swift`: checked AppKit/Core Graphics packaging and preview script. It resizes the source image; it does not generate a different design.
- `../../Resources/Assets.xcassets/AppIcon.appiconset`: all ten macOS 1x/2x slots, from 16 to 1024 pixels.
- `Previous/TealYellow-2026-10-24`: previous vector design, renderer, documentation and icon catalog retained as history.

This icon has a raster master. The previous SVG is archived and is not the source of the current design. Both Debug and Release use the AppIcon catalog; the sidebar uses the bundled app icon.

## Regenerate

Run from the project root on macOS:

```sh
swift Design/AppIcon/RenderIcon.swift
```

This updates the 1024px master, all ten icon slots and the Dock preview. Review the Dock preview at its original pixel scale when replacing the source.
