import Foundation
import HealthExportCore
import Observation

/// 原型演示场景：同一套页面在不同数据状态下的表现，供 #Preview 与截图使用。
public enum PrototypeScenario: String, Sendable, CaseIterable {
    case normal, empty, loading, failing, permissionDenied
}

/// 原型页面可直达的入口（启动参数 `-HEPrototypeScreen <rawValue>`）。
public enum PrototypeScreen: String, Sendable, CaseIterable {
    case overview, destinations, automations, history, editor, runDetail, backfill, onboarding
    /// Mac 菜单栏弹窗（截图时放进普通窗口）、watch 复杂功能画廊。
    case menubar, complications
}

/// 内存假数据仓库。不读 HealthKit、不发网络请求，所有操作只改内存。
@MainActor
@Observable
public final class PrototypeStore {
    public var scenario: PrototypeScenario
    public var now: Date
    public var destinations: [DestinationDisplay]
    public var automations: [AutomationDisplay]
    public var runs: [RunRecordDisplay]
    public var isSyncing = false
    /// 与宽度无关的导航状态，外壳切换（折叠屏展开、分屏改宽度）时从这里恢复。
    var navigation = AdaptiveNavigation()
    /// 编辑中的表单按路由保存在 store 里，不放在视图 @State，外壳替换时不丢。
    var editorDrafts: [PrototypeRoute: EditorDraft] = [:]

    public init(scenario: PrototypeScenario = .normal, now: Date = Date()) {
        self.scenario = scenario
        self.now = now
        let data = PrototypeFixtures.make(scenario: scenario, now: now)
        destinations = data.destinations
        automations = data.automations
        runs = data.runs
    }

    public var isLoading: Bool { scenario == .loading }
    public var healthPermissionDenied: Bool { scenario == .permissionDenied }

    /// 概览页的总状态取所有已启用自动化里最差的一个。
    public var overallStatus: SyncStatus {
        let order: [SyncStatus] = [.actionRequired, .failing, .stale, .neverRun, .ok, .paused]
        let statuses = Set(automations.map { $0.status(now: now) })
        return order.first(where: statuses.contains) ?? .neverRun
    }

    public var lastSuccess: Date? { automations.compactMap(\.lastSuccess).max() }
    public var totalBacklog: Int { automations.reduce(0) { $0 + $1.backlogCount } }

    /// 原型直达编辑器时优先打开有错误的自动化。
    public var editorFocus: AutomationDisplay? {
        automations.first { $0.lastError != nil } ?? automations.last
    }

    public func destination(for automation: AutomationDisplay) -> DestinationDisplay? {
        destinations.first { $0.id == automation.destinationID }
    }

    public func runs(for automationID: UUID?) -> [RunRecordDisplay] {
        let filtered = automationID.map { id in runs.filter { $0.automationID == id } } ?? runs
        return filtered.sorted { $0.startedAt > $1.startedAt }
    }

    public func automationName(_ id: UUID) -> String {
        automations.first { $0.id == id }?.name ?? "已删除的自动化"
    }

    /// 模拟一次手动同步：成功则清空积压与失败计数，并插入一条运行记录。
    public func simulateSync(_ automationID: UUID) {
        guard let index = automations.firstIndex(where: { $0.id == automationID }) else { return }
        var item = automations[index]
        let count = max(item.backlogCount, 12)
        item.lastSuccess = now
        item.lastTrigger = .manual
        item.backlogCount = 0
        item.consecutiveFailures = 0
        item.lastError = nil
        automations[index] = item
        runs.append(RunRecordDisplay(
            automationID: automationID, startedAt: now, duration: 1.4, trigger: .manual,
            outcome: .succeeded, recordCount: count, bytes: count * 180
        ))
    }

    public func toggle(_ automationID: UUID) {
        guard let index = automations.firstIndex(where: { $0.id == automationID }) else { return }
        automations[index].isEnabled.toggle()
    }
}

/// 编辑器未保存的草稿与展开的步骤。
struct EditorDraft: Equatable, Sendable {
    var automation: AutomationDisplay
    var expandedStep: String? = "data"
    var testResult: TestSendResult?
}

extension PrototypeStore {
    /// 取出（必要时创建）某个编辑路由的草稿；新建自动化时以默认值起步。
    func draft(for route: PrototypeRoute) -> EditorDraft {
        if let existing = editorDrafts[route] { return existing }
        let base: AutomationDisplay = if case let .automation(id) = route, let found = automations.first(where: { $0.id == id }) {
            found
        } else {
            AutomationDisplay(name: "新的自动化", destinationID: destinations.first?.id ?? UUID(), metrics: ["步数", "心率"])
        }
        return EditorDraft(automation: base)
    }
}
