# Health Export (iOS / iPadOS / macOS / watchOS) — Repository Guidelines

在修改代码前，先阅读 `ARCHITECTURE.md` 了解平台边界与模块分层。

## 强制工程约束

1. **崩溃安全（由 `ci/check_engineering_guards.sh` 静态检查）**：
   - 严禁在生产代码（`Apps/*/Sources`、`Packages/*/Sources`）中使用 `try!`、`as!`、`fatalError()`、`preconditionFailure()`。
   - 严禁使用 `Dictionary(uniqueKeysWithValues:)`，统一改用 `Dictionary(..., uniquingKeysWith: { _, latest in latest })`。
   - 所有 `CheckedContinuation` 必须保证精确 resume 一次且无泄漏路径。
   - 涉及受 TCC 保护的框架（`HealthKit`、后台任务等）时，对应平台的 `Info.plist` 必须声明完整的 `NS*UsageDescription`（如 `NSHealthShareUsageDescription`）。
   - 所有持久化 `Codable` 模型保持向前/向后兼容（新增字段提供默认值，枚举对未知值安全降级）。

2. **模块与平台边界**：
   - `HealthExportCore` 保持纯 Swift 6，不引入 `SwiftUI`、`UIKit`、`AppKit`、`WatchKit` 或 `HealthKit`，保证可在命令行直接 `swift test`。
   - macOS 原生不支持 `HealthKit`，不得在跨平台共享层直接写死 HealthKit 调用；统一通过 `HealthDataSource` 协议解耦。
   - 严禁提交 `.xcodeproj` / `.xcworkspace`（统一维护 `project.yml`）、签名文件（`.p8`、`.p12`、`.mobileprovision`、`Config.xcconfig`）、任何私钥/Token、内网地址或个人路径。

3. **测试与验证（每次改动必填）**：
   - 每个新功能与 bug 修复都必须补充单元测试（含正常路径、失败/取消路径与边界条件），测试使用内存实现与 `URLProtocol` mock，不依赖真实网络或本机状态。
   - 提交前执行 `bash ci/run_all_tests.sh` 并确保全部通过。
   - 单个 Swift 源文件尽量控制在 600 行以内，保持职责单一。
