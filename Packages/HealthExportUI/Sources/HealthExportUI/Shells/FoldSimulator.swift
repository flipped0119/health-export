#if os(iOS)
    import SwiftUI

    /// 折叠屏模拟器：没有可用的折叠屏 iPhone 模拟器时，在 iPad 模拟器里按两种容器宽度渲染同一个原型。
    /// 只改容器尺寸与 size class，原型本身不识别设备型号；切换时共用同一个 store，验证状态保持。
    public enum FoldPosture: String, Sendable, CaseIterable {
        case folded, unfolded

        /// 近似尺寸（pt）：折叠态取 6.1 英寸直板机，展开态取约 7.8 英寸、接近 4:3 的内屏。
        var size: CGSize { self == .folded ? CGSize(width: 393, height: 852) : CGSize(width: 780, height: 960) }
        var sizeClass: UserInterfaceSizeClass { self == .folded ? .compact : .regular }
        var label: String { self == .folded ? "折叠态 · compact" : "展开态 · regular" }
        var toggled: FoldPosture { self == .folded ? .unfolded : .folded }
    }

    public struct FoldSimulatorView: View {
        @State private var store: PrototypeStore
        @State private var posture: FoldPosture
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private let toggleAfter: Double?

        public init(options: PrototypeLaunchOptions, posture: FoldPosture, toggleAfter: Double? = nil) {
            let store = PrototypeStore(scenario: options.scenario)
            store.navigation = options.screen.initialNavigation(store: store)
            _store = State(initialValue: store)
            _posture = State(initialValue: posture)
            self.toggleAfter = toggleAfter
        }

        public var body: some View {
            VStack(spacing: HESpacing.s) {
                Text("模拟 \(posture.label) · \(Int(posture.size.width))×\(Int(posture.size.height)) pt")
                    .font(HEFont.caption).foregroundStyle(.secondary)
                PrototypeShell(store: store)
                    .environment(\.horizontalSizeClass, posture.sizeClass)
                    .frame(width: posture.size.width, height: posture.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 28))
                    .overlay(RoundedRectangle(cornerRadius: 28).stroke(.secondary.opacity(0.4), lineWidth: 2))
                    .animation(Self.transition(reduceMotion: reduceMotion), value: posture)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.gray.opacity(0.12))
            // .task 随视图消失自动取消，不会在离开后仍切换外壳。
            .task {
                guard let toggleAfter else { return }
                do { try await Task.sleep(for: .seconds(toggleAfter)) } catch { return }
                posture = posture.toggled
            }
        }

        /// 减弱动态效果时外壳切换不做动画（ui-ux-spec §2.3）。
        static func transition(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .smooth(duration: 0.35)
        }
    }
#endif
