import SwiftUI
import AppKit

// MARK: - Interactive First-Launch macOS 26 Liquid Glass Onboarding Tour

public struct OnboardingTourOverlay: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.controlActiveState) private var controlActiveState

    private var theme: MarsTheme { workspace.activeTheme }
    private var glassStyle: MarsGlassStyle { workspace.settings.glassStyle }
    private var stepIndex: Int {
        get { workspace.onboardingStep }
        nonmutating set { workspace.onboardingStep = newValue }
    }

    private struct TourFeatureRow: Identifiable {
        var id: String { title }
        let symbol: String
        let badge: String?
        let title: String
        let detail: String
    }

    private struct TourStep {
        let id: Int
        let eyebrow: String
        let title: String
        let summary: String
        let pointerEdge: PointerLocation
        let pointerLabel: String
        let features: [TourFeatureRow]
    }

    private enum PointerLocation {
        case centerWelcome
        case topLeftEditor
        case topCenterTransport
        case topRightCustomize
        case rightAndBottomDebug
    }

    private static let steps: [TourStep] = [
        TourStep(
            id: 0,
            eyebrow: "WELCOME TO MARS FOR MACOS",
            title: "MIPS Assembly & Runtime Simulator",
            summary: "Write, assemble, step through, and visualize 32-bit MIPS assembly natively on Apple Silicon — powered by the official MARS 4.5 engine with zero external Java dependencies.",
            pointerEdge: .centerWelcome,
            pointerLabel: "",
            features: [
                TourFeatureRow(symbol: "cpu", badge: "MARS 4.5", title: "100% Official MARS Compatibility", detail: "Supports all 155 basic & 388 pseudo-instructions, macros, syscalls (1–60), memory maps, dump formats, and classic Java tools — with a self-contained bundled runtime."),
                TourFeatureRow(symbol: "sparkles", badge: "Smart IDE", title: "Live Bug Checks & Classic Tab Autocomplete", detail: "Catches register typos, misaligned lw/sw, $zero writes, and stack issues in real time, with inline cursor suggestions you accept via Tab."),
                TourFeatureRow(symbol: "bolt.fill", badge: "arm64", title: "Built for Apple Silicon & ProMotion", detail: "GPU-accelerated cursor animations with 0% idle CPU, incremental syntax highlighting, off-main-thread analysis, and live hardware tools.")
            ]
        ),
        TourStep(
            id: 1,
            eyebrow: "STEP 1 OF 4 • EDITOR & SIDEBAR",
            title: "Code Editor, Smart IDE & Auto-Save",
            summary: "Manage files and tools in the left sidebar, open multiple tabs with starter templates (+), and press Tab to accept the best inline suggestion.",
            pointerEdge: .topLeftEditor,
            pointerLabel: "Sidebar, Tabs, Smart IDE & Auto-Save pills",
            features: [
                TourFeatureRow(symbol: "sidebar.left", badge: "Left", title: "Project Files, Symbols & Breakpoints", detail: "Browse open tabs, drag-and-drop .asm files or folders, jump to assembled labels, manage breakpoints, and launch hardware tools."),
                TourFeatureRow(symbol: "sparkles", badge: "Tab ⇥", title: "Classic Inline Autocomplete & Quick Fixes", detail: "Type any opcode, directive, $register, or label and press Tab to insert the top match — or switch between Smart IDE and Original MARS anytime."),
                TourFeatureRow(symbol: "checkmark.circle.fill", badge: "⌘/ • ⌘F", title: "Auto-Save, Toggle Comment & Find/Replace", detail: "Auto-save keeps files synced cleanly. Use ⌘/ to comment lines, Tab/Shift-Tab to indent blocks, ⌘F for Find & Replace, and ⌘L for Go to Line.")
            ]
        ),
        TourStep(
            id: 2,
            eyebrow: "STEP 2 OF 4 • TOOLBAR TRANSPORT",
            title: "Assemble, Run, Step & Backstep",
            summary: "The Liquid Glass toolbar at the top controls your entire MIPS edit-and-debug cycle — with both macOS shortcuts and classic MARS function keys.",
            pointerEdge: .topCenterTransport,
            pointerLabel: "Edit / Execute Switch & Execution Transport",
            features: [
                TourFeatureRow(symbol: "hammer.fill", badge: "F3 / ⌘B", title: "Assemble Current Program", detail: "Compiles your MIPS source into machine code and switches to the Execute debugger while preserving your editor Undo history and scroll position."),
                TourFeatureRow(symbol: "play.fill", badge: "F5 / ⌘R", title: "Go (Run), Pause (⌥⌘P / F9) & Stop (⌘. / F11)", detail: "Run at unlimited speed or slow down with the Run Speed gauge to watch registers, memory, and hardware tools update live."),
                TourFeatureRow(symbol: "arrow.forward.to.line", badge: "F7 / F8", title: "Step Forward, Backstep & Reset (⇧⌘R / F12)", detail: "Step one instruction forward (F7), undo the last instruction with Backstep (F8), or reset memory and registers cleanly (F12).")
            ]
        ),
        TourStep(
            id: 3,
            eyebrow: "STEP 3 OF 4 • PERSONALIZATION",
            title: "Theme Studio, Fonts, Scale & Typing FX",
            summary: "Pick a dark theme preview, tweak any syntax or surface color in Theme Studio, or create your own custom themes from scratch.",
            pointerEdge: .topRightCustomize,
            pointerLabel: "Scale (⌘= / ⌘-), Theme Selector & Speed",
            features: [
                TourFeatureRow(symbol: "paintpalette.fill", badge: "Custom", title: "Theme Selector & Live Theme Studio", detail: "Preview themes with real code thumbnails, adjust any built-in color with 1-click Reset, or create, duplicate, and share custom JSON themes."),
                TourFeatureRow(symbol: "textformat.size", badge: "⌘= / ⌘-", title: "Global UI Scale (85%–150%) & Font Picker", detail: "Scale the entire workspace cleanly and pick any installed macOS monospace font (SF Mono, JetBrains Mono, Fira Code, Menlo, etc.)."),
                TourFeatureRow(symbol: "gauge.with.dots.needle.67percent", badge: "Speed", title: "Live Simulation Speed Control", detail: "Slide from 0.05 inst/sec up to Max Speed to inspect animated execution, loops, and hardware displays in real time.")
            ]
        ),
        TourStep(
            id: 4,
            eyebrow: "STEP 4 OF 4 • DEBUGGING & HARDWARE TOOLS",
            title: "Registers, Memory, Console & Tools",
            summary: "Inspect every bit of the MIPS CPU, jump to labels or registers in memory, edit values inline, and connect native macOS hardware simulators.",
            pointerEdge: .rightAndBottomDebug,
            pointerLabel: "Tools, Reference (F1) & Registers",
            features: [
                TourFeatureRow(symbol: "sidebar.right", badge: "⌥⌘I", title: "Live Registers Inspector (GPR, CP1, CP0)", detail: "View ABI role hints, edit $zero–$ra, float/double pairs & condition flags, and see decoded CP0 exception causes at a glance."),
                TourFeatureRow(symbol: "rectangle.bottomthird.inset.filled", badge: "⇧⌘Y", title: "MARS Messages & Interactive Run I/O", detail: "Click assembler errors to jump directly to source, copy output in one click, and type stdin directly into Run I/O (or Popup Input sheets)."),
                TourFeatureRow(symbol: "wrench.and.screwdriver", badge: "Tools", title: "7 Native Tools, Dump Memory & Help (F1)", detail: "Open live Bitmap Display, MMIO Keyboard/Display, Digital Lab Sim, Single/Double IEEE 754 Float, Stats, Cache Sim, Memory Visualizer, or classic MARS tools.")
            ]
        )
    ]

    private var currentStep: TourStep {
        Self.steps[max(0, min(Self.steps.count - 1, stepIndex))]
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                // Subtle dim backdrop so the real workspace stays visible beneath
                Color.black.opacity(0.46)
                    .ignoresSafeArea()
                    .onTapGesture {} // capture backdrop clicks intentionally

                // Contextual directional callout pill pointing toward the real UI area
                contextualPointerOverlay

                // Centered Native Liquid Glass Tour Card with vertical clearance for pills
                tourCard(maxWidth: min(590, max(360, geo.size.width - 48)), maxHeight: max(360, geo.size.height - 136))
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: stepIndex)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            if let win = NSApp.keyWindow, win.firstResponder is NSTextView {
                win.makeFirstResponder(nil)
            }
        }
    }

    @ViewBuilder
    private var contextualPointerOverlay: some View {
        switch currentStep.pointerEdge {
        case .centerWelcome:
            EmptyView()
        case .topLeftEditor:
            VStack {
                HStack {
                    pointerPill(icon: "arrow.up.left", text: currentStep.pointerLabel)
                        .padding(.leading, 24)
                        .padding(.top, 12)
                    Spacer()
                }
                Spacer()
            }
        case .topCenterTransport:
            VStack {
                pointerPill(icon: "arrow.up", text: currentStep.pointerLabel)
                    .padding(.top, 12)
                Spacer()
            }
        case .topRightCustomize:
            VStack {
                HStack {
                    Spacer()
                    pointerPill(icon: "arrow.up.right", text: currentStep.pointerLabel)
                        .padding(.trailing, 140)
                        .padding(.top, 12)
                }
                Spacer()
            }
        case .rightAndBottomDebug:
            VStack {
                HStack {
                    Spacer()
                    pointerPill(icon: "arrow.up.right", text: currentStep.pointerLabel)
                        .padding(.trailing, 20)
                        .padding(.top, 12)
                }
                Spacer()
                HStack {
                    pointerPill(icon: "arrow.down", text: "Console Drawer (MARS Messages & Run I/O)")
                        .padding(.leading, 28)
                        .padding(.bottom, 14)
                    Spacer()
                }
            }
        }
    }

    private func pointerPill(icon: String, text: String) -> some View {
        let label = HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.accentColor)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)

        return Group {
            if reduceTransparency {
                label.background(theme.elevatedColor, in: Capsule())
            } else {
                label.glassEffect(.regular.tint(theme.surfaceColor.opacity(glassStyle.floatingTintOpacity)), in: Capsule())
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), theme.accentColor.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(color: theme.accentColor.opacity(0.24), radius: 12, y: 4)
    }

    private func tourCard(maxWidth: CGFloat, maxHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(alignment: .top, spacing: 14) {
                if stepIndex == 0,
                   let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                   let nsImg = NSImage(contentsOf: iconURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .shadow(color: theme.accentColor.opacity(0.35), radius: 12, y: 4)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.accentColor.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.accentColor.opacity(0.45), lineWidth: 1)
                            )
                        Image(systemName: stepHeaderSymbol)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                    }
                    .frame(width: 50, height: 50)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(currentStep.eyebrow)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(theme.accentColor)
                    Text(currentStep.title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(currentStep.summary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Button {
                    workspace.completeOnboarding()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close Tour")
                .help("Close Tour (Esc — replay anytime from Help → Welcome & Quick Tour)")
            }

            // Feature callout rows (scrollable on compact windows so pointer pills never overlap)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 9) {
                    ForEach(currentStep.features) { feat in
                        HStack(alignment: .top, spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(theme.accentColor.opacity(0.14))
                                Image(systemName: feat.symbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.accentColor)
                            }
                            .frame(width: 34, height: 34)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Text(feat.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    if let badge = feat.badge {
                                        Text(badge)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(theme.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(theme.accentColor.opacity(0.16), in: Capsule())
                                    }
                                }
                                Text(feat.detail)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.white.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                        )
                    }
                }
            }
            .frame(maxHeight: max(180, maxHeight - 190))

            // Footer: step dots + navigation controls
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(0..<Self.steps.count, id: \.self) { idx in
                        Button {
                            stepIndex = idx
                        } label: {
                            Capsule()
                                .fill(idx == stepIndex ? theme.accentColor : Color.white.opacity(0.24))
                                .frame(width: idx == stepIndex ? 22 : 7, height: 7)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Go to step \(idx + 1) of \(Self.steps.count)")
                        .accessibilityValue(idx == stepIndex ? "Current step" : "")
                    }
                }

                Spacer()

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if stepIndex == 0 {
                            Button("Skip Tour") {
                                workspace.completeOnboarding()
                            }
                            .buttonStyle(.glass)
                        } else {
                            Button("Back") {
                                stepIndex = max(0, stepIndex - 1)
                            }
                            .buttonStyle(.glass)
                            .keyboardShortcut(.leftArrow, modifiers: [])
                        }

                        if stepIndex < Self.steps.count - 1 {
                            Button {
                                stepIndex = min(Self.steps.count - 1, stepIndex + 1)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(stepIndex == 0 ? "Start Quick Tour" : "Next")
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                }
                                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                            }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                            .background(
                                Button("") {
                                    stepIndex = min(Self.steps.count - 1, stepIndex + 1)
                                }
                                .keyboardShortcut(.rightArrow, modifiers: [])
                                .opacity(0)
                                .frame(width: 0, height: 0)
                                .allowsHitTesting(false)
                            )
                        } else {
                            Button {
                                workspace.completeOnboarding()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                    Text("Start Coding")
                                }
                                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                            }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(22)
        .frame(width: maxWidth)
        .marsFloatingGlass(
            theme: theme,
            style: glassStyle,
            cornerRadius: 22,
            shadowRadius: 34,
            shadowY: 14
        )
    }

    private var stepHeaderSymbol: String {
        switch stepIndex {
        case 1: return "chevron.left.forwardslash.chevron.right"
        case 2: return "play.circle.fill"
        case 3: return "paintpalette.fill"
        case 4: return "cpu.fill"
        default: return "sparkles"
        }
    }
}
