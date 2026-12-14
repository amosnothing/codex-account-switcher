import SwiftUI
import SwitcherCore

/// Prominent, always-visible client selector shared by the menu-bar popover,
/// Manage Accounts, and Settings. Codex, Claude Code, and Antigravity each
/// have their own account list and settings behind the same selection.
struct ClientToolPicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Picker(model.text("client_tool"), selection: $model.selectedClientTool) {
            ForEach(SwitcherClientTool.allCases) { tool in
                Label(tool.displayName, systemImage: tool.systemImage)
                    .tag(tool)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.regular)
        .accessibilityLabel(model.text("client_tool"))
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
                    Text(profile.tool == .claudeCode ? "C" : "A")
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
