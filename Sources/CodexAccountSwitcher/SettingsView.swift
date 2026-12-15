import SwiftUI
import SwitcherCore

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater
    let onBack: () -> Void
    @ViewState private var settingsClient: SwitcherClientTool?
    @ViewState private var claudeDirDraft = ""
    @ViewState private var geminiDirDraft = ""
    @ViewState private var claudeManualBaseURL = ""
    @ViewState private var claudeManualToken = ""
    @ViewState private var claudeManualModel = ""
    @ViewState private var claudeFetchedModels: [String] = []
    @ViewState private var claudeFetchError: String?
    @ViewState private var isFetchingClaudeModels = false
    @ViewState private var didLoadClaudeManual = false

    var body: some View {
        VStack(spacing: 0) {
            PopoverHeader(
                title: settingsClient?.displayName ?? model.text("settings"),
                backTitle: model.text("back"),
                onBack: {
                    if settingsClient == nil { onBack() } else { settingsClient = nil }
                }
            )
            Divider()

            toolSettingsContent
        }
        .background(SwitcherDesign.canvas)
        .tint(SwitcherDesign.accent)
        .accentColor(SwitcherDesign.accent)
        .font(SwitcherDesign.body)
        .controlSize(.small)
        .onAppear { model.refreshLaunchAtLoginStatus(); model.loadToolAccounts() }
    }

    enum Section: Hashable {
        case general, updates, codexDisplay, automation, claudeCode, antigravity

        static func sections(for client: SwitcherClientTool?) -> [Section] {
            switch client {
            case nil: return [.general, .updates]
            case .codex: return [.codexDisplay, .automation]
            case .claudeCode: return [.claudeCode]
            case .antigravity: return [.antigravity]
            }
        }
    }

    private var clientList: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("client_settings")
            VStack(spacing: 2) {
                ForEach(SwitcherClientTool.allCases) { client in
                    let pinned = model.pinnedClients.contains(client)
                    let pinTitle = model.format(pinned ? "unpin_client" : "pin_client", client.displayName)
                    HStack(spacing: 4) {
                        Button {
                            model.togglePin(client)
                        } label: {
                            Image(systemName: pinned ? "pin.fill" : "pin")
                                .foregroundStyle(pinned ? SwitcherDesign.accent : .secondary)
                                .frame(width: 28, height: 30)
                        }
                        .accessibilityLabel(pinTitle)
                        .help(pinTitle)
                        .disabled(!pinned && model.pinnedClients.count >= AppModel.pinLimit)
                        Button {
                            settingsClient = client
                        } label: {
                            HStack(spacing: 9) {
                                ClientIcon(client: client)
                                Text(client.displayName)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .padding(6)
                        }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
            .padding(5)
            .modifier(SurfaceCard())
            .padding(.horizontal, SwitcherDesign.inset)
            Text(model.text("client_pin_hint"))
                .font(SwitcherDesign.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, SwitcherDesign.inset)
                .padding(.top, 6)
        }
    }

    private var toolSettingsContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                if settingsClient == nil { clientList }
                ForEach(Section.sections(for: settingsClient), id: \.self) { section in
                    switch section {
                    case .general: generalSettings
                    case .updates: updatesSettings
                    case .codexDisplay: codexDisplaySettings
                    case .automation: automationSettings
                    case .claudeCode: claudeToolSettings
                    case .antigravity: antigravityToolSettings
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .id(settingsClient)
        .frame(height: 550)
    }

    private var claudeToolSettings: some View {
        VStack(spacing: 0) {
                sectionLabel("settings_claude_code")
                VStack(spacing: 0) {
                    settingRow("tool_mirror_credentials_file") {
                        settingSwitch(
                            "tool_mirror_credentials_file",
                            isOn: Binding(
                                get: { model.toolClientSettings.claudeMirrorCredentialsFile },
                                set: { model.setClaudeMirrorCredentialsFile($0) }
                            ))
                    }
                    Text(model.text("tool_mirror_hint"))
                        .foregroundStyle(.secondary)
                        .modifier(SettingsDetail())
                    rowDivider
                    settingRow("tool_config_dir") {
                        Text(model.resolvedClaudeConfigDirPath)
                            .font(.system(size: 11).monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.text("tool_config_dir_hint"))
                            .foregroundStyle(.secondary)
                        TextField(model.text("tool_dir_override_placeholder"), text: $claudeDirDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { model.setClaudeConfigDirOverride(claudeDirDraft) }
                            .onAppear { claudeDirDraft = model.toolClientSettings.claudeConfigDirOverride }
                    }
                    .modifier(SettingsDetail())
                    rowDivider
                    settingRow("tool_current") {
                        Text(model.toolLiveIdentities[.claudeCode] ?? "—")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    rowDivider
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.text("tool_claude_manual_hint"))
                            .foregroundStyle(.secondary)
                        FormField(title: model.text("api_base_url")) {
                            TextField(model.text("api_base_url"), text: $claudeManualBaseURL)
                                .accessibilityLabel(model.text("api_base_url"))
                        }
                        FormField(title: model.text("api_key")) {
                            SecureField(model.text("api_key"), text: $claudeManualToken)
                                .accessibilityLabel(model.text("api_key"))
                        }
                        HStack(spacing: 8) {
                            Button {
                                Task { await fetchClaudeModels() }
                            } label: {
                                Label(
                                    isFetchingClaudeModels ? model.text("fetching_models") : model.text("fetch_models"),
                                    systemImage: "arrow.down.circle")
                            }
                            .disabled(
                                claudeManualBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || claudeManualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    || isFetchingClaudeModels)
                            Spacer(minLength: 0)
                            Button(model.text("tool_claude_manual_clear")) { clearClaudeManual() }
                                .buttonStyle(.borderless)
                        }
                        if !claudeFetchedModels.isEmpty {
                            Picker(model.text("available_models"), selection: $claudeManualModel) {
                                Text(model.text("manual_model_id_placeholder")).tag("")
                                ForEach(claudeFetchedModels, id: \.self) { id in
                                    Text(verbatim: id).tag(id)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }
                        if let claudeFetchError {
                            Text(claudeFetchError).foregroundStyle(.red)
                        }
                        FormField(title: model.text("manual_model_id")) {
                            TextField(model.text("manual_model_id_placeholder"), text: $claudeManualModel)
                                .accessibilityLabel(model.text("manual_model_id"))
                        }
                        if !claudeManualModel.isEmpty && !ManualAPIConfiguration.validModelID(claudeManualModel) {
                            Text(model.text("invalid_model_id")).foregroundStyle(.red)
                        }
                        Button(model.text("tool_claude_manual_save")) { saveClaudeManual() }
                            .buttonStyle(.bordered)
                            .disabled(
                                !claudeManualModel.isEmpty
                                    && !ManualAPIConfiguration.validModelID(claudeManualModel))
                    }
                    .modifier(SettingsDetail())
                    .onAppear { loadClaudeManualDrafts() }
                }
                .modifier(SurfaceCard())
                .padding(.horizontal, 12)
        }
    }

    private var antigravityToolSettings: some View {
        VStack(spacing: 0) {
                sectionLabel("settings_antigravity")
                VStack(spacing: 0) {
                    settingRow("tool_reopen_antigravity") {
                        settingSwitch(
                            "tool_reopen_antigravity",
                            isOn: Binding(
                                get: { model.toolClientSettings.antigravityReopenAfterSwitch },
                                set: { model.setAntigravityReopenAfterSwitch($0) }
                            ))
                    }
                    Text(model.text("tool_reopen_hint"))
                        .foregroundStyle(.secondary)
                        .modifier(SettingsDetail())
                    rowDivider
                    settingRow("tool_gemini_dir") {
                        Text(model.resolvedGeminiDirPath)
                            .font(.system(size: 11).monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.text("tool_gemini_dir_hint"))
                            .foregroundStyle(.secondary)
                        TextField(model.text("tool_dir_override_placeholder"), text: $geminiDirDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { model.setAntigravityGeminiDirOverride(geminiDirDraft) }
                            .onAppear { geminiDirDraft = model.toolClientSettings.antigravityGeminiDirOverride }
                    }
                    .modifier(SettingsDetail())
                    rowDivider
                    settingRow("tool_current") {
                        Text(model.toolLiveIdentities[.antigravity] ?? "—")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    rowDivider
                    Text(model.text("tool_manual_model_unavailable"))
                        .foregroundStyle(.secondary)
                        .modifier(SettingsDetail())
                }
                .modifier(SurfaceCard())
                .padding(.horizontal, 12)
        }
    }

    private var generalSettings: some View {
        VStack(spacing: 0) {
            sectionLabel("settings_general")
            VStack(spacing: 0) {
                settingRow("launch_at_login") {
                    settingSwitch(
                        "launch_at_login",
                        isOn: Binding(
                            get: { model.launchesAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        ))
                }
                if model.launchAtLoginRequiresApproval || model.launchAtLoginUnavailable {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(
                            model.text(
                                model.launchAtLoginRequiresApproval
                                    ? "launch_at_login_requires_approval" : "launch_at_login_unavailable")
                        )
                        .foregroundStyle(.orange)
                        if model.launchAtLoginRequiresApproval {
                            Button(model.text("open_system_settings")) { model.openLoginItemsSettings() }
                                .buttonStyle(.link)
                        }
                    }
                    .modifier(SettingsDetail())
                }
                rowDivider
                settingRow("language") {
                    Picker(
                        model.text("language"),
                        selection: Binding(
                            get: { model.settings.language },
                            set: { language in Task { await model.setLanguage(language) } }
                        )
                    ) {
                        Text(model.text("system_default")).tag(AppLanguage.system)
                        Text(model.text("english")).tag(AppLanguage.english)
                        Text(model.text("simplified_chinese")).tag(AppLanguage.simplifiedChinese)
                        Text(model.text("italian")).tag(AppLanguage.italian)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
            .modifier(SurfaceCard())
            .padding(.horizontal, 12)
        }
    }

    private var codexDisplaySettings: some View {
        VStack(spacing: 0) {
            sectionLabel("settings_codex_display")
            VStack(spacing: 0) {
                settingRow("show_menu_bar_percentage") {
                    settingSwitch(
                        "show_menu_bar_percentage",
                        isOn: Binding(
                            get: { model.settings.showsMenuBarPercentage },
                            set: { enabled in Task { await model.setShowsMenuBarPercentage(enabled) } }
                        ))
                }
                rowDivider
                settingRow("status_bar_usage_window") {
                    Picker(
                        model.text("status_bar_usage_window"),
                        selection: Binding(
                            get: { model.settings.statusBarUsageWindow },
                            set: { window in Task { await model.setStatusBarUsageWindow(window) } }
                        )
                    ) {
                        Text(model.text("five_hour")).tag(StatusBarUsageWindow.fiveHour)
                        Text(model.text("weekly")).tag(StatusBarUsageWindow.weekly)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                rowDivider
                settingRow("show_five_hour_usage") {
                    settingSwitch(
                        "show_five_hour_usage",
                        isOn: Binding(
                            get: { model.settings.showsFiveHourUsage },
                            set: { enabled in Task { await model.setShowsFiveHourUsage(enabled) } }
                        ))
                }
                rowDivider
                settingRow("popover_account_rows") {
                    Picker(
                        model.text("popover_account_rows"),
                        selection: Binding(
                            // Legacy saved values below five are treated as five.
                            get: {
                                PopoverAccountRows(
                                    rawValue: max(
                                        model.settings.popoverAccountRows.rawValue,
                                        PopoverAccountRows.five.rawValue))
                                    ?? .five
                            },
                            set: { rows in Task { await model.setPopoverAccountRows(rows) } }
                        )
                    ) {
                        ForEach([PopoverAccountRows.five, .eight], id: \.self) { rows in
                            Text(rows.rawValue.formatted()).tag(rows)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
            .modifier(SurfaceCard())
            .padding(.horizontal, 12)
        }
    }

    private var automationSettings: some View {
        VStack(spacing: 0) {
                    sectionLabel("settings_automation")
                    VStack(spacing: 0) {
                        settingRow("auto_reset") {
                            settingSwitch(
                                "auto_reset",
                                isOn: Binding(
                                    get: { model.settings.autoResetEnabled },
                                    set: { enabled in Task { await model.setAutoResetEnabled(enabled) } }
                                ))
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(model.text("auto_reset_hint"))
                                .foregroundStyle(.secondary)
                            Button(model.text("open_reset_log")) { model.revealResetExpiryLog() }
                                .buttonStyle(.link)
                        }
                        .modifier(SettingsDetail())

                        rowDivider
                        settingRow("low_usage_reminder") {
                            Picker(
                                model.text("low_usage_reminder"),
                                selection: Binding(
                                    get: { model.settings.lowUsageThreshold },
                                    set: { threshold in Task { await model.chooseLowUsageThreshold(threshold) } }
                                )
                            ) {
                                Text(model.text("low_usage_off")).tag(nil as Int?)
                                ForEach(AppSettings.lowUsageThresholdRange, id: \.self) { percent in
                                    Text("\(percent)%").tag(Optional(percent))
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
                        }

                    }
                    .modifier(SurfaceCard())
                    .padding(.horizontal, 12)

        }
    }

    private var updatesSettings: some View {
        VStack(spacing: 0) {
                    sectionLabel("settings_updates")
                    VStack(spacing: 0) {
                        settingRow("automatically_check_updates") {
                            settingSwitch(
                                "automatically_check_updates",
                                isOn: Binding(
                                    get: { updater.automaticallyChecks },
                                    set: { updater.setAutomaticallyChecks($0) }
                                ))
                        }
                        Text(model.text("update_check_hint"))
                            .foregroundStyle(.secondary)
                            .modifier(SettingsDetail())
                        rowDivider
                        HStack(spacing: 12) {
                            Text(model.format("current_version", updater.currentVersion))
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            Button(model.text("check_for_updates")) { updater.checkForUpdates() }
                                .buttonStyle(.bordered)
                                .fixedSize()
                                .disabled(
                                    (!updater.canCheckForUpdates && updater.availableVersion == nil)
                                        || updater.isInstalling || model.isMutating || model.isAddingAccount)
                        }
                        .modifier(SettingsRowLayout())
                        if let error = updater.lastError {
                            Text(model.text("update_check_failed") + " " + error)
                                .foregroundStyle(.orange)
                                .modifier(SettingsDetail())
                        }
                    }
                    .modifier(SurfaceCard())
                    .padding(.horizontal, 12)
                }
    }

    private func loadClaudeManualDrafts() {
        guard !didLoadClaudeManual else { return }
        didLoadClaudeManual = true
        claudeManualBaseURL = model.claudeManualAPIConfiguration.baseURL
        claudeManualToken = model.claudeManualAPIConfiguration.authToken
        claudeManualModel = model.claudeManualAPIConfiguration.modelID
    }

    private func saveClaudeManual() {
        model.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration(
            baseURL: claudeManualBaseURL, authToken: claudeManualToken, modelID: claudeManualModel))
        didLoadClaudeManual = false
        loadClaudeManualDrafts()
    }

    private func clearClaudeManual() {
        claudeManualBaseURL = ""
        claudeManualToken = ""
        claudeManualModel = ""
        claudeFetchedModels = []
        claudeFetchError = nil
        model.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration())
    }

    private func fetchClaudeModels() async {
        isFetchingClaudeModels = true
        claudeFetchError = nil
        defer { isFetchingClaudeModels = false }
        do {
            let models = try await ModelListClient().fetchModels(
                domain: claudeManualBaseURL, key: claudeManualToken)
            claudeFetchedModels = models
            if claudeManualModel.isEmpty, let first = models.first {
                claudeManualModel = first
            }
        } catch let error as ModelListError {
            claudeFetchError = error.message(language: model.settings.language)
        } catch {
            claudeFetchError = error.localizedDescription
        }
    }


    private var rowDivider: some View {
        Divider().padding(.horizontal, SwitcherDesign.inset)
    }

    private func sectionLabel(_ key: String) -> some View {
        Text(model.text(key))
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SwitcherDesign.inset)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }

    private func settingRow<Control: View>(
        _ key: String, @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            Text(model.text(key))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control()
        }
        .modifier(SettingsRowLayout())
    }

    private func settingSwitch(_ key: String, isOn: Binding<Bool>) -> some View {
        Toggle(model.text(key), isOn: isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .fixedSize()
    }
}

private struct SettingsRowLayout: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, SwitcherDesign.inset)
            .padding(.vertical, 8)
            .frame(minHeight: 42)
    }
}

private struct SettingsDetail: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 11))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SwitcherDesign.inset)
            .padding(.bottom, 10)
    }
}
