import SwiftUI

/// The toolbar and Settings use the same preview, controls and persistence path.
struct CursorPreferencesView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var expanded = false
    @ViewState private var triggerToken = 0
    @ViewState private var triggerKind: CursorFXInteractivePreview.PreviewTriggerKind = .typeStep

    private var settings: MarsSettingsModel { workspace.settings }
    private var preset: MarsCursorPreset? { MarsCursorPreset.matching(settings) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CursorFXInteractivePreview(theme: workspace.activeTheme, settings: settings,
                                       triggerToken: triggerToken, triggerKind: triggerKind)
                .frame(height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel("Cursor preview. Click a position or use the preview buttons.")

            HStack(spacing: 8) {
                Text("Preview").foregroundStyle(.secondary)
                Spacer()
                Button("Type") { preview(.typeStep) }
                Button("Move") { preview(.move) }
                Button("Jump") { preview(.longJump) }
                Button("Return") { preview(.newlineSweep) }
            }
            .font(.callout)
            .controlSize(.small)
            .tint(.primary)

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Motion")
                    Picker("Motion preset", selection: Binding(
                        get: { preset },
                        set: { choice in
                            guard let choice else { return }
                            var updated = settings
                            choice.apply(to: &updated)
                            workspace.settings = updated
                            workspace.saveEditorPreferences()
                            preview(.move)
                        }
                    )) {
                        ForEach(MarsCursorPreset.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(Optional(item))
                        }
                        if preset == nil { Text("Custom").tag(nil as MarsCursorPreset?) }
                    }
                }
                GridRow {
                    Text("Shape")
                    Picker("Cursor shape", selection: preference(\.cursorStyle, preview: .move)) {
                        ForEach(MarsCursorStyle.allCases) { Text($0.shortLabel).tag($0) }
                    }
                }
                GridRow {
                    Text("Blink")
                    Picker("Cursor blink", selection: preference(\.cursorBlinkMode)) {
                        ForEach(MarsCursorBlinkMode.allCases) { Text($0.shortLabel).tag($0) }
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.regular)

            if reduceMotion {
                Label("Reduce Motion is on. The cursor stays steady.", systemImage: "accessibility")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            DisclosureGroup("Customize effects", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Cursor effects", isOn: preference(\.typingEffectsEnabled, preview: .move))
                    Group {
                        HStack {
                            Text("Glow")
                            Spacer()
                            Picker("Glow", selection: preference(\.cursorGlowIntensity)) {
                                ForEach(MarsCursorGlowIntensity.allCases) { Text($0.displayName).tag($0) }
                            }
                            .labelsHidden()
                        }
                        Toggle("Smooth movement", isOn: preference(\.smoothCursorEnabled, preview: .move))
                        HStack {
                            Toggle("Trail", isOn: preference(\.cursorTrailEnabled, preview: .move))
                            Spacer()
                            Picker("Trail style", selection: preference(\.cursorTrailStyle, preview: .move)) {
                                ForEach(MarsCursorTrailStyle.allCases) { Text($0.shortLabel).tag($0) }
                            }
                            .labelsHidden()
                            .disabled(!settings.cursorTrailEnabled)
                        }
                        .disabled(!settings.smoothCursorEnabled)
                        HStack {
                            Toggle("Keystrokes", isOn: preference(\.keystrokeGlowEnabled, preview: .typeStep))
                            Spacer()
                            Picker("Keystroke style", selection: preference(\.keystrokeFXStyle, preview: .typeStep)) {
                                ForEach(MarsKeystrokeFXStyle.allCases) { Text($0.shortLabel).tag($0) }
                            }
                            .labelsHidden()
                            .disabled(!settings.keystrokeGlowEnabled)
                        }
                        Toggle("Mark long jumps", isOn: preference(\.cursorJumpPingEnabled, preview: .longJump))
                        Toggle("Accent the active line", isOn: preference(\.activeLineGlowEnabled))
                        Toggle("Match syntax colors", isOn: preference(\.syntaxAdaptiveCaretEnabled, preview: .move))
                    }
                    .disabled(!settings.typingEffectsEnabled)
                }
                .padding(.top, 10)
                .padding(.leading, 14)
                .pickerStyle(.menu)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            }
        }
        .font(.system(size: 12.5))
    }

    private func preview(_ kind: CursorFXInteractivePreview.PreviewTriggerKind) {
        triggerKind = kind
        triggerToken &+= 1
    }

    private func preference<Value>(_ key: WritableKeyPath<MarsSettingsModel, Value>,
                                   preview kind: CursorFXInteractivePreview.PreviewTriggerKind? = nil) -> Binding<Value> {
        Binding(get: { workspace.settings[keyPath: key] }, set: { value in
            workspace.settings[keyPath: key] = value
            workspace.saveEditorPreferences()
            if let kind { preview(kind) }
        })
    }
}
