import SwiftUI
import AppKit

// MARK: - Shared Liquid Glass Chrome Helpers (Accessibility & Theme Aware)

/// Retain the action name for accessibility when a pane needs icon-only controls.
struct MarsActionLabelStyle: LabelStyle {
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View {
        if compact {
            Label(configuration).labelStyle(.iconOnly)
        } else {
            HStack(spacing: 5) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// Common selection treatment for the document, register and console tab strips.
struct MarsTabHighlight: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background(Color.primary.opacity(hovered ? 0.065 : selected ? 0.035 : 0))
            .overlay(alignment: .bottom) {
                Rectangle().fill(accent).frame(height: 2).opacity(selected ? 1 : 0)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovered)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MarsPaneTab: View {
    let title: String
    let workspace: MarsWorkspace
    let selected: Bool
    var symbol: String? = nil
    var unread: Bool = false
    var expand: Bool = false
    let action: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(selected ? workspace.activeTheme.accentColor : .secondary)
                }
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if unread {
                    Circle().fill(workspace.activeTheme.accentColor).frame(width: 6, height: 6)
                }
            }
            .font(.system(size: min(14, 12 * workspace.uiScale), weight: selected ? .semibold : .medium))
            .foregroundStyle(selected || hovered ? Color.primary : workspace.activeTheme.mutedTextColor)
            .padding(.horizontal, expand ? 3 : 12)
            .frame(maxWidth: expand ? .infinity : nil)
            .frame(height: 36 * workspace.uiScale)
            .modifier(MarsTabHighlight(selected: selected, hovered: hovered, accent: workspace.activeTheme.accentColor))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(unread ? "Unread" : "")
    }
}

/// A quiet, common surface for fixed pane headers. Floating controls retain native glass.
struct MarsGlassBarModifier: ViewModifier {
    let theme: MarsTheme
    let glassStyle: MarsGlassStyle
    var accentTint: Color? = nil
    var accentTintOpacity: Double = 0.0
    var topSpecular: Bool = true
    var bottomSpecular: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background {
                if !reduceTransparency { Rectangle().fill(.ultraThinMaterial) }
                theme.surfaceColor.opacity(reduceTransparency ? 1 : glassStyle.barTintOpacity)
                if let accentTint { accentTint.opacity(accentTintOpacity) }
            }
            .overlay(alignment: .top) {
                if topSpecular { Divider().opacity(contrast == .increased ? 1 : 0.55) }
            }
            .overlay(alignment: .bottom) {
                if bottomSpecular { Divider().opacity(contrast == .increased ? 1 : 0.55) }
            }
    }
}

/// Native macOS 26+ Liquid Glass surface for floating panels, callouts, and empty-state cards
/// with a specular rim highlight and automatic Reduce Transparency / Increase Contrast fallback.
struct MarsFloatingGlassModifier: ViewModifier {
    let theme: MarsTheme
    let glassStyle: MarsGlassStyle
    var cornerRadius: CGFloat = 12
    var tintColor: Color? = nil
    var tintOpacityOverride: Double? = nil
    var accentRim: Color? = nil
    var interactive: Bool = false
    var shadowRadius: CGFloat = 14
    var shadowY: CGFloat = 6

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let baseTint = tintColor ?? theme.surfaceColor
        let tintAlpha = tintOpacityOverride ?? glassStyle.floatingTintOpacity
        let strokeAlpha = contrast == .increased
            ? min(0.45, glassStyle.specularStrokeOpacity + 0.16)
            : glassStyle.specularStrokeOpacity
        let rimAccent = accentRim ?? theme.accentColor

        let rimGradient = LinearGradient(
            colors: [
                Color.white.opacity(strokeAlpha * 1.25),
                rimAccent.opacity(strokeAlpha * 1.15),
                Color.white.opacity(strokeAlpha * 0.35)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        Group {
            if reduceTransparency {
                content
                    .background(theme.elevatedColor, in: shape)
                    .overlay(
                        shape.fill(baseTint.opacity(tintColor == nil ? 0.0 : 0.14))
                            .allowsHitTesting(false)
                    )
            } else if interactive {
                content
                    .glassEffect(.regular.tint(baseTint.opacity(tintAlpha)).interactive(), in: shape)
            } else {
                content
                    .glassEffect(.regular.tint(baseTint.opacity(tintAlpha)), in: shape)
            }
        }
        .overlay(
            shape.strokeBorder(rimGradient, lineWidth: contrast == .increased ? 1.2 : 0.9)
                .allowsHitTesting(false)
        )
        .shadow(
            color: Color.black.opacity(reduceTransparency ? 0.40 : 0.42),
            radius: shadowRadius,
            x: 0,
            y: shadowY
        )
    }
}

/// Subtle ambient atmospheric glow behind chrome layers so native macOS Liquid Glass toolbars,
/// floating sidebars, and trailing inspectors refract rich theme color without hurting code contrast.
struct MarsAmbientAuraBackground: View {
    let theme: MarsTheme
    let glassStyle: MarsGlassStyle
    var includeSecondaryHue: Bool = true

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            theme.canvasColor
            if !reduceTransparency {
                let strength = glassStyle.ambientAuraOpacity
                RadialGradient(
                    colors: [
                        theme.accentColor.opacity(strength),
                        theme.accentColor.opacity(strength * 0.25),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.18, y: 0.0),
                    startRadius: 20,
                    endRadius: 520
                )
                if includeSecondaryHue {
                    RadialGradient(
                        colors: [
                            theme.labelColor.opacity(strength * 0.72),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.88, y: 0.08),
                        startRadius: 10,
                        endRadius: 460
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Reusable GPU-composited pulsing indicator dot (0% idle CPU when `isPulsing == false`).
struct MarsStatusPulseDot: View {
    let color: Color
    var size: CGFloat = 7
    var isPulsing: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var pulseActive: Bool = false

    var body: some View {
        ZStack {
            if isPulsing && !reduceMotion {
                Circle()
                    .fill(color.opacity(pulseActive ? 0.0 : 0.48))
                    .frame(width: size, height: size)
                    .scaleEffect(pulseActive ? 2.15 : 1.0)
                    .animation(
                        .easeOut(duration: 1.15).repeatForever(autoreverses: false),
                        value: pulseActive
                    )
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: isPulsing ? color.opacity(0.65) : .clear, radius: 3)
        }
        .frame(width: size + 2, height: size + 2)
        .onAppear {
            pulseActive = isPulsing && !reduceMotion
        }
        .onChange(of: isPulsing) { _, nowPulsing in
            pulseActive = nowPulsing && !reduceMotion
        }
        .onChange(of: reduceMotion) { _, reduced in
            pulseActive = isPulsing && !reduced
        }
    }
}

/// Small framed Liquid Glass icon badge for empty states, sheet headers, and callout banners.
struct MarsGlassIconBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 44
    var iconSize: CGFloat = 20
    var cornerRadius: CGFloat = 12

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if reduceTransparency {
                shape.fill(tint.opacity(0.18))
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.35), radius: 5, y: 1)
        }
        .frame(width: size, height: size)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.28), tint.opacity(0.45), Color.white.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        )
    }
}

/// Fast theme-colored Text view for MARS basic disassembly lines (e.g. `addi $8,$0,0x0000002a`).
struct MarsBasicInstructionText: View {
    let line: String
    let theme: MarsTheme
    let isCurrentPC: Bool

    var body: some View {
        Text(attributedLine)
    }

    private var attributedLine: AttributedString {
        var result = AttributedString()
        let tokens = MipsTokenHighlight.tokenizeBasicInstruction(line)
        for tok in tokens {
            var part = AttributedString(tok.text)
            switch tok.kind {
            case .opcode:
                part.foregroundColor = theme.opcodeColor
            case .register:
                part.foregroundColor = theme.registerColor
            case .number:
                part.foregroundColor = theme.numberColor
            case .punctuation:
                part.foregroundColor = isCurrentPC ? theme.textColor.opacity(0.72) : theme.mutedTextColor
            case .plain:
                part.foregroundColor = theme.textColor
            }
            result.append(part)
        }
        return result
    }
}

/// Shared Smart IDE Problems Popover used by both the editor diagnostic banner and the status bar.
struct MarsLiveProblemsPopoverView: View {
    @Bindable var workspace: MarsWorkspace
    let onDismiss: () -> Void

    @ViewState private var hoveredId: UUID? = nil
    @Environment(\.controlActiveState) private var controlActiveState

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * s) {
            HStack(spacing: 8) {
                Label("Live MIPS Problems", systemImage: "stethoscope")
                    .font(workspace.uiFont(13.5, weight: .semibold))
                let counts = workspace.liveDiagnosticCounts
                HStack(spacing: 5) {
                    if counts.errors > 0 {
                        Label("\(counts.errors)", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                    }
                    if counts.warnings > 0 {
                        Label("\(counts.warnings)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if counts.hints > 0 {
                        Label("\(counts.hints)", systemImage: "lightbulb.fill")
                            .foregroundStyle(.cyan)
                    }
                }
                .font(workspace.uiFont(10.5, weight: .semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.08), in: Capsule())

                Spacer()

                if !workspace.errors.isEmpty {
                    Button("Show Assembler Log") {
                        workspace.showConsole = true
                        workspace.activeConsoleTab = .messages
                        onDismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if workspace.liveDiagnostics.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No Static Issues Detected")
                            .font(workspace.uiFont(12.5, weight: .semibold))
                        Text("Smart IDE checks your MIPS source continuously as you type.")
                            .font(workspace.uiFont(11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(workspace.liveDiagnostics) { d in
                            let isHovered = (hoveredId == d.id)
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: d.severity.symbolName)
                                    .foregroundStyle(d.severity.color)
                                    .font(workspace.uiFont(11.5))
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("Ln \(d.line)")
                                            .font(workspace.monoFont(10.5, weight: .bold))
                                            .foregroundStyle(d.severity.color)
                                        Text(d.code)
                                            .font(workspace.monoFont(9.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 0.5)
                                            .background(Color.white.opacity(0.07), in: Capsule())
                                    }
                                    Text(d.message)
                                        .font(workspace.uiFont(11.5, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let tip = d.suggestion {
                                        Text(tip)
                                            .font(workspace.uiFont(10.5))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 6)
                                if d.replacementToken != nil {
                                    Button {
                                        workspace.mode = .edit
                                        workspace.requestQuickFix(d)
                                    } label: {
                                        Text("Fix")
                                            .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                                    }
                                    .buttonStyle(.glassProminent)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(9)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isHovered ? d.severity.color.opacity(0.14) : Color.white.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        isHovered ? d.severity.color.opacity(0.45) : Color.white.opacity(0.07),
                                        lineWidth: 0.75
                                    )
                            )
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                hoveredId = hovering ? d.id : (hoveredId == d.id ? nil : hoveredId)
                            }
                            .onTapGesture {
                                workspace.mode = .edit
                                workspace.activeDocument?.jumpTo(line: d.line)
                                onDismiss()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .frame(maxHeight: min(400, 290 * s))
            }
        }
        .padding(14)
        .frame(width: min(620, 470 * s))
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }
}

extension MarsTheme {
    /// Returns high-contrast ink for active prominent accent/glass buttons and native `.primary` when window is inactive.
    func prominentForeground(for activeState: ControlActiveState) -> Color {
        activeState == .inactive ? .primary : accentButtonForegroundColor
    }
}

extension View {
    func marsGlassBar(
        theme: MarsTheme,
        style: MarsGlassStyle,
        accentTint: Color? = nil,
        accentTintOpacity: Double = 0.0,
        topSpecular: Bool = true,
        bottomSpecular: Bool = false
    ) -> some View {
        modifier(
            MarsGlassBarModifier(
                theme: theme,
                glassStyle: style,
                accentTint: accentTint,
                accentTintOpacity: accentTintOpacity,
                topSpecular: topSpecular,
                bottomSpecular: bottomSpecular
            )
        )
    }

    func marsFloatingGlass(
        theme: MarsTheme,
        style: MarsGlassStyle,
        cornerRadius: CGFloat = 12,
        tintColor: Color? = nil,
        tintOpacityOverride: Double? = nil,
        accentRim: Color? = nil,
        interactive: Bool = false,
        shadowRadius: CGFloat = 14,
        shadowY: CGFloat = 6
    ) -> some View {
        modifier(
            MarsFloatingGlassModifier(
                theme: theme,
                glassStyle: style,
                cornerRadius: cornerRadius,
                tintColor: tintColor,
                tintOpacityOverride: tintOpacityOverride,
                accentRim: accentRim,
                interactive: interactive,
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }
}
