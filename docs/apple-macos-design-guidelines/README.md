# Official Apple macOS & Liquid Glass Design Documentation

This directory contains official design documentation and engineering guidance fetched directly from [Apple Developer](https://developer.apple.com) for modern macOS (macOS 26 Tahoe / macOS 27) and the **Liquid Glass** design system.

## Fetched Official Documents

| File | Official Source | Focus |
| --- | --- | --- |
| [adopting-liquid-glass.md](./adopting-liquid-glass.md) | `developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass` | Adopting Liquid Glass across toolbars, navigation, controls, sheets, windows, and icons |
| [liquid-glass-swiftui.md](./liquid-glass-swiftui.md) | `developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views` | `glassEffect(_:in:)`, `GlassEffectContainer`, `glassEffectID`, morphing & interactivity |
| [hig-materials.md](./hig-materials.md) | `developer.apple.com/design/human-interface-guidelines/materials` | Optical translucency, navigation vs. content layer separation, accessibility fallbacks |
| [hig-designing-for-macos.md](./hig-designing-for-macos.md) | `developer.apple.com/design/human-interface-guidelines/designing-for-macos` | Large display density, menu bar, keyboard-first workflows, window flexibility, personalization |
| [hig-app-icons.md](./hig-app-icons.md) | `developer.apple.com/design/human-interface-guidelines/app-icons` | Layered Liquid Glass icons, Icon Composer format, square unmasked geometry, Light/Dark/Clear/Tinted |
| [hig-windows.md](./hig-windows.md) | `developer.apple.com/design/human-interface-guidelines/windows` | Concentric window curvature, continuous resizing, title bars, safe areas |
| [hig-toolbars.md](./hig-toolbars.md) | `developer.apple.com/design/human-interface-guidelines/toolbars` | Grouped toolbar items, `ToolbarSpacer`, icon-only clusters, overflow, scroll edge effects |
| [hig-sidebars.md](./hig-sidebars.md) | `developer.apple.com/design/human-interface-guidelines/sidebars` | Floating Liquid Glass sidebars, top-level navigation hierarchy |
| [hig-split-views.md](./hig-split-views.md) | `developer.apple.com/design/human-interface-guidelines/split-views` | `NavigationSplitView` + trailing `.inspector(isPresented:)` fluid layouts |
| [hig-menus.md](./hig-menus.md) | `developer.apple.com/design/human-interface-guidelines/menus` | Standard macOS menu bar, SF Symbols menu icons, keyboard shortcuts |
| [hig-color.md](./hig-color.md) | `developer.apple.com/design/human-interface-guidelines/color` | Semantic system colors, Light/Dark/High-Contrast adaptation, judicious accent tinting |
| [hig-typography.md](./hig-typography.md) | `developer.apple.com/design/human-interface-guidelines/typography` | SF Pro hierarchy, SF Mono for code & hex addresses, tabular numerals |
| [hig-layout.md](./hig-layout.md) | `developer.apple.com/design/human-interface-guidelines/layout` | Concentric geometry, breathing room, generous row metrics, title-style section headers |
| [hig-accessibility.md](./hig-accessibility.md) | `developer.apple.com/design/human-interface-guidelines/accessibility` | VoiceOver labels, Reduce Transparency / Increase Contrast compatibility, full keyboard nav |

## Design Principles Applied in MARS for macOS

1. **Strict Navigation vs. Content Separation**: Liquid Glass is reserved exclusively for floating chrome — the window toolbar, `NavigationSplitView` sidebar, trailing `.inspector` registers column, floating execution/speed control pills (`GlassEffectContainer`), sheets, and popovers. Code editing, Text Segment disassembly, Data Segment hex tables, and Console I/O remain crisp, high-contrast content surfaces.
2. **Native System Components First**: Built natively in SwiftUI + AppKit against the macOS 27.2 SDK (`macOS 26.0+` deployment target) so toolbars, split views, menus, sheets, and controls automatically adopt Liquid Glass refraction, scroll edge effects (`.scrollEdgeEffectStyle`), and accessibility fallbacks.
3. **Grouped Liquid Glass Toolbar**: Logical `ToolbarItemGroup` clusters separated by `ToolbarSpacer(.fixed)` — Mode switcher (`Edit`/`Execute`), Assemble & Execution transport controls (Assemble, Go, Pause, Step, Backstep, Stop, Reset, Speed), and Utility actions (Dump Memory, Tools, Help, Console, Registers Inspector). Every icon includes tooltips and accessibility labels.
4. **Full macOS Menu Bar & Keyboard Ergonomics**: Supports standard macOS shortcuts (`⌘N`, `⌘O`, `⌘S`, `⌘F`, `⌘B`, `⌘R`, `⌘,`, `⌘D`, `⌘P`) alongside classic MARS function keys (`F1`, `F3`, `F5`, `F7`, `F8`, `F9`, `F11`, `F12`).
5. **Layered App Icon**: Custom 1024×1024 full-bleed square layered icon (both Icon Composer `.icon` bundle and Retina `.icns`) using overlapping geometric shapes with clean edges so macOS applies native squircle masking and Liquid Glass highlights.
