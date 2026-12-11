import Foundation
@testable import HealthExportUI
import Testing

@Suite("折叠屏 / 宽度切换的导航状态")
struct AdaptiveNavigationTests {
    let a = UUID()
    let b = UUID()

    @Test func compactEditorMapsToSidebarSelectionAndBack() {
        var nav = AdaptiveNavigation(tab: .automations)
        nav.setPath([.automation(a), .run(b)], for: .automations)
        #expect(nav.sidebarSelection == .automation(a))
        #expect(nav.detailPath == [.run(b)])
        // 展开后在详情栏再压一层，折叠回去时紧凑栈完整保留。
        nav.setDetailPath([.run(b), .backfill])
        #expect(nav.path(for: .automations) == [.automation(a), .run(b), .backfill])
    }

    @Test func automationsListWithoutSelectionFallsBackToOverview() {
        let nav = AdaptiveNavigation(tab: .automations)
        #expect(nav.sidebarSelection == .overview)
        #expect(nav.detailPath.isEmpty)
    }

    @Test func selectingSidebarKeepsOtherTabStacks() {
        var nav = AdaptiveNavigation(tab: .history)
        nav.setPath([.run(b)], for: .history)
        nav.select(.automation(a))
        #expect(nav.tab == .automations)
        nav.select(.history)
        #expect(nav.detailPath == [.run(b)])
        // 重复选中同一个自动化不清空其下层栈。
        nav.select(.automation(a))
        nav.setDetailPath([.backfill])
        nav.select(.automation(a))
        #expect(nav.path(for: .automations) == [.automation(a), .backfill])
    }

    @Test func switchingAutomationReplacesStack() {
        var nav = AdaptiveNavigation()
        nav.select(.automation(a))
        nav.setDetailPath([.backfill])
        nav.select(.automation(b))
        #expect(nav.path(for: .automations) == [.automation(b)])
    }

    @Test @MainActor func editorDraftSurvivesShellRebuild() {
        let store = PrototypeStore(scenario: .normal)
        let route = PrototypeRoute.newAutomation
        var draft = store.draft(for: route)
        #expect(draft.automation.name == "新的自动化")
        draft.automation.name = "未保存的输入"
        draft.expandedStep = "format"
        store.editorDrafts[route] = draft
        // 外壳重建后重新取草稿，拿到的是同一份。
        #expect(store.draft(for: route).automation.name == "未保存的输入")
        #expect(store.draft(for: route).expandedStep == "format")
    }

    @Test @MainActor func launchScreenSeedsNavigation() {
        let store = PrototypeStore(scenario: .failing)
        let nav = PrototypeScreen.editor.initialNavigation(store: store)
        #expect(nav.tab == .automations)
        if let focus = store.editorFocus { #expect(nav.sidebarSelection == .automation(focus.id)) }
    }
}

@Suite("折叠屏模拟启动参数")
struct FoldLaunchOptionTests {
    @Test func parsesFoldAndToggle() {
        let o = PrototypeLaunchOptions(arguments: ["app", "-HEPrototypeFold", "folded", "-HEPrototypeFoldToggleAfter", "3"])
        #expect(o.fold == "folded")
        #expect(o.foldToggleAfter == 3)
    }

    @Test func rejectsUnknownPostureAndNegativeDelay() {
        let o = PrototypeLaunchOptions(arguments: ["app", "-HEPrototypeFold", "tablet", "-HEPrototypeFoldToggleAfter", "-1"])
        #expect(o.fold == nil)
        #expect(o.foldToggleAfter == nil)
        #expect(PrototypeLaunchOptions(arguments: ["app"]).fold == nil)
    }
}
