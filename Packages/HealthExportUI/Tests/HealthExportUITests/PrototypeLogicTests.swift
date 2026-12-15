import Foundation
@testable import HealthExportUI
import Testing

@Suite("诚实状态推导")
struct SyncStatusTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func disabledIsPausedEvenWithErrors() {
        #expect(SyncStatus.derive(isEnabled: false, lastSuccess: nil, consecutiveFailures: 3, lastError: .authFailed, now: now) == .paused)
    }

    @Test func nonRetryableErrorNeedsUser() {
        #expect(SyncStatus
            .derive(isEnabled: true, lastSuccess: now, consecutiveFailures: 1, lastError: .authFailed, now: now) == .actionRequired)
    }

    @Test func retryableErrorIsFailing() {
        #expect(SyncStatus.derive(isEnabled: true, lastSuccess: now, consecutiveFailures: 2, lastError: .timeout, now: now) == .failing)
    }

    @Test func neverRun() {
        #expect(SyncStatus.derive(isEnabled: true, lastSuccess: nil, consecutiveFailures: 0, lastError: nil, now: now) == .neverRun)
    }

    @Test func staleBoundary() {
        let atLimit = now.addingTimeInterval(-6 * 3600)
        let past = now.addingTimeInterval(-6 * 3600 - 1)
        #expect(SyncStatus.derive(isEnabled: true, lastSuccess: atLimit, consecutiveFailures: 0, lastError: nil, now: now) == .ok)
        #expect(SyncStatus.derive(isEnabled: true, lastSuccess: past, consecutiveFailures: 0, lastError: nil, now: now) == .stale)
    }
}

@Suite("错误码规范")
struct ErrorCodeTests {
    @Test(arguments: [
        (200, nil),
        (204, nil),
        (401, ExportErrorCodeDisplay.authFailed),
        (403, .authFailed),
        (404, .endpointNotFound),
        (408, .timeout),
        (413, .payloadRejected),
        (429, .rateLimited),
        (500, .serverUnavailable),
        (503, .serverUnavailable)
    ] as [(Int, ExportErrorCodeDisplay?)])
    func httpMapping(status: Int, expected: ExportErrorCodeDisplay?) {
        #expect(ExportErrorCodeDisplay.from(httpStatus: status) == expected)
    }

    @Test func everyCodeHasActionableCopy() {
        for code in ExportErrorCodeDisplay.allCases {
            #expect(!code.title.isEmpty)
            #expect(code.suggestion.count >= 10)
            #expect(!code.suggestion.contains("未知错误"))
            #expect(code.rawValue.hasPrefix("E_"))
        }
    }

    @Test func configErrorsAreNotRetried() {
        #expect(!ExportErrorCodeDisplay.authFailed.isRetryable)
        #expect(!ExportErrorCodeDisplay.payloadRejected.isRetryable)
        #expect(ExportErrorCodeDisplay.serverUnavailable.isRetryable)
    }
}

@Suite("文案格式化")
struct FormatTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func relative() {
        #expect(HEFormat.relative(nil, now: now) == "从未")
        #expect(HEFormat.relative(now.addingTimeInterval(-30), now: now) == "刚刚")
        #expect(HEFormat.relative(now.addingTimeInterval(-18 * 60), now: now) == "18 分钟前")
        #expect(HEFormat.relative(now.addingTimeInterval(-26 * 3600), now: now) == "1 天前")
        #expect(HEFormat.relative(now.addingTimeInterval(60), now: now) == "刚刚")
    }

    @Test func headlineNeverSaysSynced() {
        for status in SyncStatus.allCases {
            let text = HEFormat.headline(status: status, lastSuccess: now, backlog: 3, now: now)
            #expect(!text.contains("已同步"))
            #expect(!text.isEmpty)
        }
    }
}

@Suite("原型仓库与启动参数")
@MainActor
struct StoreTests {
    @Test func failingScenarioNeedsUser() {
        let store = PrototypeStore(scenario: .failing)
        #expect(store.overallStatus == .actionRequired)
        #expect(store.totalBacklog > 0)
    }

    @Test func emptyScenario() {
        let store = PrototypeStore(scenario: .empty)
        #expect(store.automations.isEmpty)
        #expect(store.overallStatus == .neverRun)
        #expect(store.lastSuccess == nil)
    }

    @Test func syncClearsFailureAndRecordsRun() throws {
        let store = PrototypeStore(scenario: .failing)
        let target = try #require(store.automations.first { $0.lastError != nil })
        let before = store.runs.count
        store.simulateSync(target.id)
        let after = try #require(store.automations.first { $0.id == target.id })
        #expect(after.backlogCount == 0 && after.lastError == nil && after.lastTrigger == .manual)
        #expect(store.runs.count == before + 1)
        #expect(store.runs(for: target.id).first?.trigger == .manual)
    }

    @Test func unknownIDsAreIgnored() {
        let store = PrototypeStore()
        let snapshot = store.automations
        store.simulateSync(UUID())
        store.toggle(UUID())
        #expect(store.automations == snapshot)
        #expect(store.automationName(UUID()) == "已删除的自动化")
    }

    @Test func launchOptions() {
        let opts = PrototypeLaunchOptions(arguments: ["app", "-HEPrototypeScreen", "history", "-HEPrototypeScenario", "failing"])
        #expect(opts == PrototypeLaunchOptions(screen: .history, scenario: .failing))
        #expect(PrototypeLaunchOptions(arguments: ["-HEPrototypeScreen"]) == PrototypeLaunchOptions())
        #expect(PrototypeLaunchOptions(arguments: ["-HEPrototypeScreen", "bogus"]).screen == .overview)
        #expect(PrototypeLaunchOptions.requested(in: ["-HEPrototypeScenario", "empty"]))
        #expect(!PrototypeLaunchOptions.requested(in: ["app"]))
    }
}
