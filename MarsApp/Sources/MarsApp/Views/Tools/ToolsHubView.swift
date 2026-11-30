import SwiftUI
import CoreGraphics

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

    public var body: some View {
        NavigationSplitView {
            List(selection: $selectedSection) {
                Section("Native Liquid Glass Tools") {
                    ForEach(NativeToolKind.allCases) { kind in
                        Label(kind.sidebarTitle, systemImage: kind.symbolName)
                            .lineLimit(1)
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
            .background(Color(nsColor: .windowBackgroundColor))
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
            if let requested = newValue {
                selectedSection = .native(requested)
            }
        }
    }
}

// MARK: - 1. Bitmap Display Tool

struct BitmapDisplayToolView: View {
    @Bindable var workspace: MarsWorkspace
    private let unitSizes = [1, 2, 4, 8, 16, 32]
    private let displaySizes = [64, 128, 256, 512, 1024]

    private var gridCols: Int { max(1, workspace.bitmapDisplayWidth / max(1, workspace.bitmapUnitWidth)) }
    private var gridRows: Int { max(1, workspace.bitmapDisplayHeight / max(1, workspace.bitmapUnitHeight)) }

    private var baseOptions: [(String, Int)] {
        let mm = workspace.executionState.memoryMap
        return [
            ("\(MarsFormat.hex32(mm.globalPointer)) ($gp)", mm.globalPointer),
            ("\(MarsFormat.hex32(mm.dataBase)) (.data)", mm.dataBase),
            ("\(MarsFormat.hex32(mm.dataSegmentBase)) (static data)", mm.dataSegmentBase),
            ("\(MarsFormat.hex32(mm.heapBase)) (heap)", mm.heapBase),
            ("\(MarsFormat.hex32(mm.externBase)) (.extern)", mm.externBase)
        ]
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
                            Task { await workspace.refreshActiveToolsIfConnected() }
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

            Divider()

            HStack(spacing: 0) {
                // Canvas viewport
                GeometryReader { geo in
                    let side = min(geo.size.width - 32, geo.size.height - 32)
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                            )

                        if let cgImage = workspace.bitmapCGImage {
                            Image(decorative: cgImage, scale: 1.0)
                                .interpolation(.none)
                                .resizable()
                                .aspectRatio(CGFloat(workspace.bitmapDisplayWidth) / CGFloat(max(1, workspace.bitmapDisplayHeight)), contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .padding(4)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "squareshape.split.3x3")
                                    .font(.largeTitle)
                                    .foregroundStyle(.white.opacity(0.4))
                                Text(workspace.bitmapConnected ? "Waiting for pixel writes…" : "Click \"Connect to MIPS\" to stream framebuffer memory")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                        }
                    }
                    .frame(width: max(200, side), height: max(200, side))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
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

    private func syncIfConnected() {
        guard workspace.bitmapConnected else { return }
        Task { await workspace.syncToolConfiguration() }
    }
}

// MARK: - 2. Keyboard & Display MMIO Simulator

struct KeyboardDisplayMMIOToolView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var keyInputBuffer: String = ""

    private var mmioBase: Int { workspace.executionState.memoryMap.mmioBase }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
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
                            workspace.mmioDisplayText = ""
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

            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DISPLAY (Transmitter Output)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        Text(workspace.mmioDisplayText.isEmpty ? "Transmitted characters written to \(MarsFormat.hex32(mmioBase + 12)) appear here." : workspace.mmioDisplayText)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(workspace.mmioDisplayText.isEmpty ? Color.green.opacity(0.45) : Color.green)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("KEYBOARD (Type below to inject characters into \(MarsFormat.hex32(mmioBase + 4)))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField(workspace.mmioConnected ? "Type keys here (each character is sent immediately)…" : "Connect to MIPS first to send keystrokes", text: $keyInputBuffer)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                            .disabled(!workspace.mmioConnected)
                            .onChange(of: keyInputBuffer) { _, newValue in
                                guard workspace.mmioConnected, !newValue.isEmpty else { return }
                                for scalar in newValue.unicodeScalars {
                                    workspace.sendMMIOKey(Int(scalar.value & 0xFF))
                                }
                                keyInputBuffer = ""
                            }
                            .onSubmit {
                                guard workspace.mmioConnected else { return }
                                workspace.sendMMIOKey(10) // newline
                            }

                        Button("Send Enter (0x0A)") {
                            workspace.sendMMIOKey(10)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!workspace.mmioConnected)
                    }
                }
            }
            .padding(16)
        }
    }
}

// MARK: - 3. Digital Lab Sim (7-Segment Displays + 4x4 Hex Keypad)

struct DigitalLabSimToolView: View {
    @Bindable var workspace: MarsWorkspace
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
                Button {
                    workspace.digitalLabConnected.toggle()
                    Task { await workspace.syncToolConfiguration() }
                } label: {
                    Label(workspace.digitalLabConnected ? "Disconnect" : "Connect to MIPS", systemImage: workspace.digitalLabConnected ? "bolt.slash.fill" : "bolt.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(workspace.digitalLabConnected ? .orange : .accentColor)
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
                    Text("Hexadecimal Keypad")
                        .font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 10), count: 4), spacing: 10) {
                        ForEach(0..<16, id: \.self) { idx in
                            Button {
                                workspace.pressDigitalLabKey(idx)
                            } label: {
                                Text(keys[idx])
                                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                                    .frame(width: 58, height: 52)
                            }
                            .buttonStyle(.glass)
                            .disabled(!workspace.digitalLabConnected)
                        }
                    }
                    Button("Release Key") {
                        workspace.pressDigitalLabKey(-1)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!workspace.digitalLabConnected)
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
            let pad: CGFloat = 12

            func drawH(_ y: CGFloat, bit: Int) {
                let r = CGRect(x: pad + t * 0.5, y: y - t / 2, width: w - pad * 2 - t, height: t)
                ctx.fill(Path(roundedRect: r, cornerRadius: t / 2), with: .color(seg(bit)))
            }
            func drawV(_ x: CGFloat, topY: CGFloat, height: CGFloat, bit: Int) {
                let r = CGRect(x: x - t / 2, y: topY, width: t, height: height)
                ctx.fill(Path(roundedRect: r, cornerRadius: t / 2), with: .color(seg(bit)))
            }

            let halfH = (h - pad * 2 - t) / 2
            drawH(pad, bit: 0)                              // a (top)
            drawV(w - pad, topY: pad + 3, height: halfH - 4, bit: 1) // b (top-right)
            drawV(w - pad, topY: pad + halfH + t / 2 + 2, height: halfH - 4, bit: 2) // c (bot-right)
            drawH(h - pad, bit: 3)                          // d (bottom)
            drawV(pad, topY: pad + halfH + t / 2 + 2, height: halfH - 4, bit: 4) // e (bot-left)
            drawV(pad, topY: pad + 3, height: halfH - 4, bit: 5) // f (top-left)
            drawH(h / 2, bit: 6)                            // g (middle)

            // Decimal point (bit 7)
            let dp = CGRect(x: w - 9, y: h - 14, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: dp), with: .color(seg(7)))
        }
        .frame(width: 96, height: 150)
    }
}

// MARK: - 4. Floating Point Representation (IEEE 754 Bit Inspector)

struct FloatRepresentationToolView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var selectedReg: Int = 0
    @ViewState private var bits: UInt32 = 0x40490FDB // pi default
    @ViewState private var decimalInput: String = "3.1415927"
    @ViewState private var hexInput: String = "0x40490fdb"

    private var signBit: Int { Int((bits >> 31) & 1) }
    private var rawExponent: Int { Int((bits >> 23) & 0xFF) }
    private var rawFraction: UInt32 { bits & 0x7FFFFF }
    private var floatValue: Float { Float(bitPattern: bits) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Floating Point Representation (IEEE 754 Single Precision)")
                        .font(.title3.weight(.semibold))
                    Text("Click any bit to toggle sign, exponent, or significand and sync directly with Coprocessor 1.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Text("Reg")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker("Register", selection: $selectedReg) {
                        ForEach(0..<32, id: \.self) { i in
                            Text("$f\(i)").tag(i)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 78)
                }

                Button("Load from $f\(selectedReg)") {
                    if let r = workspace.executionState.cp1.first(where: { $0.number == selectedReg }) {
                        setBits(UInt32(bitPattern: Int32(truncatingIfNeeded: r.rawInt)))
                    }
                }
                .buttonStyle(.glass)

                Button("Write to $f\(selectedReg)") {
                    let hex = String(format: "0x%08x", bits)
                    Task { await workspace.updateRegister(bank: "cp1_float", id: selectedReg, valueString: hex) }
                }
                .buttonStyle(.glassProminent)
            }
            .padding(16)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Decimal Value").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            TextField("Float", text: $decimalInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14, design: .monospaced))
                                .onSubmit {
                                    if let f = Float(decimalInput.trimmingCharacters(in: .whitespaces)) {
                                        setBits(f.bitPattern)
                                    }
                                }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("32-bit Hexadecimal").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            TextField("0x00000000", text: $hexInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14, design: .monospaced))
                                .onSubmit {
                                    if let v = MarsFormat.parseIntLiteral(hexInput) {
                                        setBits(UInt32(bitPattern: Int32(truncatingIfNeeded: v)))
                                    }
                                }
                        }
                    }

                    // 32 Interactive Bit Buttons
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            Label("Sign (1 bit)", systemImage: "circle.fill").foregroundStyle(.red)
                            Label("Exponent (8 bits, bias 127)", systemImage: "circle.fill").foregroundStyle(.blue)
                            Label("Fraction / Mantissa (23 bits)", systemImage: "circle.fill").foregroundStyle(.green)
                        }
                        .font(.caption.weight(.medium))

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 16), spacing: 6) {
                            ForEach((0..<32).reversed(), id: \.self) { bitIndex in
                                let isOn = ((bits >> bitIndex) & 1) == 1
                                let color: Color = bitIndex == 31 ? .red : (bitIndex >= 23 ? .blue : .green)
                                Button {
                                    setBits(bits ^ (1 << bitIndex))
                                } label: {
                                    VStack(spacing: 2) {
                                        Text("\(bitIndex)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Text(isOn ? "1" : "0")
                                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                                            .foregroundStyle(isOn ? .white : .primary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(isOn ? color : color.opacity(0.14))
                                            )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // Formula Breakdown (IEEE 754 accurate for normal, subnormal, zero, Inf, NaN)
                    HStack(spacing: 16) {
                        statCard(title: "Sign", value: signBit == 0 ? "+1 (0)" : "-1 (1)", color: .red)
                        statCard(
                            title: "Exponent",
                            value: rawExponent == 0
                                ? (rawFraction == 0 ? "Zero (raw 0)" : "Subnormal (2^-126)")
                                : (rawExponent == 255
                                    ? (rawFraction == 0 ? "Infinity (raw 255)" : "NaN (raw 255)")
                                    : "2^\(rawExponent - 127) (raw \(rawExponent))"),
                            color: .blue
                        )
                        statCard(title: "Fraction", value: String(format: "0x%06X", rawFraction), color: .green)
                        statCard(title: "IEEE 754 Value", value: "\(floatValue)", color: workspace.activeTheme.accentColor)
                    }
                }
                .padding(20)
            }
        }
    }

    private func setBits(_ newBits: UInt32) {
        bits = newBits
        decimalInput = "\(Float(bitPattern: newBits))"
        hexInput = String(format: "0x%08x", newBits)
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(color)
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
                    workspace.resetToolsTelemetry()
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
        let pct = total > 0 ? Double(count) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.callout)
                Spacer()
                Text("\(count) (\(Int(pct * 100))%)")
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

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Data Cache Simulator")
                        .font(.title3.weight(.semibold))
                    Text("Cache Size: \(workspace.cacheNumBlocks * workspace.cacheBlockSizeWords * 4) bytes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Reset") {
                            workspace.resetToolsTelemetry()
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
                        if workspace.cachePlacement == 2 {
                            Picker("Set Size (blocks/set)", selection: $workspace.cacheSetSize) {
                                ForEach([1, 2, 4, 8, 16], id: \.self) { Text("\($0)-way").tag($0) }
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
                .onChange(of: workspace.cacheNumBlocks) { _, _ in sync() }
                .onChange(of: workspace.cacheBlockSizeWords) { _, _ in sync() }

                Divider()

                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Text(String(format: "%.1f%%", t.cacheHitRate * 100))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(t.cacheHitRate >= 0.7 ? .green : (t.cacheHitRate >= 0.4 ? .orange : .accentColor))
                        Text("Cache Hit Rate")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        ProgressView(value: t.cacheHitRate)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 300)
                    }

                    HStack(spacing: 14) {
                        cacheCard("Memory Accesses", "\(t.cacheAccesses)", .primary)
                        cacheCard("Cache Hits", "\(t.cacheHits)", .green)
                        cacheCard("Cache Misses", "\(t.cacheMisses)", .red)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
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
        return [
            ("\(MarsFormat.hex32(mm.dataBase)) (.data)", mm.dataBase),
            ("\(MarsFormat.hex32(mm.globalPointer)) ($gp)", mm.globalPointer),
            ("\(MarsFormat.hex32(mm.heapBase)) (heap)", mm.heapBase),
            ("\(MarsFormat.hex32(mm.dataSegmentBase)) (static)", mm.dataSegmentBase)
        ]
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
                    Task { await workspace.syncToolConfiguration() }
                }

                Button("Reset") { workspace.resetToolsTelemetry() }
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

            VStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 16), spacing: 3) {
                    ForEach(0..<min(256, workspace.memVisCounts.count), id: \.self) { idx in
                        let count = workspace.memVisCounts[idx]
                        let intensity = count == 0 ? 0.0 : min(1.0, 0.22 + 0.78 * (Double(count) / Double(maxHit)))
                        let addr = workspace.memVisBaseAddress + idx * 4
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(count == 0 ? Color.primary.opacity(0.06) : Color.orange.opacity(intensity))
                            .aspectRatio(1, contentMode: .fit)
                            .overlay(
                                count > 0
                                    ? Text("\(count)").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                                    : nil
                            )
                            .help("\(MarsFormat.hex32(addr)): \(count) access(es)")
                    }
                }
                .frame(maxWidth: 460)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(20)
        }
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
