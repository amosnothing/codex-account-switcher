import SwiftUI
import SwitcherCore

/// Saved-login management for ONE external tool (Claude Code or Antigravity).
/// The client is chosen by the shared `ClientToolPicker`, so this page looks
/// and behaves like the Codex account list next to it: live identity, saved
/// accounts, save-current, switch, delete.
struct ToolAccountsView: View {
    @ObservedObject var model: AppModel
    let tool: ExternalTool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var pendingDeletion: ToolAccountProfile?
    @ViewState private var pendingSwitch: ToolAccountProfile?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let notice = model.toolNotice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let live = model.toolLiveIdentities[tool] {
                Label(
                    "\(model.text("tool_current")): \(live)",
                    systemImage: "person.crop.circle.badge.checkmark"
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }

            let profiles = model.toolProfiles[tool] ?? []
            if profiles.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(model.text("tool_no_saved"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                CappedScrollList(items: profiles, limit: 6) { items in
                    VStack(spacing: 6) {
                        ForEach(items) { profile in
                            ToolAccountRowView(
                                profile: profile,
                                isActive: model.toolActiveProfileIDs[tool] == profile.id,
                                switchTitle: model.text("tool_switch"),
                                deleteTitle: model.text("tool_delete"),
                                activeTitle: model.text("tool_active"),
                                onSwitch: { pendingSwitch = profile },
                                onDelete: { pendingDeletion = profile }
                            )
                        }
                    }
                }
            }

            Button {
                Task { await model.saveCurrentToolAccount(tool) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.down.to.line.compact")
                    Text(model.text("tool_save_current"))
                        .fixedSize()
                    Spacer()
                    if model.isToolBusy { ProgressView().controlSize(.small) }
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 8)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(model.isToolBusy || model.isMutating)

            Text(model.text(tool == .claudeCode ? "claude_restart_hint" : "antigravity_restart_hint"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .onAppear { model.loadToolAccounts() }
        .alert(
            pendingDeletion.map { model.format("tool_delete_confirm", $0.displayTitle) } ?? "",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            )
        ) {
            Button(model.text("tool_delete"), role: .destructive) {
                if let profile = pendingDeletion {
                    Task { await model.deleteToolAccount(profile) }
                }
                pendingDeletion = nil
            }
            Button(model.text("cancel"), role: .cancel) { pendingDeletion = nil }
        }
        .alert(
            pendingSwitch?.displayTitle ?? "",
            isPresented: Binding(
                get: { pendingSwitch != nil },
                set: { if !$0 { pendingSwitch = nil } }
            )
        ) {
            Button(model.text("tool_switch")) {
                if let profile = pendingSwitch {
                    Task { await model.switchToolAccount(profile) }
                }
                pendingSwitch = nil
            }
            Button(model.text("cancel"), role: .cancel) { pendingSwitch = nil }
        } message: {
            if let profile = pendingSwitch {
                Text(model.text(profile.tool == .claudeCode ? "claude_restart_hint" : "antigravity_restart_hint"))
            }
        }
        .animation(SwitcherDesign.motion(reduceMotion: reduceMotion), value: model.toolProfiles[tool]?.map(\.id))
    }
}
