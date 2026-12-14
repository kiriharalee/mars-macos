import SwiftUI
import AppKit
import UniformTypeIdentifiers

public struct SidebarView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openWindow) private var openWindow

    @ViewState private var symbolFilter: String = ""
    @ViewState private var showAllSymbols: Bool = false
    @ViewState private var folderFileFilter: String = ""
    @ViewState private var showNewFolderFilePopover: Bool = false
    @ViewState private var hoveredFolderURL: URL? = nil
    @ViewState private var hoveredSymbolId: String? = nil
    @ViewState private var hoveredTool: NativeToolKind? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var filteredLabels: [LabelSymbol] {
        let q = symbolFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return workspace.labels }
        return workspace.labels.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || MarsFormat.hex32($0.address).localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredWorkspaceFiles: [URL] {
        let q = folderFileFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return workspace.workspaceFiles }
        return workspace.workspaceFiles.filter {
            $0.lastPathComponent.localizedCaseInsensitiveContains(q)
        }
    }

    public var body: some View {
        List {
            projectFolderSection
            if workspace.executionState.assembled && !workspace.labels.isEmpty &&
                (workspace.mode == .edit || !workspace.settings.labelWindowVisibility) {
                symbolsSection
            }
            if !workspace.breakpoints.isEmpty {
                breakpointsSection
            }
            toolsSection
        }
        .listStyle(.sidebar)
        .onChange(of: workspace.workspaceFolderURL) {
            folderFileFilter = ""
            hoveredFolderURL = nil
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            workspace.handleDroppedURLs(urls)
            return true
        }
        .navigationSplitViewColumnWidth(
            min: min(230, max(180, 195 * s)),
            ideal: min(280, max(225, 245 * s)),
            max: max(300, 340 * s)
        )
    }

    // MARK: - Project Folder Section

    @ViewBuilder
    private var projectFolderSection: some View {
        Section {
            if let folder = workspace.workspaceFolderURL {
                if workspace.workspaceFiles.isEmpty {
                    Text("No source files in \(folder.lastPathComponent)")
                        .font(workspace.uiFont(11.5))
                        .foregroundStyle(.secondary)
                } else {
                    folderSearchField
                    let files = filteredWorkspaceFiles
                    if files.isEmpty {
                        Text("No files matching \"\(folderFileFilter)\"")
                            .font(workspace.uiFont(11))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 2)
                    } else {
                        let activeURL = workspace.activeDocument?.fileURL
                        ForEach(files, id: \.self) { url in
                            folderFileRow(url: url, activeURL: activeURL)
                        }
                    }
                }
            } else {
                Button {
                    workspace.openFolderPanel()
                } label: {
                    Label("Open Project Folder…", systemImage: "folder.badge.plus")
                        .font(workspace.uiFont(12.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        } header: {
            projectFolderHeader
        }
    }

    private var folderSearchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.caption2)
                .foregroundStyle(.secondary)
            TextField("Filter files…", text: $folderFileFilter)
                .textFieldStyle(.plain)
                .font(workspace.uiFont(11.5))
            if !folderFileFilter.isEmpty {
                Button { folderFileFilter = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear project folder filter")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    @ViewBuilder
    private func folderFileRow(url: URL, activeURL: URL?) -> some View {
        let isActiveFile = activeURL.map { MarsWorkspace.isSameFile($0, url) } ?? false
        let isHovered = (hoveredFolderURL == url)
        Button {
            workspace.openFile(url: url, fromProject: true)
            workspace.mode = .edit
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActiveFile ? "doc.text.fill" : "doc.plaintext")
                    .font(workspace.uiFont(12))
                    .foregroundStyle(isActiveFile ? theme.accentColor : Color.secondary)
                Text(url.lastPathComponent)
                    .font(workspace.uiFont(12.5, weight: isActiveFile ? .semibold : .regular))
                    .foregroundStyle(isActiveFile ? Color.primary : Color.primary.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredFolderURL = hovering ? url : (hoveredFolderURL == url ? nil : hoveredFolderURL)
        }
        .help(url.path)
        .accessibilityAddTraits(isActiveFile ? .isSelected : [])
        .listRowBackground(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActiveFile ? theme.accentColor.opacity(0.15) : Color.primary.opacity(isHovered ? 0.055 : 0))
                .padding(.horizontal, 7)
        )
        .contextMenu {
            Button("Open") {
                workspace.openFile(url: url, fromProject: true)
                workspace.mode = .edit
            }
            Divider()
            Button("Reveal in Finder") {
                workspace.revealInFinder(url)
            }
            Button("Copy Path") {
                copySidebarPasteboard(url.path)
            }
        }
    }

    private var projectFolderHeader: some View {
        HStack(spacing: 2) {
            Text(workspace.workspaceFolderURL?.lastPathComponent ?? "Project Folder")
                .lineLimit(1)
                .truncationMode(.middle)
                .font(workspace.uiFont(12.5, weight: .semibold))
                .help(workspace.workspaceFolderURL?.path ?? "Project Folder")
            Spacer(minLength: 2)
            if workspace.workspaceFolderURL != nil {
                Button {
                    showNewFolderFilePopover = true
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .font(.caption)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New File in Project Folder…")
                .accessibilityLabel("Create new file in project folder")
                .popover(isPresented: $showNewFolderFilePopover, arrowEdge: .trailing) {
                    NewFolderFilePopover(workspace: workspace) {
                        showNewFolderFilePopover = false
                    }
                }

                Button {
                    workspace.refreshWorkspaceFolder()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Refresh Project Folder")
                .accessibilityLabel("Refresh project folder")

                Button {
                    workspace.openFolderPanel()
                } label: {
                    Image(systemName: "folder")
                        .font(.caption)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Choose Project Folder…")
                .accessibilityLabel("Choose project folder")
            }
        }
        .padding(.trailing, 8)
        .foregroundStyle(theme.mutedTextColor)
    }

    // MARK: - Symbols Section

    @ViewBuilder
    private var symbolsSection: some View {
        Section("Symbols (\(workspace.labels.count))") {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField("Filter labels…", text: $symbolFilter)
                    .textFieldStyle(.plain)
                    .font(workspace.uiFont(11.5))
                if !symbolFilter.isEmpty {
                    Button { symbolFilter = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear symbols filter")
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            let matching = filteredLabels
            if matching.isEmpty {
                Text("No symbols matching \"\(symbolFilter)\"")
                    .font(workspace.uiFont(11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                let visible = showAllSymbols ? matching : Array(matching.prefix(40))
                ForEach(visible) { sym in
                    symbolRow(for: sym)
                }

                if matching.count > 40 {
                    HStack {
                        Text(showAllSymbols ? "Showing all \(matching.count)" : "Showing 40 of \(matching.count)")
                            .font(workspace.uiFont(10.5))
                            .foregroundStyle(theme.mutedTextColor)
                        Spacer()
                        Button(showAllSymbols ? "Show Less" : "Show All") {
                            showAllSymbols.toggle()
                        }
                        .font(workspace.uiFont(10.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private func symbolRow(for sym: LabelSymbol) -> some View {
        let addrText = MarsFormat.formatAddress(sym.address, hex: workspace.settings.displayAddressesInHex)
        let isHovered = (hoveredSymbolId == sym.id)
        Button {
            workspace.jumpToLabel(sym)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: sym.isData ? "tablecells" : "chevron.left.forwardslash.chevron.right")
                    .font(.caption2)
                    .foregroundStyle(sym.isData ? theme.labelColor : theme.accentColor)
                Text(sym.name)
                    .font(workspace.monoFont(11.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(addrText)
                    .font(workspace.monoFont(10.5))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredSymbolId = hovering ? sym.id : (hoveredSymbolId == sym.id ? nil : hoveredSymbolId)
        }
        .listRowBackground(
            isHovered
                ? RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.055))
                : nil
        )
        .contextMenu {
            Button("Jump to Symbol") {
                workspace.jumpToLabel(sym)
            }
            Divider()
            Button("Copy Name") {
                copySidebarPasteboard(sym.name)
            }
            Button("Copy Address") {
                copySidebarPasteboard(addrText)
            }
        }
    }

    // MARK: - Breakpoints Section

    @ViewBuilder
    private var breakpointsSection: some View {
        Section {
            ForEach(workspace.breakpoints.sorted(), id: \.self) { addr in
                breakpointRow(for: addr)
            }
        } header: {
            HStack(spacing: 8) {
                Text("Breakpoints (\(workspace.breakpoints.count))")
                Spacer()
                Button {
                    workspace.toggleAllBreakpointsEnabled()
                } label: {
                    Image(systemName: workspace.breakpointsEnabled ? "record.circle.fill" : "record.circle")
                        .font(.caption2)
                        .foregroundStyle(workspace.breakpointsEnabled ? Color.red : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(workspace.executionState.running)
                .help(workspace.breakpointsEnabled ? "Mute all breakpoints" : "Enable all breakpoints")
                .accessibilityLabel(workspace.breakpointsEnabled ? "Mute all breakpoints" : "Enable all breakpoints")

                Button {
                    workspace.clearAllBreakpoints()
                } label: {
                    Text("Clear")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .disabled(workspace.executionState.running)
                .help("Clear All Breakpoints")
                .accessibilityLabel("Clear all breakpoints")
            }
        }
    }

    @ViewBuilder
    private func breakpointRow(for addr: Int) -> some View {
        let addrText = MarsFormat.formatAddress(addr, hex: workspace.settings.displayAddressesInHex)
        let contextSubtitle = breakpointSubtitle(for: addr)

        HStack(spacing: 6) {
            Button {
                workspace.mode = .execute
                workspace.scrollToTextAddress(addr)
            } label: {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: workspace.breakpointsEnabled ? "circle.fill" : "circle")
                        .font(.system(size: 9))
                        .foregroundStyle(workspace.breakpointsEnabled ? Color.red : Color.secondary)
                        .padding(.top, 3)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(addrText)
                            .font(workspace.monoFont(11.5, weight: .medium))
                            .lineLimit(1)
                        if let contextSubtitle {
                            Text(contextSubtitle)
                                .font(workspace.monoFont(10))
                                .foregroundStyle(theme.mutedTextColor)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Jump to breakpoint at \(addrText)")

            Button {
                workspace.toggleBreakpoint(at: addr)
            } label: {
                Image(systemName: "trash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(workspace.executionState.running)
            .help("Remove Breakpoint")
            .accessibilityLabel("Remove breakpoint at \(addrText)")
        }
    }

    // MARK: - Hardware & Tools Section

    @ViewBuilder
    private var toolsSection: some View {
        Section("Hardware & Tools") {
            ForEach(NativeToolKind.allCases) { tool in
                let isConnected = workspace.isToolConnected(tool)
                let isHovered = (hoveredTool == tool)
                Button {
                    workspace.activeNativeTool = tool
                    openWindow(id: "mars-tools")
                } label: {
                    HStack(spacing: 6) {
                        Label {
                            Text(tool.sidebarTitle)
                        } icon: {
                            Image(systemName: tool.symbolName).foregroundStyle(theme.mutedTextColor)
                        }
                            .font(workspace.uiFont(12.5, weight: isConnected ? .medium : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isConnected {
                            MarsStatusPulseDot(
                                color: .green,
                                size: 6,
                                isPulsing: workspace.executionState.running
                            )
                            .help("Connected to live MIPS memory bus")
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredTool = hovering ? tool : (hoveredTool == tool ? nil : hoveredTool)
                }
                .listRowBackground(
                    isHovered
                        ? RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.055))
                        : nil
                )
            }
        }
    }

    private func breakpointSubtitle(for address: Int) -> String? {
        if let row = workspace.textSegment.first(where: { $0.address == address }) {
            let src = row.source.trimmingCharacters(in: .whitespacesAndNewlines)
            let snippet = src.isEmpty ? row.basic : src
            if row.sourceLine > 0 {
                return "Ln \(row.sourceLine) • \(snippet)"
            }
            return snippet
        }
        if let sym = workspace.labels.first(where: { $0.address == address }) {
            return sym.name
        }
        return nil
    }
}

// MARK: - New File in Project Folder Popover

private struct NewFolderFilePopover: View {
    @Bindable var workspace: MarsWorkspace
    let onDismiss: () -> Void

    @ViewState private var fileName: String = ""
    @FocusState private var isFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private var cleanedName: String {
        fileName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: ":", with: "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New File in Folder")
                .font(.headline)
            if let folderName = workspace.workspaceFolderURL?.lastPathComponent {
                Text("Will be created in \(folderName) (.asm added if omitted)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("e.g. lab4.asm", text: $fileName)
                .textFieldStyle(.roundedBorder)
                .font(workspace.monoFont(12.5))
                .frame(width: 220)
                .focused($isFocused)
                .onSubmit { create() }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { onDismiss() }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        create()
                    } label: {
                        Text("Create")
                            .foregroundStyle(theme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(cleanedName.isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            fileName = ""
            isFocused = true
        }
    }

    private func create() {
        guard !cleanedName.isEmpty else { return }
        _ = workspace.createNewFileInWorkspaceFolder(named: cleanedName)
        onDismiss()
    }
}

// MARK: - Pasteboard Helper

@MainActor
private func copySidebarPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}
