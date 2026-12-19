# SwiftPCBPanelizer app icon

The current icon is the single black-and-gold PCB from the upper-right **100px** example in the latest user-provided comparison sheet. The built-in image_gen tool isolated that design on a transparent background. It retains the central gold IC, connector pads, circuitry, pale continuous inner outline and dark rounded-square body. The four-board panel is archived.

## Files

- `Reference.jpg`: latest comparison sheet supplied by the user.
- `SwiftPCBPanelizer-source.png`: transparent 1254 × 1254 raster source returned by image_gen.
- `SwiftPCBPanelizer-1024.png`: 1024 × 1024 PNG master packaged for the app, without outer padding.
- `SwiftPCBPanelizer-Dock-preview.png`: actual 40, 64 and 100 pixel icons on light and dark macOS Dock mockups.
- `ImageEditPrompt.txt`: tool, input, exact editing prompt and packaging details.
- `RenderIcon.swift`: checked AppKit/Core Graphics packaging script with English, Japanese and German comments.
- `../../Resources/Assets.xcassets/AppIcon.appiconset`: all ten macOS 1x/2x slots, from 16 to 1024 pixels.
- `../../Resources/Assets.xcassets/PanelizerArtwork.imageset`: regular 512/1024 pixel image asset loaded directly for the sidebar and running Dock icon.
- `Previous/FourBoards-2026-10-24`: previous four-board design, source, renderer, documentation and complete icon catalog.
- `Previous/TealYellow-2026-10-24`: earlier teal/yellow vector design and its related files.

## Edge-to-edge packaging

The packaging script detects visible alpha bounds (alpha ≥ 16 out of 255), removes transparent outer padding and scales the result to each square slot. The selected source's visible bounds are 1211 × 1198 pixels. No external whitespace or shadow margin is added; the black body reaches all four canvas edges, while the rounded corner cutouts remain transparent. The preview uses the same cropped master as the app assets.

This design has a raster master. Debug and Release both use the AppIcon catalog for the file icon. The sidebar reads `PanelizerArtwork` directly, and the app delegate assigns the same image to `NSApplication.applicationIconImage` after launch. This keeps the running app independent of stale Finder/Launch Services icon caches.

## Regenerate

Run from the project root on macOS:

```sh
swift Design/AppIcon/RenderIcon.swift
```

This updates the 1024px master, all ten icon slots, the regular sidebar/Dock image asset and the Dock preview. Review the preview at its original pixel scale when replacing the source.
