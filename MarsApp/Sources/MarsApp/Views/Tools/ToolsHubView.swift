import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers

public struct ToolsHubView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var selectedSection: ToolsSidebarItem = .native(.bitmapDisplay)

    enum ToolsSidebarItem: Hashable, Identifiable {
        case native(NativeToolKind)
        case classicHub

        var id: String {
            switch self {
            case .native(let k): return "native:\(k.rawValue)"
            case .classicHub: return "classic-hub"
            }
        }
    }

    private struct MaxSpeedPollKey: Hashable {
        let running: Bool
        let isMaxSpeed: Bool
        let anyVisualToolConnected: Bool
    }

    private var anyVisualToolConnected: Bool {
        workspace.bitmapConnected
            || workspace.mmioConnected
            || workspace.digitalLabConnected
            || workspace.cacheConnected
            || workspace.memVisConnected
            || selectedSection == .native(.instructionStats)
    }

    private var maxSpeedPollKey: MaxSpeedPollKey {
        MaxSpeedPollKey(
            running: workspace.executionState.running,
            isMaxSpeed: workspace.runSpeedIndex > MarsRunSpeed.interactionLimit,
            anyVisualToolConnected: anyVisualToolConnected
        )
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $selectedSection) {
                Section("Native Liquid Glass Tools") {
                    ForEach(NativeToolKind.allCases) { kind in
                        HStack(spacing: 6) {
                            Label(kind.sidebarTitle, systemImage: kind.symbolName)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if workspace.isToolConnected(kind) {
                                MarsStatusPulseDot(
                                    color: .green,
                                    size: 6,
                                    isPulsing: workspace.executionState.running
                                )
                            }
                        }
                        .tag(ToolsSidebarItem.native(kind))
                    }
                }
                Section("Classic MARS Tools") {
                    Label("Classic MARS Tools", systemImage: "sparkles.rectangle.stack")
                        .lineLimit(1)
                        .tag(ToolsSidebarItem.classicHub)
                }
            }
            .listStyle(.sidebar)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .navigationSplitViewColumnWidth(min: 225, ideal: 245, max: 300)
        } detail: {
            Group {
                switch selectedSection {
                case .native(.bitmapDisplay):
                    BitmapDisplayToolView(workspace: workspace)
                case .native(.keyboardDisplay):
                    KeyboardDisplayMMIOToolView(workspace: workspace)
                case .native(.digitalLabSim):
                    DigitalLabSimToolView(workspace: workspace)
                case .native(.floatRepresentation):
                    FloatRepresentationToolView(workspace: workspace)
                case .native(.instructionStats):
                    InstructionStatsToolView(workspace: workspace)
                case .native(.cacheSimulator):
                    CacheSimulatorToolView(workspace: workspace)
                case .native(.memoryVisualization):
                    MemoryVisualizationToolView(workspace: workspace)
                case .classicHub:
                    ClassicToolsLauncherView(workspace: workspace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                MarsAmbientAuraBackground(theme: workspace.activeTheme, glassStyle: workspace.settings.glassStyle)
                    .backgroundExtensionEffect()
            }
        }
        .frame(minWidth: 860, minHeight: 580)
        .preferredColorScheme(.dark)
        .tint(workspace.activeTheme.accentColor)
        .onAppear {
            if let requested = workspace.activeNativeTool {
                selectedSection = .native(requested)
            }
        }
        .onChange(of: workspace.activeNativeTool) { _, newValue in
            if let requested = newValue, selectedSection != .native(requested) {
                selectedSection = .native(requested)
            }
        }
        .onChange(of: selectedSection) { _, newSection in
            switch newSection {
            case .native(let kind):
                if workspace.activeNativeTool != kind {
                    workspace.activeNativeTool = kind
                }
            case .classicHub:
                if workspace.activeNativeTool != nil {
                    workspace.activeNativeTool = nil
                }
            }
        }
        .task(id: maxSpeedPollKey) {
            guard maxSpeedPollKey.running
                    && maxSpeedPollKey.isMaxSpeed
                    && maxSpeedPollKey.anyVisualToolConnected else {
                return
            }
            while !Task.isCancelled {
                await workspace.refreshActiveToolsIfConnected(onlyIfDirty: true, force: true)
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }
    }
}

// MARK: - 1. Bitmap Display Tool

struct BitmapDisplayToolView: View {
    @Bindable var workspace: MarsWorkspace
    private let unitSizes = [1, 2, 4, 8, 16, 32]
    private let displaySizes = [64, 128, 256, 512, 1024]

    private struct HoveredPixel: Equatable {
        let x: Int
        let y: Int
        let address: Int
        let rgbHex: UInt32
    }

    @ViewState private var hoveredPixel: HoveredPixel? = nil
    @ViewState private var exportError: String? = nil

    private var gridCols: Int { max(1, workspace.bitmapDisplayWidth / max(1, workspace.bitmapUnitWidth)) }
    private var gridRows: Int { max(1, workspace.bitmapDisplayHeight / max(1, workspace.bitmapUnitHeight)) }
    private var totalUnits: Int { gridCols * gridRows }

    private var memoryWarningText: String? {
        if let w = workspace.bitmapMemoryWarning, !w.isEmpty {
            return w + " Try increasing Unit Width or Unit Height."
        }
        if totalUnits > 262_144 {
            return "Bitmap size (\(gridCols)×\(gridRows) = \(totalUnits) units) exceeds the 262,144-unit limit. Increase Unit Width or Unit Height to prevent truncation."
        }
        return nil
    }

    private var baseOptions: [(String, Int)] {
        let mm = workspace.executionState.memoryMap
        return deduplicatedBaseOptions([
            ("$gp", mm.globalPointer),
            (".data", mm.dataBase),
            ("static data", mm.dataSegmentBase),
            ("heap", mm.heapBase),
            (".extern", mm.externBase)
        ])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bitmap Display")
                        .font(.title3.weight(.semibold))
                    Text("Live 24-bit RGB framebuffer (\(gridCols)×\(gridRows) units from \(MarsFormat.hex32(workspace.bitmapBaseAddress)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            exportPNG()
                        } label: {
                            Label("Export PNG", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.glass)
                        .disabled(workspace.bitmapCGImage == nil)

                        Button("Clear") {
                            workspace.bitmapCGImage = nil
                            workspace.bitmapPixels = []
                            hoveredPixel = nil
                        }
                        .buttonStyle(.glass)
                        .disabled(workspace.bitmapCGImage == nil && workspace.bitmapPixels.isEmpty)

                        Button {
                            Task { await workspace.refreshActiveToolsIfConnected(onlyIfDirty: false, force: true) }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.glass)
                        .disabled(!workspace.bitmapConnected)

                        Button {
                            workspace.bitmapConnected.toggle()
                            Task { await workspace.syncToolConfiguration() }
                        } label: {
                            Label(workspace.bitmapConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.bitmapConnected ? "bolt.slash.fill" : "bolt.fill")
                        }
                        .buttonStyle(.glassProminent)
                        .tint(workspace.bitmapConnected ? .orange : .accentColor)
                    }
                }
            }
            .padding(16)
            .background(.bar)

            if let warn = memoryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warn)
                        .font(.caption)
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.14))
            }

            if let err = exportError {
                HStack(spacing: 8) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { exportError = nil }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.14))
            }

            Divider()

            HStack(spacing: 0) {
                // Canvas viewport + hover pixel inspector
                VStack(spacing: 0) {
                    GeometryReader { geo in
                        let availW = max(120, geo.size.width - 32)
                        let availH = max(120, geo.size.height - 32)
                        let aspect = CGFloat(max(1, workspace.bitmapDisplayWidth)) / CGFloat(max(1, workspace.bitmapDisplayHeight))
                        let fittedW = min(availW, availH * aspect)
                        let fittedH = max(1, fittedW / aspect)

                        ZStack {
                            Rectangle()
                                .fill(Color.black)

                            if let cgImage = workspace.bitmapCGImage {
                                Image(decorative: cgImage, scale: 1.0)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: fittedW, height: fittedH)
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "squareshape.split.3x3")
                                        .font(.largeTitle)
                                        .foregroundStyle(.white.opacity(0.4))
                                    Text(workspace.bitmapConnected ? "Waiting for pixel writes…" : "Click \"Connect to MIPS\" to stream framebuffer memory")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 16)
                                }
                            }
                        }
                        .frame(width: fittedW, height: fittedH)
                        .overlay(
                            Rectangle()
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                        )
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let col = min(gridCols - 1, max(0, Int((loc.x / fittedW) * CGFloat(gridCols))))
                                let row = min(gridRows - 1, max(0, Int((loc.y / fittedH) * CGFloat(gridRows))))
                                let offset = row * gridCols + col
                                let addr = workspace.bitmapBaseAddress &+ (offset &* 4)
                                let rgb = pixelRGBHex(col: col, row: row)
                                hoveredPixel = HoveredPixel(x: col, y: row, address: addr, rgbHex: rgb)
                            case .ended:
                                hoveredPixel = nil
                            }
                        }
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()

                    // Hover Pixel Inspector Bar
                    HStack(spacing: 14) {
                        if let px = hoveredPixel {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Color(hex: px.rgbHex))
                                    .frame(width: 14, height: 14)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.3), lineWidth: 0.75)
                                    )
                                Text("Unit (\(px.x), \(px.y))")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            }
                            Text("Addr: \(MarsFormat.hex32(px.address))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text("Color: \(MarsTheme.hexString(px.rgbHex))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        } else {
                            Label("Hover over the framebuffer to inspect unit coordinates, MIPS address, and RGB hex color.", systemImage: "eyedropper")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(workspace.bitmapDisplayWidth)×\(workspace.bitmapDisplayHeight) px")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.bar)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Settings panel
                Form {
                    Section("Geometry") {
                        Picker("Unit Width (px)", selection: $workspace.bitmapUnitWidth) {
                            ForEach(unitSizes, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker("Unit Height (px)", selection: $workspace.bitmapUnitHeight) {
                            ForEach(unitSizes, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker("Display Width (px)", selection: $workspace.bitmapDisplayWidth) {
                            ForEach(displaySizes, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker("Display Height (px)", selection: $workspace.bitmapDisplayHeight) {
                            ForEach(displaySizes, id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                    Section("Base Address") {
                        Picker("Base Address", selection: $workspace.bitmapBaseAddress) {
                            ForEach(baseOptions, id: \.1) { item in
                                Text(item.0).tag(item.1)
                            }
                        }
                        .labelsHidden()
                    }
                }
                .formStyle(.grouped)
                .frame(width: 270)
                .onChange(of: workspace.bitmapUnitWidth) { _, _ in syncIfConnected() }
                .onChange(of: workspace.bitmapUnitHeight) { _, _ in syncIfConnected() }
                .onChange(of: workspace.bitmapDisplayWidth) { _, _ in syncIfConnected() }
                .onChange(of: workspace.bitmapDisplayHeight) { _, _ in syncIfConnected() }
                .onChange(of: workspace.bitmapBaseAddress) { _, _ in syncIfConnected() }
            }
        }
    }

    private func pixelRGBHex(col: Int, row: Int) -> UInt32 {
        guard let cg = workspace.bitmapCGImage,
              col >= 0, col < cg.width,
              row >= 0, row < cg.height,
              let provider = cg.dataProvider,
              let cfData = provider.data else {
            return 0
        }
        let length = CFDataGetLength(cfData)
        let bytesPerRow = cg.bytesPerRow
        let offset = row * bytesPerRow + col * 4
        guard offset + 2 < length, let ptr = CFDataGetBytePtr(cfData) else {
            return 0
        }
        let r = UInt32(ptr[offset])
        let g = UInt32(ptr[offset + 1])
        let b = UInt32(ptr[offset + 2])
        return (r << 16) | (g << 8) | b
    }

    private func exportPNG() {
        guard let cg = workspace.bitmapCGImage else { return }
        exportError = nil
        Task { @MainActor in
            let panel = NSSavePanel()
            panel.title = "Export Bitmap Display as PNG"
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "mars_bitmap_\(gridCols)x\(gridRows).png"
            let response: NSApplication.ModalResponse
            if let win = NSApp.keyWindow {
                response = await panel.beginSheetModal(for: win)
            } else {
                response = await panel.begin()
            }
            guard response == .OK, let url = panel.url else { return }
            let rep = NSBitmapImageRep(cgImage: cg)
            guard let data = rep.representation(using: .png, properties: [:]) else {
                exportError = "Failed to encode framebuffer as PNG."
                return
            }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                exportError = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func syncIfConnected() {
        guard workspace.bitmapConnected else { return }
        Task { await workspace.syncToolConfiguration() }
    }
}

// MARK: - 2. Keyboard & Display MMIO Simulator

struct KeyboardDisplayMMIOToolView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var keyCaptureFocused: Bool = false
    @ViewState private var lastSentDescription: String = ""

    private var mmioBase: Int { workspace.executionState.memoryMap.mmioBase }
    private var t: TelemetrySnapshot { workspace.executionState.telemetry }

    private var rxReady: Bool { (t.mmioRxCtrl & 1) != 0 }
    private var rxIE: Bool { (t.mmioRxCtrl & 2) != 0 }
    private var txReady: Bool { (t.mmioTxCtrl & 1) != 0 }
    private var txIE: Bool { (t.mmioTxCtrl & 2) != 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keyboard & Display MMIO Simulator")
                        .font(.title3.weight(.semibold))
                    Text("RX: \(MarsFormat.hex32(mmioBase))/\(MarsFormat.hex32(mmioBase + 4))  •  TX: \(MarsFormat.hex32(mmioBase + 8))/\(MarsFormat.hex32(mmioBase + 12))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Clear") {
                            workspace.clearMMIODisplay()
                        }
                        .buttonStyle(.glass)

                        Button("Reset") {
                            workspace.resetTools(scope: "mmio")
                            lastSentDescription = ""
                        }
                        .buttonStyle(.glass)

                        Button {
                            workspace.mmioConnected.toggle()
                            Task { await workspace.syncToolConfiguration() }
                        } label: {
                            Label(workspace.mmioConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.mmioConnected ? "bolt.slash.fill" : "bolt.fill")
                        }
                        .buttonStyle(.glassProminent)
                        .tint(workspace.mmioConnected ? .orange : .accentColor)
                    }
                }
            }
            .padding(16)
            .background(.bar)

            Divider()

            // Live MMIO Control Register Status Bar
            HStack(spacing: 10) {
                mmioStatusPill("RX Ready", active: rxReady, color: .green)
                mmioStatusPill("RX IE", active: rxIE, color: .blue)
                Divider().frame(height: 14)
                mmioStatusPill("TX Ready", active: txReady, color: .green)
                mmioStatusPill("TX IE", active: txIE, color: .blue)
                Spacer()
                if !lastSentDescription.isEmpty {
                    Text("Last key: \(lastSentDescription)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.03))

            Divider()

            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DISPLAY (Transmitter Output)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(workspace.mmioDisplayText.isEmpty ? "Transmitted characters written to \(MarsFormat.hex32(mmioBase + 12)) appear here." : workspace.mmioDisplayText)
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .foregroundStyle(workspace.mmioDisplayText.isEmpty ? Color.green.opacity(0.45) : Color.green)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .textSelection(.enabled)
                                Color.clear
                                    .frame(height: 1)
                                    .id("mmio-display-bottom")
                            }
                        }
                        .onChange(of: workspace.mmioDisplayText) { _, _ in
                            proxy.scrollTo("mmio-display-bottom", anchor: .bottom)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("KEYBOARD (Direct Keystroke Injection into \(MarsFormat.hex32(mmioBase + 4)))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ZStack {
                            MMIOKeyCaptureView(
                                isEnabled: workspace.mmioConnected,
                                isFocused: $keyCaptureFocused,
                                onKeyByte: { byte, label in
                                    workspace.sendMMIOKey(byte)
                                    lastSentDescription = label
                                }
                            )

                            HStack(spacing: 8) {
                                Image(systemName: keyCaptureFocused ? "keyboard.fill" : "cursorarrow.click")
                                    .foregroundStyle(
                                        !workspace.mmioConnected
                                            ? Color.secondary
                                            : (keyCaptureFocused ? workspace.activeTheme.accentColor : Color.secondary)
                                    )
                                Text(
                                    !workspace.mmioConnected
                                        ? "Connect to MIPS first to send keystrokes"
                                        : (keyCaptureFocused
                                            ? "Listening for keys… (Backspace, Tab, Enter, Esc, Delete, Ctrl+A–Z)"
                                            : "Click here & type to send keys…")
                                )
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(keyCaptureFocused && workspace.mmioConnected ? .primary : .secondary)
                                Spacer()
                                if keyCaptureFocused && workspace.mmioConnected {
                                    Text("FOCUSED")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(workspace.activeTheme.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(workspace.activeTheme.accentColor.opacity(0.18), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .allowsHitTesting(false)
                        }
                        .frame(height: 36)
                        .background(
                            Color(nsColor: .textBackgroundColor).opacity(workspace.mmioConnected ? 0.9 : 0.45),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    keyCaptureFocused && workspace.mmioConnected
                                        ? workspace.activeTheme.accentColor
                                        : Color.white.opacity(0.16),
                                    lineWidth: keyCaptureFocused && workspace.mmioConnected ? 1.8 : 1
                                )
                        )

                        Button("Enter (0x0A)") {
                            workspace.sendMMIOKey(0x0A)
                            lastSentDescription = "Enter (0x0A)"
                        }
                        .buttonStyle(.bordered)
                        .disabled(!workspace.mmioConnected)

                        Button("Esc (0x1B)") {
                            workspace.sendMMIOKey(0x1B)
                            lastSentDescription = "Esc (0x1B)"
                        }
                        .buttonStyle(.bordered)
                        .disabled(!workspace.mmioConnected)
                    }
                }
            }
            .padding(16)
        }
    }

    private func mmioStatusPill(_ title: String, active: Bool, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(active ? color : Color.white.opacity(0.2))
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(active ? color : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((active ? color : Color.white).opacity(active ? 0.14 : 0.05), in: Capsule())
    }
}

private struct MMIOKeyCaptureView: NSViewRepresentable {
    let isEnabled: Bool
    @Binding var isFocused: Bool
    let onKeyByte: (Int, String) -> Void

    func makeNSView(context: Context) -> MMIOKeyCaptureNSView {
        let view = MMIOKeyCaptureNSView()
        view.isEnabled = isEnabled
        view.onKeyByte = onKeyByte
        view.onFocusChange = { focused in
            DispatchQueue.main.async {
                if self.isFocused != focused {
                    self.isFocused = focused
                }
            }
        }
        return view
    }

    func updateNSView(_ nsView: MMIOKeyCaptureNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onKeyByte = onKeyByte
        if !isEnabled, nsView.window?.firstResponder === nsView {
            nsView.window?.makeFirstResponder(nil)
        }
    }
}

private final class MMIOKeyCaptureNSView: NSView {
    var isEnabled: Bool = false
    var onKeyByte: ((Int, String) -> Void)?
    var onFocusChange: ((Bool) -> Void)?

    override var acceptsFirstResponder: Bool { isEnabled }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else {
            super.keyDown(with: event)
            return
        }

        // Let Cmd shortcuts pass through to macOS menus
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }

        // Ctrl+A through Ctrl+Z -> 0x01...0x1A
        if event.modifierFlags.contains(.control),
           let raw = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first,
           raw.value >= 97 && raw.value <= 122 {
            let code = Int(raw.value - 96)
            let letter = String(raw).uppercased()
            onKeyByte?(code, String(format: "Ctrl+%@ (0x%02X)", letter, code))
            return
        }

        switch event.keyCode {
        case 51: // Backspace / Delete
            onKeyByte?(0x08, "Backspace (0x08)")
            return
        case 48: // Tab
            onKeyByte?(0x09, "Tab (0x09)")
            return
        case 36, 76: // Return / Numpad Enter
            onKeyByte?(0x0A, "Enter (0x0A)")
            return
        case 53: // Escape
            onKeyByte?(0x1B, "Esc (0x1B)")
            return
        case 117: // Forward Delete
            onKeyByte?(0x7F, "Delete (0x7F)")
            return
        default:
            break
        }

        if let chars = event.characters {
            for scalar in chars.unicodeScalars {
                let v = scalar.value
                if v == 0x7F {
                    onKeyByte?(0x08, "Backspace (0x08)")
                } else if v == 0x0D || v == 0x0A {
                    onKeyByte?(0x0A, "Enter (0x0A)")
                } else if v == 0x09 {
                    onKeyByte?(0x09, "Tab (0x09)")
                } else if v == 0x1B {
                    onKeyByte?(0x1B, "Esc (0x1B)")
                } else if v >= 0x20 && v <= 0x7E {
                    let ch = String(scalar)
                    onKeyByte?(Int(v), String(format: "'%@' (0x%02X)", ch, v))
                }
            }
        }
    }
}

// MARK: - 3. Digital Lab Sim (7-Segment Displays + 4x4 Hex Keypad)

struct DigitalLabSimToolView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var pressedKey: Int? = nil

    private let keys = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
    private var mmioBase: Int { workspace.executionState.memoryMap.mmioBase }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Digital Lab Sim")
                        .font(.title3.weight(.semibold))
                    Text("7-Seg Right: \(MarsFormat.hex32(mmioBase + 0x10)) • Left: \(MarsFormat.hex32(mmioBase + 0x11)) • Keypad: \(MarsFormat.hex32(mmioBase + 0x12))/\(MarsFormat.hex32(mmioBase + 0x14)) • Counter: \(MarsFormat.hex32(mmioBase + 0x13))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Reset") {
                            pressedKey = nil
                            workspace.resetTools(scope: "digitalLab")
                        }
                        .buttonStyle(.glass)

                        Button {
                            workspace.digitalLabConnected.toggle()
                            if !workspace.digitalLabConnected {
                                if pressedKey != nil {
                                    workspace.pressDigitalLabKey(-1)
                                }
                                pressedKey = nil
                            }
                            Task { await workspace.syncToolConfiguration() }
                        } label: {
                            Label(workspace.digitalLabConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.digitalLabConnected ? "bolt.slash.fill" : "bolt.fill")
                        }
                        .buttonStyle(.glassProminent)
                        .tint(workspace.digitalLabConnected ? .orange : .accentColor)
                    }
                }
            }
            .padding(16)
            .background(.bar)

            Divider()

            HStack(spacing: 32) {
                // Dual 7-segment display panel
                VStack(spacing: 14) {
                    Text("7-Segment LED Displays")
                        .font(.headline)
                    HStack(spacing: 24) {
                        SevenSegmentDigitView(mask: workspace.executionState.telemetry.sevenSegLeft)
                        SevenSegmentDigitView(mask: workspace.executionState.telemetry.sevenSegRight)
                    }
                    .padding(24)
                    .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.red.opacity(0.25), lineWidth: 1))

                    HStack(spacing: 20) {
                        Text(String(format: "Left: 0x%02X", workspace.executionState.telemetry.sevenSegLeft))
                        Text(String(format: "Right: 0x%02X", workspace.executionState.telemetry.sevenSegRight))
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                }

                // 4x4 Hexadecimal Keypad
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Text("Hexadecimal Keypad")
                            .font(.headline)
                        if let pk = pressedKey {
                            Text("Key \(keys[pk]) Latched")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.16), in: Capsule())
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 10), count: 4), spacing: 10) {
                        ForEach(0..<16, id: \.self) { idx in
                            let isLatched = (pressedKey == idx)
                            Button {
                                if isLatched {
                                    pressedKey = nil
                                    workspace.pressDigitalLabKey(-1)
                                } else {
                                    pressedKey = idx
                                    workspace.pressDigitalLabKey(idx)
                                }
                            } label: {
                                Text(keys[idx])
                                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(isLatched ? .white : .primary)
                                    .frame(width: 58, height: 52)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(isLatched ? Color.green.opacity(0.75) : Color.white.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(isLatched ? Color.green : Color.white.opacity(0.16), lineWidth: isLatched ? 2 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!workspace.digitalLabConnected)
                        }
                    }

                    Button("Release Key") {
                        pressedKey = nil
                        workspace.pressDigitalLabKey(-1)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!workspace.digitalLabConnected || pressedKey == nil)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        }
    }
}

struct SevenSegmentDigitView: View {
    let mask: Int

    nonisolated private func seg(_ bit: Int) -> Color {
        (mask & (1 << bit)) != 0 ? Color.red : Color.red.opacity(0.11)
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let t: CGFloat = 10
            let leftPad: CGFloat = 12
            let rightX: CGFloat = w - 24
            let topPad: CGFloat = 12

            func drawH(_ y: CGFloat, bit: Int) {
                let r = CGRect(x: leftPad + t * 0.5, y: y - t / 2, width: rightX - leftPad - t, height: t)
                ctx.fill(Path(roundedRect: r, cornerRadius: t / 2), with: .color(seg(bit)))
            }
            func drawV(_ x: CGFloat, topY: CGFloat, height: CGFloat, bit: Int) {
                let r = CGRect(x: x - t / 2, y: topY, width: t, height: height)
                ctx.fill(Path(roundedRect: r, cornerRadius: t / 2), with: .color(seg(bit)))
            }

            let halfH = (h - topPad * 2 - t) / 2
            drawH(topPad, bit: 0)                                         // a (top)
            drawV(rightX, topY: topPad + 3, height: halfH - 4, bit: 1)    // b (top-right)
            drawV(rightX, topY: topPad + halfH + t / 2 + 2, height: halfH - 4, bit: 2) // c (bot-right)
            drawH(h - topPad, bit: 3)                                     // d (bottom)
            drawV(leftPad, topY: topPad + halfH + t / 2 + 2, height: halfH - 4, bit: 4) // e (bot-left)
            drawV(leftPad, topY: topPad + 3, height: halfH - 4, bit: 5)   // f (top-left)
            drawH(h / 2, bit: 6)                                          // g (middle)

            // Decimal point (bit 7) cleanly placed beside segment d
            let dp = CGRect(x: w - 12, y: h - topPad - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: dp), with: .color(seg(7)))
        }
        .frame(width: 106, height: 150)
    }
}

// MARK: - 4. Floating Point Representation (IEEE 754 Single & Double Bit Inspector)

struct FloatRepresentationToolView: View {
    @Bindable var workspace: MarsWorkspace

    private enum PrecisionMode: String, CaseIterable, Identifiable {
        case single = "Single (32-bit)"
        case double = "Double (64-bit)"
        var id: String { rawValue }
    }

    @ViewState private var precision: PrecisionMode = .single
    @ViewState private var selectedReg: Int = 0
    @ViewState private var liveSync: Bool = false

    @ViewState private var bits32: UInt32 = 0x40490FDB
    @ViewState private var bits64: UInt64 = 0x400921FB54442D18

    @ViewState private var decimalInput: String = "3.1415927"
    @ViewState private var hexInput: String = "0x40490fdb"
    @ViewState private var decimalError: String? = nil
    @ViewState private var hexError: String? = nil

    private var effectiveRegIndex: Int {
        precision == .double ? (selectedReg & ~1) : selectedReg
    }

    private var registerDisplayName: String {
        if precision == .double {
            let even = effectiveRegIndex
            return "$f\(even)/$f\(even + 1)"
        }
        return "$f\(selectedReg)"
    }

    private var signBit: Int {
        precision == .single ? Int((bits32 >> 31) & 1) : Int((bits64 >> 63) & 1)
    }

    private var rawExponent: Int {
        precision == .single ? Int((bits32 >> 23) & 0xFF) : Int((bits64 >> 52) & 0x7FF)
    }

    private var exponentBias: Int { precision == .single ? 127 : 1023 }
    private var maxExponent: Int { precision == .single ? 255 : 2047 }

    private var rawFraction64: UInt64 {
        precision == .single ? UInt64(bits32 & 0x7F_FFFF) : (bits64 & 0x000F_FFFF_FFFF_FFFF)
    }

    private var isZero: Bool { rawExponent == 0 && rawFraction64 == 0 }
    private var isSubnormal: Bool { rawExponent == 0 && rawFraction64 != 0 }
    private var isInfinity: Bool { rawExponent == maxExponent && rawFraction64 == 0 }
    private var isNaN: Bool { rawExponent == maxExponent && rawFraction64 != 0 }

    private var isQuietNaN: Bool {
        guard isNaN else { return false }
        if precision == .single {
            return (bits32 & 0x0040_0000) != 0
        } else {
            return (bits64 & 0x0008_0000_0000_0000) != 0
        }
    }

    private var nanPayloadHex: String {
        if precision == .single {
            let payload = bits32 & 0x003F_FFFF
            return String(format: "0x%06X", payload)
        } else {
            let payload = bits64 & 0x0007_FFFF_FFFF_FFFF
            return String(format: "0x%013llX", payload)
        }
    }

    private var fullSignificandDisplay: String {
        if isInfinity { return "Infinity (no significand)" }
        if isNaN {
            return "\(isQuietNaN ? "qNaN" : "sNaN") payload \(nanPayloadHex)"
        }
        let bitCount = precision == .single ? 23 : 52
        let lead = (rawExponent == 0) ? "0" : "1"
        var fracBits = ""
        fracBits.reserveCapacity(bitCount)
        for shift in stride(from: bitCount - 1, through: 0, by: -1) {
            fracBits.append(((rawFraction64 >> shift) & 1) == 1 ? "1" : "0")
        }
        if precision == .double {
            let trimmed = fracBits.replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            let shown = trimmed.isEmpty ? "0" : String(trimmed.prefix(28)) + (trimmed.count > 28 ? "…" : "")
            return "\(lead).\(shown)₂"
        }
        return "\(lead).\(fracBits)₂"
    }

    private var formattedValueDisplay: String {
        if isNaN {
            return isQuietNaN ? "qNaN (payload \(nanPayloadHex))" : "sNaN (payload \(nanPayloadHex))"
        }
        if isInfinity {
            return signBit == 0 ? "+Infinity" : "-Infinity"
        }
        if isZero {
            return signBit == 0 ? "+0.0" : "-0.0"
        }
        if precision == .single {
            return "\(Float(bitPattern: bits32))"
        } else {
            return "\(Double(bitPattern: bits64))"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Floating Point Representation (IEEE 754)")
                        .font(.title3.weight(.semibold))
                    Text("Toggle bits live, inspect normal/subnormal significands & NaN payloads, and sync with Coprocessor 1.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Picker("Precision", selection: $precision) {
                    ForEach(PrecisionMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .background(.bar)

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("Reg")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if precision == .single {
                        Picker("Register", selection: $selectedReg) {
                            ForEach(0..<32, id: \.self) { i in
                                Text("$f\(i)").tag(i)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 82)
                    } else {
                        Picker("Register Pair", selection: Binding(
                            get: { effectiveRegIndex },
                            set: { selectedReg = $0 & ~1 }
                        )) {
                            ForEach(Array(stride(from: 0, to: 32, by: 2)), id: \.self) { i in
                                Text("$f\(i)/$f\(i + 1)").tag(i)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 112)
                    }
                }

                Toggle("Live Sync", isOn: $liveSync)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("Automatically mirror \(registerDisplayName) whenever MIPS execution steps.")

                Spacer()

                Button("Load \(registerDisplayName)") {
                    loadFromRegister()
                }
                .buttonStyle(.glass)

                Button("Write to \(registerDisplayName)") {
                    writeToRegister()
                }
                .buttonStyle(.glassProminent)
                .disabled(workspace.executionState.running || !workspace.executionState.assembled)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Quick Presets Row
                    HStack(spacing: 6) {
                        Text("Presets")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        presetButton("+0.0") { applyPreset(single: 0x0000_0000, double: 0x0000_0000_0000_0000) }
                        presetButton("-0.0") { applyPreset(single: 0x8000_0000, double: 0x8000_0000_0000_0000) }
                        presetButton("1.0") { applyPreset(single: 0x3F80_0000, double: 0x3FF0_0000_0000_0000) }
                        presetButton("π") { applyPreset(single: 0x4049_0FDB, double: 0x4009_21FB_5444_2D18) }
                        presetButton("+Inf") { applyPreset(single: 0x7F80_0000, double: 0x7FF0_0000_0000_0000) }
                        presetButton("-Inf") { applyPreset(single: 0xFF80_0000, double: 0xFFF0_0000_0000_0000) }
                        presetButton("qNaN") { applyPreset(single: 0x7FC0_0000, double: 0x7FF8_0000_0000_0000) }
                        presetButton("Min Subnormal") { applyPreset(single: 0x0000_0001, double: 0x0000_0000_0000_0001) }
                        Spacer()
                    }

                    // Decimal & Hex Input Fields with inline validation
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Decimal Value").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            TextField("Float / nan / inf", text: $decimalInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13.5, design: .monospaced))
                                .onSubmit { commitDecimalInput() }
                                .onChange(of: decimalInput) { _, _ in decimalError = nil }
                            if let err = decimalError {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(precision == .single ? "32-bit Hexadecimal" : "64-bit Hexadecimal")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField(precision == .single ? "0x00000000" : "0x0000000000000000", text: $hexInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13.5, design: .monospaced))
                                .onSubmit { commitHexInput() }
                                .onChange(of: hexInput) { _, _ in hexError = nil }
                            if let err = hexError {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }

                    // Interactive Bit Grid (32-bit or 64-bit)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            Label("Sign (1 bit)", systemImage: "circle.fill").foregroundStyle(.red)
                            Label(
                                precision == .single ? "Exponent (8 bits, bias 127)" : "Exponent (11 bits, bias 1023)",
                                systemImage: "circle.fill"
                            ).foregroundStyle(.blue)
                            Label(
                                precision == .single ? "Fraction / Mantissa (23 bits)" : "Fraction / Mantissa (52 bits)",
                                systemImage: "circle.fill"
                            ).foregroundStyle(.green)
                        }
                        .font(.caption.weight(.medium))

                        if precision == .single {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 16), spacing: 6) {
                                ForEach((0..<32).reversed(), id: \.self) { bitIndex in
                                    let isOn = ((bits32 >> bitIndex) & 1) == 1
                                    let color: Color = bitIndex == 31 ? .red : (bitIndex >= 23 ? .blue : .green)
                                    bitToggleCell(index: bitIndex, isOn: isOn, color: color) {
                                        setBits32(bits32 ^ (1 << bitIndex))
                                    }
                                }
                            }
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 16), spacing: 6) {
                                ForEach((0..<64).reversed(), id: \.self) { bitIndex in
                                    let isOn = ((bits64 >> bitIndex) & 1) == 1
                                    let color: Color = bitIndex == 63 ? .red : (bitIndex >= 52 ? .blue : .green)
                                    bitToggleCell(index: bitIndex, isOn: isOn, color: color) {
                                        setBits64(bits64 ^ (1 << bitIndex))
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // Formula Breakdown Cards
                    HStack(spacing: 14) {
                        statCard(title: "Sign", value: signBit == 0 ? "+1 (0)" : "-1 (1)", color: .red)
                        statCard(
                            title: "Exponent",
                            value: rawExponent == 0
                                ? (isZero ? "Zero (raw 0)" : "Subnormal (2^\(1 - exponentBias))")
                                : (rawExponent == maxExponent
                                    ? (isInfinity ? "Infinity (raw \(maxExponent))" : "\(isQuietNaN ? "qNaN" : "sNaN") (raw \(maxExponent))")
                                    : "2^\(rawExponent - exponentBias) (raw \(rawExponent))"),
                            color: .blue
                        )
                        statCard(
                            title: "IEEE 754 Value",
                            value: formattedValueDisplay,
                            color: workspace.activeTheme.accentColor
                        )
                    }

                    // Full Significand / NaN Payload Card
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(isNaN ? "NaN Classification & Payload" : "Full Significand (\(isSubnormal ? "Subnormal — implicit 0" : (isZero ? "Zero" : "Normal — implicit 1")))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(
                                precision == .single
                                    ? String(format: "Fraction Hex: 0x%06X", UInt32(rawFraction64))
                                    : String(format: "Fraction Hex: 0x%013llX", rawFraction64)
                            )
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        }
                        Text(fullSignificandDisplay)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.green)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(20)
            }
        }
        .onChange(of: selectedReg) { _, _ in
            loadFromRegister()
        }
        .onChange(of: precision) { _, newMode in
            if newMode == .double {
                selectedReg = selectedReg & ~1
            }
            if !workspace.executionState.cp1.isEmpty {
                loadFromRegister()
            } else {
                syncInputsFromCurrentBits()
            }
        }
        .onChange(of: workspace.executionState.cp1) { _, _ in
            if liveSync {
                loadFromRegister()
            }
        }
        .onChange(of: liveSync) { _, enabled in
            if enabled {
                loadFromRegister()
            }
        }
    }

    private func bitToggleCell(index: Int, isOn: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("\(index)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(isOn ? "1" : "0")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(isOn ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isOn ? color : color.opacity(0.14))
                    )
            }
        }
        .buttonStyle(.plain)
    }

    private func presetButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private func applyPreset(single: UInt32, double: UInt64) {
        if precision == .single {
            setBits32(single)
        } else {
            setBits64(double)
        }
    }

    private func loadFromRegister() {
        let regIdx = effectiveRegIndex
        guard let r = workspace.executionState.cp1.first(where: { $0.number == regIdx }) else { return }
        if precision == .single {
            setBits32(UInt32(bitPattern: Int32(truncatingIfNeeded: r.rawInt)))
        } else {
            if case .success(let val64) = MarsFormat.parseHex64Strict(r.doubleRawHex) {
                setBits64(val64)
            } else {
                let lo = UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: r.rawInt)))
                let hiRaw = workspace.executionState.cp1.first(where: { $0.number == regIdx + 1 })?.rawInt ?? 0
                let hi = UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: hiRaw)))
                setBits64((hi << 32) | lo)
            }
        }
    }

    private func writeToRegister() {
        let regIdx = effectiveRegIndex
        if precision == .single {
            let hex = String(format: "0x%08x", bits32)
            Task { await workspace.updateRegister(bank: "cp1_float", id: regIdx, valueString: hex) }
        } else {
            let hex = String(format: "0x%016llx", bits64)
            Task { await workspace.updateRegister(bank: "cp1_double", id: regIdx, valueString: hex) }
        }
    }

    private func commitDecimalInput() {
        if precision == .single {
            switch MarsFormat.parseFloatStrict(decimalInput) {
            case .success(let f):
                decimalError = nil
                setBits32(f.bitPattern)
            case .failure(let err):
                decimalError = err.errorDescription ?? "Invalid 32-bit float."
            }
        } else {
            switch MarsFormat.parseDoubleStrict(decimalInput) {
            case .success(let d):
                decimalError = nil
                setBits64(d.bitPattern)
            case .failure(let err):
                decimalError = err.errorDescription ?? "Invalid 64-bit double."
            }
        }
    }

    private func commitHexInput() {
        if precision == .single {
            switch MarsFormat.parseHex32Strict(hexInput) {
            case .success(let u):
                hexError = nil
                setBits32(u)
            case .failure(let err):
                hexError = err.errorDescription ?? "Invalid 32-bit hex."
            }
        } else {
            switch MarsFormat.parseHex64Strict(hexInput) {
            case .success(let u):
                hexError = nil
                setBits64(u)
            case .failure(let err):
                hexError = err.errorDescription ?? "Invalid 64-bit hex."
            }
        }
    }

    private func setBits32(_ newBits: UInt32) {
        bits32 = newBits
        decimalError = nil
        hexError = nil
        decimalInput = "\(Float(bitPattern: newBits))"
        hexInput = String(format: "0x%08x", newBits)
    }

    private func setBits64(_ newBits: UInt64) {
        bits64 = newBits
        decimalError = nil
        hexError = nil
        decimalInput = "\(Double(bitPattern: newBits))"
        hexInput = String(format: "0x%016llx", newBits)
    }

    private func syncInputsFromCurrentBits() {
        if precision == .single {
            setBits32(bits32)
        } else {
            setBits64(bits64)
        }
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 5. Instruction Counter & Statistics

struct InstructionStatsToolView: View {
    @Bindable var workspace: MarsWorkspace

    private var t: TelemetrySnapshot { workspace.executionState.telemetry }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Instruction Counter & Statistics")
                        .font(.title3.weight(.semibold))
                    Text("Live dynamic instruction mix recorded from the MARS execution engine.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reset Counters") {
                    workspace.resetTools(scope: "stats")
                }
                .buttonStyle(.glass)
            }
            .padding(16)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        metricCard("Total Executed", "\(t.totalInstructions)", .accentColor)
                        metricCard("R-Type", "\(t.countR)", .blue)
                        metricCard("I-Type", "\(t.countI)", .purple)
                        metricCard("J-Type", "\(t.countJ)", .orange)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Instruction Format Breakdown")
                            .font(.headline)
                        barRow("R-Type", count: t.countR, total: t.totalInstructions, color: .blue)
                        barRow("I-Type", count: t.countI, total: t.totalInstructions, color: .purple)
                        barRow("J-Type", count: t.countJ, total: t.totalInstructions, color: .orange)
                    }
                    .padding(16)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Instruction Category Breakdown")
                            .font(.headline)
                        barRow("ALU / Arithmetic & Logic", count: t.catAlu, total: t.totalInstructions, color: .teal)
                        barRow("Memory (Load / Store)", count: t.catMemory, total: t.totalInstructions, color: .indigo)
                        barRow("Branch", count: t.catBranch, total: t.totalInstructions, color: .orange)
                        barRow("Jump", count: t.catJump, total: t.totalInstructions, color: .pink)
                        barRow("Syscall / System / Other", count: t.catOther, total: t.totalInstructions, color: .secondary)
                    }
                    .padding(16)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(20)
            }
        }
    }

    private func metricCard(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .bold, design: .monospaced)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func barRow(_ label: String, count: Int, total: Int, color: Color) -> some View {
        let pct = total > 0 ? min(1.0, max(0.0, Double(count) / Double(total))) : 0.0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.callout)
                Spacer()
                Text(String(format: "%d (%.1f%%)", count, pct * 100.0))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(color).frame(width: max(0, geo.size.width * pct))
                }
            }
            .frame(height: 8)
        }
    }
}

// MARK: - 6. Data Cache Simulator

struct CacheSimulatorToolView: View {
    @Bindable var workspace: MarsWorkspace
    private let powersOfTwo = [1, 2, 4, 8, 16, 32, 64, 128]
    private var t: TelemetrySnapshot { workspace.executionState.telemetry }

    private var validSetSizes: [Int] {
        powersOfTwo.filter { $0 <= workspace.cacheNumBlocks }
    }

    private var effectiveSetSize: Int {
        switch workspace.cachePlacement {
        case 0: return 1
        case 1: return max(1, workspace.cacheNumBlocks)
        default: return max(1, min(workspace.cacheSetSize, workspace.cacheNumBlocks))
        }
    }

    private var numSets: Int {
        max(1, workspace.cacheNumBlocks / effectiveSetSize)
    }

    private var blockOffsetBits: Int {
        2 + intLog2(workspace.cacheBlockSizeWords)
    }

    private var indexBits: Int {
        intLog2(numSets)
    }

    private var tagBits: Int {
        max(0, 32 - indexBits - blockOffsetBits)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Data Cache Simulator")
                        .font(.title3.weight(.semibold))
                    Text("Cache Size: \(workspace.cacheNumBlocks * workspace.cacheBlockSizeWords * 4) bytes  •  \(numSets) set(s) × \(effectiveSetSize)-way")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Reset") {
                            workspace.resetTools(scope: "cache")
                        }
                        .buttonStyle(.glass)

                        Button {
                            workspace.cacheConnected.toggle()
                            Task { await workspace.syncToolConfiguration() }
                        } label: {
                            Label(workspace.cacheConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.cacheConnected ? "bolt.slash.fill" : "bolt.fill")
                        }
                        .buttonStyle(.glassProminent)
                        .tint(workspace.cacheConnected ? .orange : .accentColor)
                    }
                }
            }
            .padding(16)
            .background(.bar)

            Divider()

            HStack(spacing: 0) {
                Form {
                    Section("Cache Organization") {
                        Picker("Placement Policy", selection: $workspace.cachePlacement) {
                            Text("Direct Mapped").tag(0)
                            Text("Fully Associative").tag(1)
                            Text("N-Way Set Associative").tag(2)
                        }
                        Picker("Block Replacement", selection: $workspace.cacheReplacement) {
                            Text("LRU (Least Recently Used)").tag(0)
                            Text("Random").tag(1)
                        }
                        .disabled(workspace.cachePlacement == 0)

                        if workspace.cachePlacement == 2 {
                            Picker("Set Size (blocks/set)", selection: $workspace.cacheSetSize) {
                                ForEach(validSetSizes, id: \.self) { Text("\($0)-way").tag($0) }
                            }
                        }
                        Picker("Number of Blocks", selection: $workspace.cacheNumBlocks) {
                            ForEach(powersOfTwo, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker("Block Size (words)", selection: $workspace.cacheBlockSizeWords) {
                            ForEach([1, 2, 4, 8, 16, 32], id: \.self) { Text("\($0) words (\($0 * 4) B)").tag($0) }
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 310)
                .onChange(of: workspace.cachePlacement) { _, _ in sync() }
                .onChange(of: workspace.cacheReplacement) { _, _ in sync() }
                .onChange(of: workspace.cacheSetSize) { _, _ in sync() }
                .onChange(of: workspace.cacheNumBlocks) { _, newBlocks in
                    if workspace.cacheSetSize > newBlocks {
                        workspace.cacheSetSize = newBlocks
                    }
                    sync()
                }
                .onChange(of: workspace.cacheBlockSizeWords) { _, _ in sync() }

                Divider()

                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Text(t.cacheAccesses == 0 ? "—" : String(format: "%.1f%%", t.cacheHitRate * 100))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(
                                t.cacheAccesses == 0
                                    ? Color.secondary
                                    : (t.cacheHitRate >= 0.7 ? Color.green : (t.cacheHitRate >= 0.4 ? Color.orange : Color.accentColor))
                            )
                        Text("Cache Hit Rate")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        ProgressView(value: t.cacheAccesses == 0 ? 0.0 : t.cacheHitRate)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 300)
                    }

                    HStack(spacing: 14) {
                        cacheCard("Memory Accesses", "\(t.cacheAccesses)", .primary)
                        cacheCard("Cache Hits", "\(t.cacheHits)", .green)
                        cacheCard("Cache Misses", "\(t.cacheMisses)", .red)
                    }

                    // 32-bit Address Tag / Index / Block Offset Breakdown
                    VStack(alignment: .leading, spacing: 8) {
                        Text("32-bit Address Bit Breakdown")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        GeometryReader { geo in
                            let w = max(1, geo.size.width)
                            HStack(spacing: 2) {
                                if tagBits > 0 {
                                    addressSegmentBar(label: "Tag (\(tagBits)b)", color: .purple)
                                        .frame(width: max(48, w * CGFloat(tagBits) / 32.0))
                                }
                                if indexBits > 0 {
                                    addressSegmentBar(label: "Index (\(indexBits)b)", color: .blue)
                                        .frame(width: max(48, w * CGFloat(indexBits) / 32.0))
                                }
                                addressSegmentBar(label: "Offset (\(blockOffsetBits)b)", color: .teal)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: 28)

                        HStack(spacing: 16) {
                            Text("Tag: \(tagBits) bits (bits 31..\(32 - tagBits))")
                            Text("Index: \(indexBits) bits (\(numSets) sets)")
                            Text("Block Offset: \(blockOffsetBits) bits (\(workspace.cacheBlockSizeWords * 4) B)")
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func addressSegmentBar(label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color.opacity(0.72), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func intLog2(_ value: Int) -> Int {
        guard value > 1 else { return 0 }
        var v = value
        var bits = 0
        while v > 1 {
            v >>= 1
            bits += 1
        }
        return bits
    }

    private func sync() {
        Task { await workspace.syncToolConfiguration() }
    }

    private func cacheCard(_ title: String, _ val: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(val).font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 7. Memory Reference Visualization (Heatmap)

struct MemoryVisualizationToolView: View {
    @Bindable var workspace: MarsWorkspace

    private var maxHit: Int { max(1, workspace.memVisCounts.max() ?? 1) }

    private var baseOptions: [(String, Int)] {
        let mm = workspace.executionState.memoryMap
        return deduplicatedBaseOptions([
            (".data", mm.dataBase),
            ("$gp", mm.globalPointer),
            ("heap", mm.heapBase),
            ("static", mm.dataSegmentBase)
        ])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Memory Reference Visualization")
                        .font(.title3.weight(.semibold))
                    Text("16×16 word access frequency heatmap starting at \(MarsFormat.hex32(workspace.memVisBaseAddress))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Base", selection: $workspace.memVisBaseAddress) {
                    ForEach(baseOptions, id: \.1) { Text($0.0).tag($0.1) }
                }
                .labelsHidden()
                .frame(width: 190)
                .onChange(of: workspace.memVisBaseAddress) { _, _ in
                    if workspace.memVisConnected {
                        Task { await workspace.syncToolConfiguration() }
                    }
                }

                Button("Reset") { workspace.resetTools(scope: "memVis") }
                    .buttonStyle(.glass)

                Button {
                    workspace.memVisConnected.toggle()
                    Task { await workspace.syncToolConfiguration() }
                } label: {
                    Label(workspace.memVisConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.memVisConnected ? "bolt.slash.fill" : "bolt.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(workspace.memVisConnected ? .orange : .accentColor)
            }
            .padding(16)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(spacing: 14) {
                    // Heatmap Grid with Row Address Labels
                    VStack(spacing: 3) {
                        // Column offset header
                        HStack(spacing: 3) {
                            Text("Row Addr")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 82, alignment: .trailing)
                                .padding(.trailing, 4)

                            ForEach(0..<16, id: \.self) { col in
                                Text(String(format: "+%02X", col * 4))
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity)
                            }
                        }

                        ForEach(0..<16, id: \.self) { row in
                            let rowAddr = workspace.memVisBaseAddress &+ (row * 16 * 4)
                            HStack(spacing: 3) {
                                Text(MarsFormat.hex32(rowAddr))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 82, alignment: .trailing)
                                    .padding(.trailing, 4)

                                ForEach(0..<16, id: \.self) { col in
                                    let idx = row * 16 + col
                                    let count = idx < workspace.memVisCounts.count ? workspace.memVisCounts[idx] : 0
                                    let intensity = count == 0 ? 0.0 : min(1.0, 0.22 + 0.78 * (Double(count) / Double(maxHit)))
                                    let addr = workspace.memVisBaseAddress &+ idx * 4
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(count == 0 ? Color.primary.opacity(0.06) : Color.orange.opacity(intensity))
                                        .aspectRatio(1, contentMode: .fit)
                                        .overlay(
                                            count > 0
                                                ? Text(compactCount(count))
                                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.5)
                                                    .padding(.horizontal, 1)
                                                : nil
                                        )
                                        .help("\(MarsFormat.hex32(addr)): \(count) access(es)")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 560)

                    // Heat-Scale Legend
                    HStack(spacing: 10) {
                        Text("Heat Scale:")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.06)).frame(width: 14, height: 14)
                            Text("0").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 3) {
                            ForEach([0.25, 0.45, 0.65, 0.85, 1.0], id: \.self) { level in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.orange.opacity(level))
                                    .frame(width: 14, height: 14)
                            }
                        }
                        Text("Peak: \(compactCount(workspace.memVisCounts.max() ?? 0))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
        }
    }

    private func compactCount(_ n: Int) -> String {
        if n >= 1_000_000 {
            return String(format: "%.1fM", Double(n) / 1_000_000.0)
        }
        if n >= 1_000 {
            return String(format: "%.1fk", Double(n) / 1_000.0)
        }
        return "\(n)"
    }
}

// MARK: - Classic MARS Tools Launcher (100% Parity for MIPS X-Ray, BHT Simulator, Mars Bot, etc.)

struct ClassicToolsLauncherView: View {
    @Bindable var workspace: MarsWorkspace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Classic MARS Java Tools")
                    .font(.title3.weight(.semibold))
                Text("Launch any original MARS 4.5 tool window directly attached to the live MARS MIPS memory and simulator engine.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)

            Divider()

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                    ForEach(workspace.classicTools) { tool in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "wrench.and.screwdriver.fill")
                                    .foregroundStyle(Color.accentColor)
                                Text(tool.name)
                                    .font(.headline)
                                    .lineLimit(1)
                            }
                            Text(tool.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Spacer(minLength: 4)
                            HStack {
                                Spacer()
                                Button("Launch") {
                                    workspace.launchClassicTool(tool.className)
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                            }
                        }
                        .padding(14)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(16)
            }
        }
    }
}

private func deduplicatedBaseOptions(_ entries: [(String, Int)]) -> [(String, Int)] {
    var order: [Int] = []
    var labelsByAddress: [Int: [String]] = [:]
    for (label, address) in entries {
        if labelsByAddress[address] == nil {
            order.append(address)
            labelsByAddress[address] = [label]
        } else if labelsByAddress[address]?.contains(label) == false {
            labelsByAddress[address]?.append(label)
        }
    }
    return order.map { addr in
        let joined = (labelsByAddress[addr] ?? []).joined(separator: " / ")
        return ("\(MarsFormat.hex32(addr)) (\(joined))", addr)
    }
}
