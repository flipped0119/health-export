#if DEBUG
    import AppKit

    /// 仅 Debug：`-HEPrototypeSnapshot <png 路径>` 启动后自截主窗口并退出，用于设计稿截图。
    /// 走 cacheDisplay，不需要「屏幕录制」权限；毛玻璃无法离屏渲染，截图前改为窗口内不透明底色；
    /// 已知局限：macOS 27 悬浮侧栏面板不在视图树里，截图中侧栏为空白，结构以规范线框为准。
    /// `-HEPrototypeAppearance light|dark` 固定外观，不受系统设置影响。
    @MainActor
    enum WindowSnapshot {
        private static var scheduled = false

        static func scheduleIfRequested(arguments: [String]) {
            if let mode = value(after: "-HEPrototypeAppearance", in: arguments) {
                NSApp.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
            }
            guard !scheduled, let path = value(after: "-HEPrototypeSnapshot", in: arguments) else { return }
            scheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                MainActor.assumeIsolated {
                    capture(to: URL(fileURLWithPath: path))
                    exit(0)
                }
            }
        }

        private static func value(after flag: String, in arguments: [String]) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }

        private static func hideVibrancy(in view: NSView) {
            if let effect = view as? NSVisualEffectView {
                effect.blendingMode = .withinWindow
                effect.material = .windowBackground
                effect.state = .inactive
            }
            view.subviews.forEach(hideVibrancy)
        }

        private static func capture(to url: URL) {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                  let view = window.contentView?.superview ?? window.contentView else { return }
            hideVibrancy(in: view)
            window.backgroundColor = .windowBackgroundColor
            view.layoutSubtreeIfNeeded()
            view.display()
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
#endif
