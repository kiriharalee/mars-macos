import SwiftUI

public struct SidebarView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openWindow) private var openWindow
    @ViewState private var symbolFilter: String = ""

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var filteredLabels: [LabelSymbol] {
        if symbolFilter.trimmingCharacters(in: .whitespaces).isEmpty {
            return workspace.labels
        }
        return workspace.labels.filter { $0.name.localizedCaseInsensitiveContains(symbolFilter) }
    }

    public var body: some View {
        List {
            // MARK: Open Editors
            Section {
                ForEach(workspace.documents) { doc in
                    let isActive = (doc.id == workspace.activeDocumentId)
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(isActive ? theme.accentColor : Color.secondary)
                            .font(workspace.uiFont(12.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(doc.displayName)
                                .font(workspace.uiFont(12.5, weight: isActive ? .semibold : .regular))
                                .lineLimit(1)
                            if let folder = doc.fileURL?.deletingLastPathComponent().lastPathComponent {
                                Text(folder)
                                    .font(workspace.uiFont(10))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        if doc.isDirty {
                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 6, height: 6)
                                .help("Unsaved changes")
                        }
                    }
                    .padding(.vertical, 2 * s)
                    .contentShape(Rectangle())
                    .listRowBackground(
                        isActive
                        ? RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.accentColor.opacity(0.18))
                        : nil
                    )
                    .onTapGesture {
                        workspace.activeDocumentId = doc.id
                        workspace.mode = .edit
                    }
                    .contextMenu {
                        Button("Save") { workspace.saveDocument(doc) }
                        Button("Save As…") { workspace.saveDocumentAs(doc) }
                        Divider()
                        Button("Close") { workspace.closeDocument(doc) }
                    }
                }
            } header: {
                HStack {
                    Text("Open Files")
                    Spacer()
                    Button {
                        workspace.newDocument()
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .help("New MIPS File")
                }
            }

            // MARK: Project Folder
            Section {
                if let folder = workspace.workspaceFolderURL {
                    if workspace.workspaceFiles.isEmpty {
                        Text("No .asm or .s files in \(folder.lastPathComponent)")
                            .font(workspace.uiFont(11.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(workspace.workspaceFiles, id: \.self) { url in
                            Button {
                                workspace.openFile(url: url)
                            } label: {
                                Label(url.lastPathComponent, systemImage: "doc.plaintext")
                                    .font(workspace.uiFont(12.5))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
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
                HStack {
                    Text(workspace.workspaceFolderURL?.lastPathComponent ?? "Project Folder")
                    Spacer()
                    if workspace.workspaceFolderURL != nil {
                        Button {
                            workspace.refreshWorkspaceFolder()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .help("Refresh Folder")
                    }
                    Button {
                        workspace.openFolderPanel()
                    } label: {
                        Image(systemName: "folder")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .help("Choose Folder")
                }
            }

            // MARK: Symbol Table / Labels
            if workspace.executionState.assembled && !workspace.labels.isEmpty {
                Section("Symbols (\(workspace.labels.count))") {
                    TextField("Filter labels…", text: $symbolFilter)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    ForEach(filteredLabels.prefix(40)) { sym in
                        Button {
                            workspace.jumpToLabel(sym)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: sym.isData ? "tablecells" : "chevron.left.forwardslash.chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(sym.isData ? .teal : theme.accentColor)
                                Text(sym.name)
                                    .font(workspace.monoFont(11.5))
                                    .lineLimit(1)
                                Spacer()
                                Text(MarsFormat.formatAddress(sym.address, hex: workspace.settings.displayAddressesInHex))
                                    .font(workspace.monoFont(10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // MARK: Breakpoints
            if !workspace.breakpoints.isEmpty {
                Section {
                    ForEach(workspace.breakpoints.sorted(), id: \.self) { addr in
                        HStack {
                            Button {
                                workspace.mode = .execute
                                workspace.scrollToTextAddress(addr)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: workspace.breakpointsEnabled ? "circle.fill" : "circle")
                                        .font(.system(size: 9))
                                        .foregroundStyle(workspace.breakpointsEnabled ? .red : .secondary)
                                    Text(MarsFormat.formatAddress(addr, hex: workspace.settings.displayAddressesInHex))
                                        .font(workspace.monoFont(11.5))
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button {
                                workspace.toggleBreakpoint(at: addr)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    HStack {
                        Text("Breakpoints (\(workspace.breakpoints.count))")
                        Spacer()
                        Button {
                            workspace.clearAllBreakpoints()
                        } label: {
                            Text("Clear")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // MARK: Hardware & Tools (zero truncation!)
            Section("Hardware & Tools") {
                ForEach(NativeToolKind.allCases) { tool in
                    Button {
                        workspace.activeNativeTool = tool
                        openWindow(id: "mars-tools")
                    } label: {
                        Label(tool.sidebarTitle, systemImage: tool.symbolName)
                            .font(workspace.uiFont(12.5))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationSplitViewColumnWidth(
            min: max(195, 210 * s),
            ideal: max(225, 245 * s),
            max: max(300, 340 * s)
        )
    }
}
