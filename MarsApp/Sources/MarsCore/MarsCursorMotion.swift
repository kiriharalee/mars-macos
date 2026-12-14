import Foundation

/// Presets change the effects only. The cursor shape, editor font and theme are independent.
public enum MarsCursorPreset: String, CaseIterable, Sendable {
    case classic = "Classic"
    case smooth = "Smooth"
    case vivid = "Vivid"

    public func apply(to settings: inout MarsSettingsModel) {
        settings.typingEffectsEnabled = self != .classic
        settings.smoothCursorEnabled = self != .classic
        settings.cursorBlinkMode = self == .classic ? .classicBlink : .smoothPulse
        settings.cursorGlowIntensity = self == .classic ? .off : self == .smooth ? .balanced : .vivid
        settings.cursorTrailEnabled = self != .classic
        settings.cursorTrailStyle = self == .vivid ? .elastic : .comet
        settings.keystrokeGlowEnabled = self != .classic
        settings.keystrokeFXStyle = self == .vivid ? .prism : .ember
        settings.activeLineGlowEnabled = self != .classic
        settings.cursorJumpPingEnabled = self != .classic
        settings.syntaxAdaptiveCaretEnabled = self == .vivid
    }

    public static func matching(_ settings: MarsSettingsModel) -> Self? {
        allCases.first { preset in
            var candidate = settings
            preset.apply(to: &candidate)
            return candidate == settings
        }
    }
}

/// A finite ease-out from the currently drawn cell. A new target can interrupt at any frame.
public struct MarsCursorMotion: Sendable {
    private let start: CGRect
    private let end: CGRect
    public let duration: CGFloat
    public let isJump: Bool

    public init(from start: CGRect, to end: CGRect) {
        self.start = start
        self.end = end
        let dx = abs(end.midX - start.midX)
        let dy = abs(end.midY - start.midY)
        let distance = hypot(dx, dy)
        let line = max(1, end.height)
        isJump = dy > 3 * line || distance > max(220, 12 * line)
        // Return and long jumps should never paint a diagonal streak across the source.
        let wrapsLine = dy > line * 0.5 && dx > line * 2
        duration = isJump || wrapsLine || distance < 0.5
            ? 0 : min(0.115, 0.046 + 0.016 * sqrt(distance / line))
    }

    public func cell(at elapsed: CGFloat) -> CGRect {
        guard elapsed < duration else { return end }
        guard elapsed > 0 else { return start }
        let remaining = 1 - elapsed / duration
        let t = 1 - remaining * remaining * remaining
        return CGRect(x: start.minX + (end.minX - start.minX) * t,
                      y: start.minY + (end.minY - start.minY) * t,
                      width: start.width + (end.width - start.width) * t,
                      height: start.height + (end.height - start.height) * t)
    }
}
