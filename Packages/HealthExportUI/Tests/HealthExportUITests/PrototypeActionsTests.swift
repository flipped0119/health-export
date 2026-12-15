import Foundation
@testable import HealthExportUI
import Testing

@Suite("HTTP 状态码边界")
struct HTTPStatusBoundaryTests {
    @Test(arguments: [100, 101, 199, 300, 301, 302, 304, 399, 0, -1, 99, 600, 999])
    func nonErrorRangesAreNotRetryable(status: Int) throws {
        let code = try #require(ExportErrorCodeDisplay.from(httpStatus: status))
        #expect(code == .unexpectedResponse)
        #expect(!code.isRetryable)
        #expect(code.fixAction == .editDestination)
    }

    @Test(arguments: [500, 502, 599])
    func fiveHundredsStayRetryable(status: Int) {
        #expect(ExportErrorCodeDisplay.from(httpStatus: status) == .serverUnavailable)
    }

    @Test func successRangeEdges() {
        #expect(ExportErrorCodeDisplay.from(httpStatus: 200) == nil)
        #expect(ExportErrorCodeDisplay.from(httpStatus: 299) == nil)
    }
}

@MainActor
@Suite("错误横幅动作")
struct FixActionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func authErrorOpensEditorInsteadOfSyncing() throws {
        let store = PrototypeStore(scenario: .failing, now: now)
        let item = try #require(store.automations.first { $0.lastError == .authFailed })
        let runsBefore = store.runs.count
        #expect(store.performFix(.authFailed, automationID: item.id) == .openedEditor(item.id))
        #expect(store.navigation.path(for: store.navigation.tab).last == .automation(item.id))
        #expect(store.runs.count == runsBefore)
        #expect(store.automations.first { $0.id == item.id }?.lastError == .authFailed)
    }

    @Test func editorAlreadyOpenExpandsDestinationWithoutDuplicatePush() throws {
        let store = PrototypeStore(scenario: .failing, now: now)
        let item = try #require(store.automations.first)
        store.performFix(.authFailed, automationID: item.id)
        store.performFix(.authFailed, automationID: item.id)
        #expect(store.navigation.path(for: store.navigation.tab) == [.automation(item.id)])
        #expect(store.editorDrafts[.automation(item.id)]?.expandedStep == "destination")
    }

    @Test func permissionErrorAsksViewToOpenSettings() {
        let store = PrototypeStore(scenario: .permissionDenied, now: now)
        #expect(store.performFix(.healthPermissionDenied, automationID: nil) == .openSystemSettings)
        #expect(SystemSettingsLink.url != nil)
    }

    @Test func retryableErrorRetries() throws {
        let store = PrototypeStore(scenario: .failing, now: now)
        let item = try #require(store.automations.first)
        #expect(store.performFix(.serverUnavailable, automationID: item.id) == .retried(item.id))
        #expect(store.automations.first { $0.id == item.id }?.backlogCount == 0)
    }

    @Test func noActionCodesAndUnknownAutomationDoNothing() {
        let store = PrototypeStore(scenario: .failing, now: now)
        #expect(store.performFix(.rateLimited, automationID: store.automations.first?.id) == .noAction)
        #expect(store.performFix(.serverUnavailable, automationID: UUID()) == .noAction)
        #expect(store.performFix(.authFailed, automationID: nil) == .noAction)
    }
}

@MainActor
@Suite("测试发送、指标与草稿")
struct EditorDraftTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func sendReflectsDraft() throws {
        let store = PrototypeStore(scenario: .normal, now: now)
        var item = try #require(store.automations.first)
        let ok = store.testSend(item)
        #expect(ok.succeeded)
        #expect(ok.summary.contains("\(item.metrics.count) 条样本"))

        item.metrics = []
        #expect(store.testSend(item).error == .payloadRejected)

        item.metrics = ["步数"]
        item.lastError = .authFailed
        #expect(store.testSend(item).error == .authFailed)

        item.lastError = nil
        item.destinationID = UUID()
        #expect(store.testSend(item).error == .endpointNotFound)
    }

    @Test func unreachableDestinationFailsTestSend() throws {
        let store = PrototypeStore(scenario: .failing, now: now)
        let unreachable = try #require(store.destinations.first { $0.reachable == false })
        var item = try #require(store.automations.first)
        item.destinationID = unreachable.id
        item.lastError = nil
        #expect(store.testSend(item).error == .serverUnavailable)
    }

    @Test func metricToggleIsIdempotentAndOrdered() {
        let base = AutomationDisplay(name: "x", destinationID: UUID(), metrics: ["心率", "自定义"])
        let twice = base.settingMetric("步数", enabled: true).settingMetric("步数", enabled: true)
        #expect(twice.metrics == ["步数", "心率", "自定义"])
        #expect(twice.settingMetric("心率", enabled: false).metrics == ["步数", "自定义"])
        #expect(base.settingMetric("睡眠", enabled: false).metrics == base.metrics)
    }

    @Test func saveExistingDraftUpdatesAutomation() throws {
        let store = PrototypeStore(scenario: .normal, now: now)
        let item = try #require(store.automations.first)
        let route = PrototypeRoute.automation(item.id)
        #expect(!store.hasUnsavedChanges(route))
        var state = store.draft(for: route)
        state.automation.name = "改名"
        store.editorDrafts[route] = state
        #expect(store.hasUnsavedChanges(route))
        store.saveDraft(route)
        #expect(store.automations.first { $0.id == item.id }?.name == "改名")
        #expect(store.editorDrafts[route] == nil)
        #expect(!store.hasUnsavedChanges(route))
    }

    @Test func discardRestoresSavedVersion() throws {
        let store = PrototypeStore(scenario: .normal, now: now)
        let item = try #require(store.automations.first)
        let route = PrototypeRoute.automation(item.id)
        var state = store.draft(for: route)
        state.automation.metrics = []
        store.editorDrafts[route] = state
        store.discardDraft(route)
        #expect(store.draft(for: route).automation == item)
    }

    @Test func newAutomationSaveAppendsAndLeavesEditor() {
        let store = PrototypeStore(scenario: .normal, now: now)
        store.navigation.setPath([.newAutomation], for: store.navigation.tab)
        let count = store.automations.count
        store.editorDrafts[.newAutomation] = store.draft(for: .newAutomation)
        #expect(store.hasUnsavedChanges(.newAutomation))
        store.saveDraft(.newAutomation)
        #expect(store.automations.count == count + 1)
        #expect(store.navigation.path(for: store.navigation.tab).isEmpty)
    }

    @Test func newAutomationDiscardLeavesEditorWithoutAdding() {
        let store = PrototypeStore(scenario: .normal, now: now)
        store.navigation.setPath([.newAutomation], for: store.navigation.tab)
        let count = store.automations.count
        store.editorDrafts[.newAutomation] = store.draft(for: .newAutomation)
        store.discardDraft(.newAutomation)
        #expect(store.automations.count == count)
        #expect(store.navigation.path(for: store.navigation.tab).isEmpty)
    }

    @Test func saveWithoutDraftIsNoOp() {
        let store = PrototypeStore(scenario: .normal, now: now)
        #expect(store.saveDraft(.newAutomation) == nil)
    }
}

#if os(iOS)
    @Suite("折叠屏模拟")
    struct FoldSimulatorTests {
        @Test func reduceMotionDisablesAnimation() {
            #expect(FoldSimulatorView.transition(reduceMotion: true) == nil)
            #expect(FoldSimulatorView.transition(reduceMotion: false) != nil)
            #expect(FoldPosture.folded.toggled == .unfolded)
            #expect(FoldPosture.unfolded.toggled == .folded)
        }
    }
#endif

#if !os(watchOS)
    @MainActor
    @Suite("共享 store")
    struct SharedStoreTests {
        @Test func optionsInitAppliesScenarioAndScreen() {
            let store = PrototypeStore(options: PrototypeLaunchOptions(screen: .history, scenario: .failing))
            #expect(store.scenario == .failing)
            #expect(store.navigation.tab == .history)
        }
    }
#endif
