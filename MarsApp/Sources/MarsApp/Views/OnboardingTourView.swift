import SwiftUI
import AppKit

// MARK: - Interactive First-Launch macOS 27 Liquid Glass Onboarding Tour

public struct OnboardingTourOverlay: View {
    @Bindable var workspace: MarsWorkspace

    private var theme: MarsTheme { workspace.activeTheme }
    private var stepIndex: Int {
        get { workspace.onboardingStep }
        nonmutating set { workspace.onboardingStep = newValue }
    }

    private struct TourFeatureRow: Identifiable {
        let id = UUID()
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

    private let steps: [TourStep] = [
        TourStep(
            id: 0,
            eyebrow: "WELCOME TO MARS FOR MACOS",
            title: "MIPS Assembly & Runtime Simulator",
            summary: "Write, assemble, step through, and visualize 32-bit MIPS assembly natively on Apple Silicon — powered by the official MARS 4.5 engine with full instruction, syscall, memory, and tool compatibility.",
            pointerEdge: .centerWelcome,
            pointerLabel: "",
            features: [
                TourFeatureRow(symbol: "cpu", badge: "MARS 4.5", title: "100% Official MARS Compatibility", detail: "Supports all 155 basic & 388 pseudo-instructions, macros, syscalls (1–59), memory maps, and dump formats."),
                TourFeatureRow(symbol: "sparkles", badge: "Smart IDE", title: "VS Code-Style Live Bug Checks", detail: "Catches register typos, misaligned lw/sw, $zero writes, and missing labels in real time — or switch to Original MARS mode anytime."),
                TourFeatureRow(symbol: "bolt.fill", badge: "arm64", title: "Built for Apple Silicon & ProMotion", detail: "120Hz smooth cursor animations, incremental syntax highlighting, off-main-thread analysis, and GPU-accelerated hardware tools.")
            ]
        ),
        TourStep(
            id: 1,
            eyebrow: "STEP 1 OF 4 • EDITOR & SIDEBAR",
            title: "Code Editor, Smart IDE & Auto-Save",
            summary: "Manage files and tools in the left sidebar, open multiple tabs with starter templates (+), and choose between Smart IDE diagnostics or classic Original MARS suggestions.",
            pointerEdge: .topLeftEditor,
            pointerLabel: "Sidebar, Tabs, Smart IDE & Auto-Save pills",
            features: [
                TourFeatureRow(symbol: "sidebar.left", badge: "Left", title: "Project Files, Symbols & Breakpoints", detail: "Browse open tabs, open a project folder (⇧⌘O), jump to assembled labels, manage breakpoints, and launch hardware tools."),
                TourFeatureRow(symbol: "sparkles", badge: "Tab Bar", title: "Smart IDE vs. Original MARS", detail: "Click the mode pill on the right of the tab bar to toggle live squiggles & 1-click Quick Fixes vs. classic MARS completions."),
                TourFeatureRow(symbol: "checkmark.circle.fill", badge: "Tab Bar", title: "Auto-Save & Find/Replace", detail: "Enable Auto-Save to save opened files while typing. Press ⌘F for Find & Replace, ⌘L for Go to Line, or + for MIPS templates.")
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
                TourFeatureRow(symbol: "hammer.fill", badge: "F3 / ⌘B", title: "Assemble Current Program", detail: "Compiles your MIPS source into machine code and switches to the Execute debugger (errors link directly to the line)."),
                TourFeatureRow(symbol: "play.fill", badge: "F5 / ⌘R", title: "Go (Run), Pause (F9) & Stop (F11)", detail: "Run at unlimited speed or slow down with the Run Speed gauge to watch registers and memory animate instruction-by-instruction."),
                TourFeatureRow(symbol: "arrow.forward.to.line", badge: "F7 / F8", title: "Step Forward, Backstep & Reset (F12)", detail: "Step one instruction forward (F7), undo the last instruction with Backstep (F8), or reset memory and registers cleanly (F12).")
            ]
        ),
        TourStep(
            id: 3,
            eyebrow: "STEP 3 OF 4 • PERSONALIZATION",
            title: "UI Scale, Fonts, Dark Themes & Typing FX",
            summary: "Tailor the workspace to your screen and eyes without breaking layouts — every control lives one click away in the top-right toolbar.",
            pointerEdge: .topRightCustomize,
            pointerLabel: "Scale (AA 100%), Themes/FX Palette & Speed",
            features: [
                TourFeatureRow(symbol: "textformat.size", badge: "⌘+ / ⌘-", title: "Global UI Scale (85%–150%) & Font Picker", detail: "Click 'AA 100%' to scale the entire app cleanly and pick any installed macOS monospace font (SF Mono, JetBrains Mono, Menlo, etc.)."),
                TourFeatureRow(symbol: "paintpalette.fill", badge: "7 Dark", title: "All-Dark Liquid Glass Themes & Cursor FX", detail: "Switch between 7 dark themes, pick Bar / Pill / Block / Underline cursors, and toggle 120Hz smooth cursor, comet trail & keystroke glow."),
                TourFeatureRow(symbol: "gauge.with.dots.needle.67percent", badge: "Speed", title: "Live Simulation Speed Control", detail: "Slide from 0.05 inst/sec up to Max Speed to inspect animated execution, loops, and hardware displays in real time.")
            ]
        ),
        TourStep(
            id: 4,
            eyebrow: "STEP 4 OF 4 • DEBUGGING & HARDWARE TOOLS",
            title: "Registers, Memory, Console & Tools",
            summary: "Inspect every bit of the MIPS CPU, edit live memory or registers inline, and connect native macOS hardware simulators.",
            pointerEdge: .rightAndBottomDebug,
            pointerLabel: "Tools, Reference (F1), Registers & Console",
            features: [
                TourFeatureRow(symbol: "sidebar.right", badge: "⌥⌘I", title: "Live Registers Inspector (GPR, CP1, CP0)", detail: "View & edit $zero–$ra, pc/hi/lo, floating-point pairs + condition flags, and Coprocessor 0. Click the HEX/DEC pill anytime."),
                TourFeatureRow(symbol: "rectangle.bottomthird.inset.filled", badge: "⇧⌘Y", title: "MARS Messages & Interactive Run I/O", detail: "Read assembler logs, click errors to jump to source, and type stdin directly into Run I/O (or enable Popup Input in Settings)."),
                TourFeatureRow(symbol: "wrench.and.screwdriver", badge: "Tools", title: "7 Native Tools, Dump Memory & Help (F1)", detail: "Open Bitmap Display, Keyboard/Display MMIO, Digital Lab Sim, IEEE 754 Float, Stats, Cache Sim, Memory Visualizer, or classic MIPS X-Ray.")
            ]
        )
    ]

    private var currentStep: TourStep {
        steps[max(0, min(steps.count - 1, stepIndex))]
    }

    public var body: some View {
        ZStack {
            // Subtle dim backdrop so the real workspace stays visible beneath
            Color.black.opacity(0.46)
                .ignoresSafeArea()
                .onTapGesture {} // capture backdrop clicks intentionally

            // Contextual directional callout pill pointing toward the real UI area
            contextualPointerOverlay

            // Centered Frosted Liquid Glass Tour Card
            tourCard
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: stepIndex)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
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
                        .padding(.top, 14)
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
                    pointerPill(icon: "arrow.up.right", text: "Tools, Reference (F1) & Registers")
                        .padding(.trailing, 20)
                        .padding(.top, 12)
                }
                Spacer()
                HStack {
                    pointerPill(icon: "arrow.down", text: "Console Drawer (MARS Messages & Run I/O)")
                        .padding(.leading, 28)
                        .padding(.bottom, 18)
                    Spacer()
                }
            }
        }
    }

    private func pointerPill(icon: String, text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.accentColor)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.68)))
        )
        .overlay(
            Capsule()
                .strokeBorder(theme.accentColor.opacity(0.85), lineWidth: 1.4)
        )
        .shadow(color: theme.accentColor.opacity(0.38), radius: 12, y: 3)
    }

    private var tourCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(alignment: .top, spacing: 14) {
                if stepIndex == 0,
                   let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                   let nsImg = NSImage(contentsOf: iconURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 58, height: 58)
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
                    .frame(width: 52, height: 52)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(currentStep.eyebrow)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(theme.accentColor)
                    Text(currentStep.title)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(currentStep.summary)
                        .font(.system(size: 13))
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
                .help("Close Tour (replay anytime from Help → Welcome & Quick Tour)")
            }

            // Feature callout rows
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
                    .padding(11)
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

            // Footer: step dots + navigation controls
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(0..<steps.count, id: \.self) { idx in
                        Button {
                            stepIndex = idx
                        } label: {
                            Capsule()
                                .fill(idx == stepIndex ? theme.accentColor : Color.white.opacity(0.22))
                                .frame(width: idx == stepIndex ? 22 : 7, height: 7)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                if stepIndex == 0 {
                    Button("Skip Tour") {
                        workspace.completeOnboarding()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("Back") {
                        stepIndex = max(0, stepIndex - 1)
                    }
                    .buttonStyle(.bordered)
                }

                if stepIndex < steps.count - 1 {
                    Button {
                        stepIndex = min(steps.count - 1, stepIndex + 1)
                    } label: {
                        HStack(spacing: 4) {
                            Text(stepIndex == 0 ? "Start Quick Tour" : "Next")
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button {
                        workspace.completeOnboarding()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                            Text("Start Coding")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 2)
        }
        .padding(24)
        .frame(width: 590)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(theme.surfaceColor.opacity(0.76))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.26), theme.accentColor.opacity(0.35), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.25
                )
        )
        .shadow(color: Color.black.opacity(0.55), radius: 34, y: 14)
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
