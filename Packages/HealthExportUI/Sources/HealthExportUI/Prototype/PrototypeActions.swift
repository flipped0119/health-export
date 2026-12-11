import Foundation

/// 错误横幅按钮执行后的结果；需要平台能力（打开系统设置）的由视图层完成。
public enum FixOutcome: Equatable, Sendable {
    case openedEditor(UUID)
    case openSystemSettings
    case retried(UUID)
    case testSent(UUID)
    case noAction
}

/// 「测试发送」的模拟结果：只依据草稿本身推算，不发网络请求。
public struct TestSendResult: Equatable, Sendable {
    public var error: ExportErrorCodeDisplay?
    public var summary: String
    public var succeeded: Bool { error == nil }
}

/// 编辑器「数据」一段可选的指标，顺序即展示顺序。
public enum PrototypeMetricCatalog {
    public static let all = ["步数", "心率", "静息心率", "HRV", "睡眠", "训练"]
}

public extension AutomationDisplay {
    /// 开关一个指标：保持目录顺序、不重复；目录外的已有指标保留在末尾。
    func settingMetric(_ metric: String, enabled: Bool) -> AutomationDisplay {
        var set = Set(metrics)
        if enabled { set.insert(metric) } else { set.remove(metric) }
        var ordered = PrototypeMetricCatalog.all.filter(set.contains)
        for extra in metrics where set.contains(extra) && !ordered.contains(extra) {
            ordered.append(extra)
        }
        var copy = self
        copy.metrics = ordered
        return copy
    }
}

public extension PrototypeStore {
    /// 与启动参数一致的 store；Mac 主窗口与菜单栏共用同一个实例。
    convenience init(options: PrototypeLaunchOptions) {
        self.init(scenario: options.scenario)
        #if !os(watchOS)
            navigation = options.screen.initialNavigation(store: self)
        #endif
    }

    /// 按错误码执行修复动作：编辑目标、重试、测试发送；打开系统设置交给视图层。
    @discardableResult
    func performFix(_ code: ExportErrorCodeDisplay, automationID: UUID?) -> FixOutcome {
        switch code.fixAction {
        case .openSettings:
            return .openSystemSettings
        case .none:
            return .noAction
        case .editDestination:
            guard let automationID, automations.contains(where: { $0.id == automationID }) else { return .noAction }
            let route = PrototypeRoute.automation(automationID)
            var path = navigation.path(for: navigation.tab)
            if path.last == route {
                // 已在该自动化的编辑器里：直接展开「目标」一段。
                var state = draft(for: route)
                state.expandedStep = "destination"
                editorDrafts[route] = state
            } else {
                path.append(route)
                navigation.setPath(path, for: navigation.tab)
            }
            return .openedEditor(automationID)
        case .retryNow:
            guard let automationID, automations.contains(where: { $0.id == automationID }) else { return .noAction }
            simulateSync(automationID)
            return .retried(automationID)
        case .testSend:
            guard let automationID, automations.contains(where: { $0.id == automationID }) else { return .noAction }
            let route = PrototypeRoute.automation(automationID)
            var state = draft(for: route)
            state.testResult = testSend(state.automation)
            editorDrafts[route] = state
            return .testSent(automationID)
        }
    }

    /// 模拟测试发送：目标缺失、未选数据、已有不可重试错误都如实失败，成功时按勾选指标估算条数与大小。
    func testSend(_ automation: AutomationDisplay) -> TestSendResult {
        guard let destination = destination(for: automation) else {
            return TestSendResult(error: .endpointNotFound, summary: "未选择目标")
        }
        if let error = automation.lastError, !error.isRetryable {
            return TestSendResult(error: error, summary: "\(error.rawValue) · \(error.title)")
        }
        if destination.reachable == false {
            return TestSendResult(error: .serverUnavailable, summary: "\(destination.name) 无法连接")
        }
        guard !automation.metrics.isEmpty else {
            return TestSendResult(error: .payloadRejected, summary: "没有勾选任何数据，未发送")
        }
        let count = automation.metrics.count
        let bytes = 182 * count
        return TestSendResult(error: nil, summary: "HTTP 200 · \(count) 条样本 · \(HEFormat.bytes(bytes)) · \(destination.name)")
    }
}

extension PrototypeStore {
    /// 草稿与已保存版本不同（新建自动化始终视为有改动）。
    func hasUnsavedChanges(_ route: PrototypeRoute) -> Bool {
        guard let state = editorDrafts[route] else { return false }
        guard case let .automation(id) = route, let saved = automations.first(where: { $0.id == id }) else { return true }
        return state.automation != saved
    }

    /// 保存草稿：已有自动化原地更新，新建的追加到列表；保存后清掉草稿并离开新建页。
    @discardableResult
    func saveDraft(_ route: PrototypeRoute) -> AutomationDisplay? {
        guard let state = editorDrafts[route] else { return nil }
        let item = state.automation
        if let index = automations.firstIndex(where: { $0.id == item.id }) {
            automations[index] = item
        } else {
            automations.append(item)
        }
        editorDrafts[route] = nil
        if route == .newAutomation { popIfTop(route) }
        return item
    }

    /// 放弃草稿：回到已保存版本；新建页直接退出。
    func discardDraft(_ route: PrototypeRoute) {
        editorDrafts[route] = nil
        if route == .newAutomation { popIfTop(route) }
    }

    private func popIfTop(_ route: PrototypeRoute) {
        var path = navigation.path(for: navigation.tab)
        guard path.last == route else { return }
        path.removeLast()
        navigation.setPath(path, for: navigation.tab)
    }
}
