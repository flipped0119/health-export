import Foundation

enum PrototypeTab: Hashable, Sendable { case overview, destinations, automations, history }

enum SidebarItem: Hashable, Sendable { case overview, destinations, history, automation(UUID) }

/// 宽度无关的导航状态：紧凑宽度（Tab + 每个 Tab 的栈）与常规宽度（侧栏选中 + 详情栈）
/// 是同一份状态的两种投影。折叠屏折叠/展开、iPad 分屏改宽度时外壳整体替换，
/// 但当前页、选中项都从这里恢复，不会丢。
struct AdaptiveNavigation: Equatable, Sendable {
    var tab: PrototypeTab = .overview
    var paths: [PrototypeTab: [PrototypeRoute]] = [:]

    func path(for tab: PrototypeTab) -> [PrototypeRoute] { paths[tab] ?? [] }

    mutating func setPath(_ path: [PrototypeRoute], for tab: PrototypeTab) { paths[tab] = path }

    /// 常规宽度的侧栏选中项：自动化 Tab 栈底是某个自动化时，侧栏直接选中它。
    var sidebarSelection: SidebarItem {
        switch tab {
        case .overview: .overview
        case .destinations: .destinations
        case .history: .history
        case .automations:
            if case let .automation(id) = path(for: .automations).first { .automation(id) } else { .overview }
        }
    }

    /// 常规宽度详情栏的栈：被侧栏吸收的栈底不再重复压栈。
    var detailPath: [PrototypeRoute] {
        if case .automation = sidebarSelection { return Array(path(for: .automations).dropFirst()) }
        if tab == .automations { return path(for: .automations) }
        return path(for: tab)
    }

    mutating func select(_ item: SidebarItem) {
        switch item {
        case .overview: tab = .overview
        case .destinations: tab = .destinations
        case .history: tab = .history
        case let .automation(id):
            tab = .automations
            if path(for: .automations).first != .automation(id) { setPath([.automation(id)], for: .automations) }
        }
    }

    mutating func setDetailPath(_ path: [PrototypeRoute]) {
        if case let .automation(id) = sidebarSelection {
            setPath([.automation(id)] + path, for: .automations)
        } else {
            setPath(path, for: tab)
        }
    }
}
