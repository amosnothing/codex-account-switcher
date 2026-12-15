import SwiftUI
import SwitcherCore

struct ManageAccountsView: View {
    @ObservedObject var model: AppModel
    let onBack: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var page: ManageAccountsPage = .accounts
    @ViewState private var note = ""
    @ViewState private var noteError: String?

    var body: some View {
        VStack(spacing: 0) {
            PopoverHeader(
                title: headerTitle,
                backTitle: model.text("back"),
                onBack: navigateBack
            )

            Divider()

            if page == .accounts {
                ClientToolPicker(model: model, onManage: nil)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider()
            }

            Group {
                switch page {
                case .accounts:
                    toolAccountList
                case .clientEditor(let profile):
                    ClientConfigurationForm(model: model, client: model.selectedClientTool, editing: profile) {
                        page = .accounts
                    }
                case .route(let account):
                    routePage(account)
                case .editManualConfiguration(let account):
                    ManualConfigurationForm(model: model, editingID: account.id) { page = .accounts }
                        .id(account.id)
                case .manualConfiguration:
                    ManualConfigurationForm(model: model) { page = .accounts }
                case .openRouterConfiguration:
                    ManualConfigurationForm(model: model, draft: .openRouter()) { page = .accounts }
                case .editNote(let account):
                    editNote(account)
                case .remove(let account):
                    removePage(account)
                }
            }
            .id(page.animationKey)
            .transition(.opacity)
        }
        .animation(SwitcherDesign.motion(reduceMotion: reduceMotion), value: page.animationKey)
        .font(SwitcherDesign.body)
        .tint(SwitcherDesign.accent)
        .accentColor(SwitcherDesign.accent)
        .background(SwitcherDesign.canvas)
    }

    private var headerTitle: String {
        switch page {
        case .accounts:
            model.text("accounts")
        case .clientEditor(let profile):
            model.text(profile == nil ? "add_manual_configuration" : "edit_manual_configuration")
        case .route:
            model.text("start_routing")
        case .editManualConfiguration:
            model.text("edit_manual_configuration")
        case .manualConfiguration:
            model.text("add_manual_configuration")
        case .openRouterConfiguration:
            model.text("add_openrouter_configuration")
        case .editNote:
            model.text("edit_account_note")
        case .remove(let account):
            model.format("remove_title", account.confirmationTitle)
        }
    }

    private func navigateBack() {
        switch page {
        case .accounts:
            onBack()
        case .clientEditor, .remove, .editNote, .manualConfiguration, .openRouterConfiguration,
            .editManualConfiguration, .route:
            page = .accounts
        }
    }

    @ViewBuilder
    private var toolAccountList: some View {
        switch model.selectedClientTool {
        case .codex:
            accountList
        case .claudeCode, .deepSeek, .workBuddy:
            ToolAccountsView(model: model, client: model.selectedClientTool) { profile in
                page = .clientEditor(profile)
            }
            .id(model.selectedClientTool)
        }
    }

    private var accountList: some View {
        VStack(spacing: 0) {
            Button {
                Task { await model.recoverCodexAccount() }
            } label: {
                Label(model.text("restore_official_account"), systemImage: "arrow.uturn.backward.circle")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .disabled(model.isMutating || model.isRoutingBusy || model.isAddingAccount)
            if let target = model.routingTarget {
                HStack {
                    Text(model.format("routing_active", target.preferredTitle)).font(.caption)
                    Spacer()
                    Button(model.text("return_to_direct")) { Task { await model.stopRouting() } }
                }
                .padding(10)
                .disabled(model.isMutating || model.isRoutingBusy)
                Divider()
            }
            if model.accounts.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(model.text("no_accounts"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                CappedScrollList(items: model.accounts, limit: 6) { items in
                    managedRows(items)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Button {
                    if model.isAddingAccount {
                        model.cancelAddingAccount()
                    } else {
                        model.addAccount()
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: model.isAddingAccount ? "xmark" : "plus")
                            .frame(width: 14)
                        Text(model.text(model.isAddingAccount ? "cancel_add_account" : "add_account"))
                            .fixedSize()
                        Spacer(minLength: 4)
                        signInHint
                        if model.isAddingAccount {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuietButtonStyle())
                .disabled((model.isMutating || model.isRoutingBusy) && !model.isAddingAccount)

                HStack(spacing: 6) {
                    Button {
                        page = .manualConfiguration
                    } label: {
                        Label(model.text("add_manual_configuration"), systemImage: "server.rack")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .frame(height: 34)
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button {
                        page = .openRouterConfiguration
                    } label: {
                        Label(model.text("add_openrouter_configuration"), systemImage: "network")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .frame(height: 34)
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                .disabled((model.isMutating || model.isRoutingBusy) || model.isAddingAccount)

                Button {
                    Task { await model.registerCurrentAccount() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .frame(width: 14)
                        Text(model.text("register_current_account"))
                        Spacer()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuietButtonStyle())
                .disabled((model.isMutating || model.isRoutingBusy) || model.isAddingAccount)
            }
            .padding(12)
        }
    }

    private func routePage(_ account: AccountProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.format("routing_to", account.preferredTitle)).font(.headline)
            Text(
                model.text("manual_switch_body")
            )
            .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(model.text("cancel")) { page = .accounts }
                Button(model.text("start_routing")) {
                    page = .accounts
                    Task { await model.switchAccount(to: account.id) }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(SwitcherDesign.inset)
        .disabled(model.isMutating || model.isRoutingBusy)
    }

    private func managedRows(_ accounts: [AccountProfile]) -> some View {
        let codexAccounts = accounts.filter { !$0.isManualConfiguration }
        let manualAccounts = accounts.filter { $0.isManualConfiguration }
        return VStack(spacing: 10) {
            if !codexAccounts.isEmpty {
                accountSection(title: model.text("codex_accounts_section"), accounts: codexAccounts)
            }
            if !manualAccounts.isEmpty {
                accountSection(title: model.text("manual_accounts_section"), accounts: manualAccounts)
            }
        }
        .padding(12)
    }

    private func accountSection(title: String, accounts: [AccountProfile]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 6) {
                ForEach(accounts) { account in
                    managedAccountRow(account)
                }
            }
        }
    }

    private var signInHint: some View {
        let hint = model.text(model.isAddingAccount ? "sign_in_pending_hint" : "sign_in_hint")
        return Text(hint)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(hint)
    }

    private func editNote(_ account: AccountProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(model.text("account_note"), text: $note)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(model.text("account_note"))
            Text(model.text("account_note_hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let noteError {
                Text(noteError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button(model.text("cancel")) { page = .accounts }
                    .buttonStyle(.bordered)
                Button(model.text("save_account_note")) {
                    Task {
                        do {
                            try await model.setAccountNote(id: account.id, note: note)
                            page = .accounts
                        } catch {
                            noteError = error.localizedDescription
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(SwitcherDesign.inset)
        .disabled((model.isMutating || model.isRoutingBusy))
    }

    private func removePage(_ account: AccountProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.text(account.isManualConfiguration && account.id == model.displayedActiveAccountID ? "manual_remove_active_body" : "remove_body"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                Button(model.text("cancel")) {
                    page = .accounts
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

                Button(model.text("remove"), role: .destructive) {
                    page = .accounts
                    Task { await model.removeAccount(id: account.id) }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .frame(maxWidth: .infinity)
                .disabled((model.isMutating || model.isRoutingBusy))
            }
        }
        .padding(SwitcherDesign.inset)
    }

    private func managedAccountRow(_ account: AccountProfile) -> some View {
        let title = account.inlineTitle
        return HStack(spacing: 9) {
            if model.accounts.count > 1 {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 28)
                    .contentShape(Rectangle())
                    .help(model.text("drag_to_reorder"))
                    .accessibilityLabel(model.text("drag_to_reorder"))
                    .draggable(account.id.uuidString)
            }

            Text(account.initials)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .frame(width: 28, height: 28)
                .foregroundStyle(.secondary)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(title)
                if account.isManualConfiguration {
                    HStack(spacing: 3) {
                        Image(systemName: account.resolvedConnectionMode == .direct ? "bolt.fill" : "arrow.triangle.branch")
                            .font(.system(size: 8, weight: .semibold))
                        Text(
                            model.text(
                                account.resolvedConnectionMode == .direct
                                    ? "manual_connection_direct" : "manual_connection_routing")
                        )
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 5)

            if account.isManualConfiguration, !model.activeIdentityConfirmed {
                Button(model.text("reapply_manual_configuration")) {
                    Task { await model.repairManualConfiguration(id: account.id) }
                }
                .font(.caption)
                .disabled(model.isMutating || model.isRoutingBusy)
            }
            if account.isManualConfiguration && account.resolvedConnectionMode == .routing {
                Button {
                    page = .route(account)
                } label: {
                    Image(systemName: "arrow.triangle.branch").frame(width: 25, height: 25)
                }
                .buttonStyle(QuietButtonStyle())
                .help(model.text("route_to_here"))
                .accessibilityLabel(model.text("route_to_here"))
                .disabled(model.isMutating || model.isRoutingBusy || model.isAddingAccount)
            }
            Button {
                if account.isManualConfiguration {
                    page = .editManualConfiguration(account)
                } else {
                    note = account.note ?? ""
                    noteError = nil
                    page = .editNote(account)
                }
            } label: {
                Image(systemName: "pencil")
                    .frame(width: 25, height: 25)
            }
            .buttonStyle(QuietButtonStyle())
            .help(
                model.text(
                    account.isManualConfiguration ? "edit_manual_configuration" : "edit_account_note")
            )
            .accessibilityLabel(
                model.text(
                    account.isManualConfiguration ? "edit_manual_configuration" : "edit_account_note")
            )
            .disabled((model.isMutating || model.isRoutingBusy) || model.isAddingAccount)

            if account.id == model.routingTarget?.id {
                Text(model.text("routing")).font(.system(size: 10.5)).foregroundStyle(.secondary)
            } else if account.id == model.activeAccountID {
                Text(model.text("active"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            if account.isManualConfiguration || account.id != model.activeAccountID {
                Button(role: .destructive) {
                    page = .remove(account)
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 25, height: 25)
                }
                .buttonStyle(QuietButtonStyle())
                .help(model.format("remove_title", account.confirmationTitle))
                .accessibilityLabel(model.format("remove_title", account.confirmationTitle))
                .disabled((model.isMutating || model.isRoutingBusy))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .modifier(SurfaceCard())
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            guard !(model.isMutating || model.isRoutingBusy), !model.isAddingAccount,
                let raw = items.first, let sourceID = UUID(uuidString: raw),
                sourceID != account.id,
                model.accounts.contains(where: { $0.id == sourceID })
            else { return false }
            Task { await model.moveAccount(id: sourceID, to: account.id) }
            return true
        }
    }
}

private enum ManageAccountsPage: Equatable {
    case clientEditor(ClientConfiguration?)
    case editManualConfiguration(AccountProfile)
    case route(AccountProfile)
    case manualConfiguration
    case openRouterConfiguration
    case accounts
    case remove(AccountProfile)
    case editNote(AccountProfile)

    var animationKey: Int {
        switch self {
        case .clientEditor: 6
        case .accounts: 0
        case .manualConfiguration: 1
        case .openRouterConfiguration: 1
        case .editManualConfiguration: 2
        case .route: 3
        case .editNote: 4
        case .remove: 5
        }
    }
}

struct PopoverHeader: View {
    let title: String
    let backTitle: String
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 27, height: 27)
                    .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityLabel(backTitle)
            .help(backTitle)

            Text(title)
                .font(SwitcherDesign.title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }
}

struct CappedScrollList<Item, Content: View>: View {
    let items: [Item]
    let limit: Int
    var maxHeight: CGFloat? = nil
    @ViewBuilder let content: ([Item]) -> Content

    var body: some View {
        if items.count <= limit && maxHeight == nil {
            content(items)
        } else {
            // Intrinsic height matches the capped row count under zero-height probes.
            content(Array(items.prefix(limit)))
                .hidden()
                .accessibilityHidden(true)
                .frame(maxHeight: maxHeight)
                .overlay {
                    ScrollableListOverlay { content(items) }
                }
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Wraps a scrollable list with a bottom fade that hints at more content,
/// plus a subtle "scroll for more" affordance while the list can scroll down.
struct ScrollableListOverlay<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var atBottom = false

    /// In the scroll view's named coordinate space the content bottom sits at
    /// the viewport height once scrolled to the end, and below it when the
    /// content fits without scrolling.
    static func isAtBottom(contentBottom: CGFloat, viewportHeight: CGFloat) -> Bool {
        contentBottom <= viewportHeight + 1
    }

    var body: some View {
        ScrollView {
            content()
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ScrollReachabilityKey.self,
                            value: ScrollMetrics(
                                contentBottom: geo.frame(in: .named("scrollable-list")).maxY)
                        )
                    }
                )
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: ScrollReachabilityKey.self,
                    value: ScrollMetrics(viewportHeight: geo.size.height)
                )
            })
        .coordinateSpace(name: "scrollable-list")
        .onPreferenceChange(ScrollReachabilityKey.self) { metrics in
            atBottom = Self.isAtBottom(
                contentBottom: metrics.contentBottom, viewportHeight: metrics.viewportHeight)
        }
        .overlay(alignment: .bottom) {
            bottomFade
        }
    }

    private var bottomFade: some View {
        LinearGradient(
            colors: [
                SwitcherDesign.canvas.opacity(0),
                SwitcherDesign.canvas.opacity(0.85),
                SwitcherDesign.canvas,
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 22)
        .allowsHitTesting(false)
        .opacity(atBottom ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: atBottom)
    }
}

private struct ScrollMetrics: Equatable {
    var contentBottom: CGFloat = .greatestFiniteMagnitude
    var viewportHeight: CGFloat = 0
}

private struct ScrollReachabilityKey: PreferenceKey {
    static let defaultValue = ScrollMetrics()
    static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) {
        let next = nextValue()
        value.contentBottom = min(value.contentBottom, next.contentBottom)
        if next.viewportHeight > 0 {
            value.viewportHeight = next.viewportHeight
        }
    }
}
