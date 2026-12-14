import SwiftUI
import AppKit

/// A self-contained walkthrough. Only Open Example creates a document.
public struct OnboardingTourOverlay: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @ViewState private var number = 42
    private var instruction: Int { workspace.tourInstruction }

    private var theme: MarsTheme { workspace.activeTheme }
    private var page: Int { workspace.onboardingStep }
    private var example: MipsTemplate { .tourExample(number: number) }
    private var instructions: [String] {
        example.code.split(separator: "\n").dropFirst(3).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var title: String {
        switch page {
        case 0: "Welcome to MARS"
        case 1: "Run your program"
        default: "Read the output"
        }
    }

    private var description: String {
        switch page {
        case 0: "Choose a number to print. Click Assemble in the toolbar (F3 or ⌘B) to turn your code into instructions and open Execute. Click any error in MARS Messages to find its line."
        case 1: "Click the green Run button (F5 or ⌘R) to finish the program. Try Step (F7) to execute one instruction and watch the registers change. Backstep (F8) undoes the last step."
        default: "The program printed \(number). In the workspace, output appears in Run I/O below the editor. Open the example to edit it, then assemble (F3) and run (F5) again."
        }
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea().onTapGesture {}
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon).resizable().frame(width: 34, height: 34)
                            .accessibilityHidden(true)
                    }
                    Text(title).font(.system(size: 21, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { workspace.completeOnboarding() } label: {
                        Image(systemName: "xmark").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.mutedTextColor)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close quick tour")
                    .help("Close the tour (Esc). Replay it from Help.")
                }

                Text(description)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.textColor.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 58, alignment: .topLeading)

                examplePane

                HStack(spacing: 14) {
                    ForEach(0..<3) { index in
                        Button { go(to: index) } label: {
                            Capsule()
                                .fill(index == page ? theme.accentColor : theme.mutedTextColor.opacity(0.42))
                                .frame(width: 20, height: 4)
                                .frame(height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Step \(index + 1) of 3")
                        .accessibilityAddTraits(index == page ? .isSelected : [])
                    }
                    Spacer()
                    if page == 0 {
                        Button("Skip Tour") { workspace.completeOnboarding() }
                            .buttonStyle(.plain)
                    } else {
                        Button("Back") { go(to: page - 1) }
                            .buttonStyle(.plain)
                            .keyboardShortcut(.leftArrow, modifiers: [])
                    }
                    Button {
                        if page == 2 { workspace.completeOnboarding() }
                        else { workspace.perform(page == 0 ? .assemble : .run) }
                    } label: {
                        Label(page == 0 ? "Assemble" : page == 1 ? "Run" : "Done",
                              systemImage: page == 0 ? "hammer.fill" : page == 1 ? "play.fill" : "checkmark")
                            .fontWeight(.medium)
                            .foregroundStyle(page == 1 ? Color.black : theme.prominentForeground(for: controlActiveState))
                            .frame(minWidth: 76)
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .tint(page == 1 ? Color.green : theme.accentColor)
                    .controlSize(.large)
                }
            }
            .padding(24)
            .frame(width: 496)
            .marsFloatingGlass(theme: theme, style: workspace.settings.glassStyle, cornerRadius: 20)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: page)
            .onKeyPress(.rightArrow) {
                go(to: min(2, page + 1))
                return .handled
            }
        }
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            if let win = NSApp.keyWindow, win.firstResponder is NSTextView {
                win.makeFirstResponder(nil)
            }
        }
    }

    private func go(to nextPage: Int) {
        workspace.onboardingStep = nextPage
    }

    private var examplePane: some View {
        VStack(spacing: 0) {
            HStack {
                if page == 0 {
                    Label("Practice · \(example.filename)", systemImage: "doc.text")
                    Spacer()
                    Picker("Number to print", selection: $number) {
                        ForEach([7, 42, 99], id: \.self) { Text("\($0)").tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 144)
                } else if page == 1 {
                    Label("Text Segment", systemImage: "cpu")
                    Spacer()
                    Button("Backstep") { workspace.perform(.backstep) }
                        .controlSize(.small)
                        .disabled(instruction == 0)
                    Button(instruction == instructions.count ? "Reset" : "Step") {
                        if instruction == instructions.count { workspace.perform(.reset) }
                        else { workspace.perform(.step) }
                    }
                    .controlSize(.small)
                    .help("Step through the example without running your program")
                } else {
                    Label("Run I/O", systemImage: "terminal")
                    Spacer()
                    Button("Open Example") {
                        workspace.newDocument(from: example)
                        workspace.completeOnboarding()
                    }
                    .controlSize(.small)
                    .disabled(workspace.executionState.running || workspace.isSimulatorCommandInFlight)
                    .help("Open \(example.filename) in a new editor tab")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(theme.elevatedColor)
            Divider()

            if page == 2 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(number)").font(.system(size: 18, weight: .medium, design: .monospaced))
                    Text("Program finished").foregroundStyle(theme.mutedTextColor)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(instructions.enumerated()), id: \.offset) { index, line in
                            let highlighted = page == 0 ? index == 0 : index == instruction
                            HStack(spacing: 10) {
                                if page == 1 && highlighted {
                                    Image(systemName: "arrowtriangle.right.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(theme.accentColor)
                                        .frame(width: 20)
                                        .accessibilityLabel("Next instruction")
                                } else {
                                    Text("\(index + 4)")
                                        .foregroundStyle(theme.mutedTextColor)
                                        .frame(width: 20)
                                }
                                MarsBasicInstructionText(line: line, theme: theme, isCurrentPC: highlighted)
                                Spacer(minLength: 0)
                                if page == 0 && index == 0 {
                                    Text("# number to print")
                                        .foregroundStyle(theme.commentColor)
                                        .padding(.trailing, 6)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 23)
                            .background(highlighted ? theme.accentColor.opacity(0.11) : .clear)
                        }
                    }
                    if page == 1 {
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Registers").font(.system(size: 12, weight: .medium))
                            register("$a0", value: instruction >= 1 ? number : 0, changed: instruction == 1)
                            register("$v0", value: instruction >= 4 ? 10 : instruction >= 2 ? 1 : 0, changed: instruction == 2 || instruction == 4)
                            if instruction >= 3 {
                                Text("Printed \(number)").foregroundStyle(theme.regChangeColor)
                            }
                        }
                        .padding(14)
                        .frame(width: 154, alignment: .leading)
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: instruction)
            }
        }
        .font(.system(size: 13, design: .monospaced))
        .frame(height: 178)
        .background(theme.canvasColor)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func register(_ name: String, value: Int, changed: Bool) -> some View {
        HStack {
            Text(name).foregroundStyle(theme.registerColor)
            Spacer()
            Text("\(value)").foregroundStyle(changed ? theme.regChangeColor : theme.textColor)
        }
    }
}
