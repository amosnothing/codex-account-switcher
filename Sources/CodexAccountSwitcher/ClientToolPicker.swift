import AppKit
import SwiftUI
import SwitcherCore

struct ClientIcon: View {
    let client: SwitcherClientTool

    // Resolve once per launch so account refreshes don't query Launch Services.
    private static let images: [SwitcherClientTool: NSImage] = Dictionary(
        uniqueKeysWithValues: SwitcherClientTool.allCases.compactMap { client -> (SwitcherClientTool, NSImage)? in
            let workspace = NSWorkspace.shared
            if let identifier = bundleIdentifier(for: client),
                let url = workspace.urlForApplication(withBundleIdentifier: identifier),
                usesApplicationIcon(for: client, at: url)
            {
                return (client, workspace.icon(forFile: url.path))
            }
            return bundledIcon(for: client).map { (client, $0) }
        })

    // ChatGPT can register under com.openai.codex, but has a different product icon.
    static func usesApplicationIcon(for client: SwitcherClientTool, at url: URL) -> Bool {
        client != .codex || url.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains("Codex")
    }

    static func bundleIdentifier(for client: SwitcherClientTool) -> String? {
        switch client {
        case .codex: "com.openai.codex"
        case .claudeCode: nil  // Always use the bundled Claude mark, independent of Claude Desktop.
        case .deepSeek: "com.deepseek.dsh"
        case .workBuddy: "com.tencent.workbuddy.mac"
        }
    }

    static func bundledIcon(for client: SwitcherClientTool) -> NSImage? {
        Bundle.module.url(forResource: "client-\(client.rawValue)", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
    }

    var body: some View {
        Group {
            if let image = Self.images[client] {
                Image(nsImage: image)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
            } else {
                Text(client.displayName).font(.caption2).minimumScaleFactor(0.5)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

struct ClientToolPicker: View {
    @ObservedObject var model: AppModel
    let onManage: (() -> Void)?
    @ViewState private var isOpen = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: 8) {
                    ClientIcon(client: model.selectedClientTool)
                    Text(model.selectedClientTool.displayName).font(.headline).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .padding(5)
            }
            .buttonStyle(QuietButtonStyle())
            .help(model.text("client_tool"))
            .popover(isPresented: $isOpen, arrowEdge: .top) {
                ClientDropdown(model: model, canManage: onManage != nil) { client, manage in
                    isOpen = false
                    model.selectedClientTool = client
                    if manage { onManage?() }
                }
            }
            let count = model.accountCount(for: model.selectedClientTool)
            Text(count.formatted())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.05), in: Capsule())
                .accessibilityLabel(model.text("accounts") + ": " + count.formatted())
            Spacer(minLength: 4)
            ForEach(model.clientShortcuts) { client in
                Button {
                    model.selectedClientTool = client
                } label: {
                    ClientIcon(client: client).padding(5)
                }
                .buttonStyle(QuietButtonStyle())
                .accessibilityLabel(client.displayName)
                .help(client.displayName)
            }
        }
        .disabled(model.isAddingAccount || model.isToolBusy || model.isMutating || model.isRoutingBusy)
    }
}

struct ClientDropdown: View {
    @ObservedObject var model: AppModel
    let canManage: Bool
    let select: (SwitcherClientTool, Bool) -> Void
    @ViewState private var query = ""

    static func matches(_ query: String) -> [SwitcherClientTool] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return SwitcherClientTool.allCases.filter {
            term.isEmpty || $0.displayName.localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        let clients = Self.matches(query)
        VStack(spacing: 8) {
            TextField(model.text("search_clients"), text: $query)
                .textFieldStyle(.roundedBorder)
            if clients.isEmpty {
                Text(model.text("no_matching_clients")).foregroundStyle(.secondary).padding()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        group("configured_clients", clients.filter { model.accountCount(for: $0) > 0 })
                        group("more_clients", clients.filter { model.accountCount(for: $0) == 0 })
                    }
                }
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(width: 260)
    }

    @ViewBuilder
    private func group(_ title: String, _ clients: [SwitcherClientTool]) -> some View {
        if !clients.isEmpty {
            Text(model.text(title)).font(.caption).foregroundStyle(.secondary).padding(5)
            ForEach(clients) { client in
                let count = model.accountCount(for: client)
                HStack(spacing: 2) {
                    Button {
                        select(client, false)
                    } label: {
                        HStack(spacing: 8) {
                            ClientIcon(client: client)
                            Text(client.displayName)
                            Spacer()
                            if count > 0 { Text(count.formatted()).foregroundStyle(.secondary) }
                            if client == model.selectedClientTool { Image(systemName: "checkmark") }
                        }
                        .padding(5)
                    }
                    .accessibilityAddTraits(client == model.selectedClientTool ? .isSelected : [])
                    if count == 0 && canManage {
                        Button {
                            select(client, true)
                        } label: {
                            Image(systemName: "plus").frame(width: 28, height: 28)
                        }
                        .accessibilityLabel(model.text("manage") + " " + client.displayName)
                        .help(model.text("manage"))
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
    }
}

/// Compact account row for external tools, mirroring the Codex account rows:
/// identity title, active badge, last-used relative time, switch/delete.
struct ToolAccountRowView: View {
    let profile: ToolAccountProfile
    let isActive: Bool
    let switchTitle: String
    let deleteTitle: String
    let activeTitle: String
    var showsDelete: Bool = true
    var onSwitch: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isActive ? SwitcherDesign.accent : Color.secondary.opacity(0.35))
                .frame(width: 26, height: 26)
                .overlay {
                    Text("C")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.displayTitle)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if isActive {
                        Text(activeTitle)
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(SwitcherDesign.accent.opacity(0.18))
                            .clipShape(Capsule())
                    }
                }
                if let lastUsed = profile.lastUsedAt {
                    Text(lastUsed, style: .relative)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isActive {
                Button(switchTitle, action: onSwitch)
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.borderless)
            }
            if showsDelete {
                Button(deleteTitle, action: onDelete)
                    .font(.system(size: 11))
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isActive ? SwitcherDesign.accent.opacity(0.08) : Color.primary.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isActive ? SwitcherDesign.accent.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }
}
