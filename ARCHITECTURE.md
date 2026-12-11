# Architecture

本文档定义 `health-export` 的模块边界、平台能力差异与演进路线。

## 1. 第一性原理与平台边界

Apple 各平台对 `HealthKit.framework` 的支持并不对等，架构设计必须正视这一底层约束，而不是在业务代码里到处散落 `#if os(...)`：

| 平台 | HealthKit 可用性 | 角色与职责 |
| --- | --- | --- |
| **iOS** | 完整可用（含后台投递） | 主采集与自动化执行引擎：`HKObserverQuery`、`enableBackgroundDelivery`、`BGTaskScheduler`、手动导出、App Intents、Widgets |
| **iPadOS** | iPadOS 17+ 原生可用 | 完整健康数据访问（经 iCloud Health 同步）+ 宽屏分栏仪表盘、自动化配置、历史区间回补与批量导出 |
| **watchOS** | 完整可用 | 手腕端传感器直采、运动完成后即时触发同步、离线队列缓存、表盘复杂功能与快捷触发 |
| **macOS** | **原生不可用** | **配置中心与同步伴侣**：通过 iCloud / CloudKit 同步自动化规则、同步状态、运行日志与脱敏快照；支持编辑 REST/HA/MQTT 配置、载荷结构调试、本地导出 JSON/CSV/GPX、菜单栏状态监控与局域网接收端测试 |

因此，核心引擎 `HealthExportCore` **严禁直接 `import HealthKit` 或 `import SwiftUI`**。所有 HealthKit 读取都抽象在 `HealthDataSource` 协议之后：
- iOS / iPadOS / watchOS 注入 `HealthKitDataSource`（后续独立模块 `HealthExportHealthKit`）。
- macOS 注入 `CloudSnapshotDataSource`（读取移动端经 iCloud / CloudKit 同步的快照与元数据）。
- 单元测试注入 `InMemoryHealthDataSource`，在 macOS 命令行 `swift test` 下毫秒级跑完全部核心逻辑。

## 2. 分层与模块规划

```text
Apps/
├── iOS       (iOS + iPadOS, Universal 1,2)
├── macOS     (macOS Companion & Command Center)
└── watchOS   (Apple Watch App)
       │
       ▼
Packages/
├── HealthExportCore          [已建立] 纯 Swift 6：领域模型、HAE v2 JSON/CSV/GPX 序列化、
│                                     ExportDestination 协议、REST Webhook、增量游标与协调器
├── HealthExportHealthKit     [规划中] HealthKit 授权、类型目录、聚合查询、HKObserverQuery、
│                                     HKWorkoutRoute / ECG 读取与 HKQueryAnchor 持久化
├── HealthExportSync          [规划中] CloudKit / iCloud 配置与快照同步、WatchConnectivity、
│                                     后台任务调度（BGTaskScheduler / WKRefresh）、死信重试队列
├── HealthExportDestinations  [规划中] Home Assistant、MQTT、iCloud Drive、WebDAV / S3 适配
└── HealthExportUI            [规划中] 跨平台 SwiftUI 组件、自动化编辑器、运行日志与载荷预览
```

## 3. 核心数据流

```text
HealthDataSource (HealthKit / CloudSnapshot / Mock)
        │  增量拉取（按 Anchor 或时间窗）
        ▼
ExportCoordinator
        │  1. 校验权限与约束（网络/电量/去重）
        │  2. 聚合与单位归一化
        │  3. 序列化（JSON v2 / CSV / GPX）
        ▼
ExportDestination (REST / Home Assistant / MQTT / File)
        │  成功 -> 原子推进 AnchorStore + 写 ExportRunLog
        │  失败 -> 保留旧 Anchor + 入重试队列（指数退避）
        ▼
Sync / UI Observers（状态回显与 CloudKit 同步到 macOS / watchOS）
```

### 关键不变量

1. **先送达再推进游标**：`AnchorStore` 只有在 `ExportDestination.send(...)` 确认成功后才能提交新游标；部分失败或网络中断绝不丢数据。
2. **凭据零落盘明文**：Webhook Token、Basic 密码、MQTT 凭据与 HA Long-Lived Access Token 只存系统 Keychain（共享 Keychain Access Group 按需开启），自动化配置 JSON 与导出日志中只存 `credentialRef` 并在日志层脱敏。
3. **向后兼容的 Codable**：所有持久化的自动化配置、游标元数据和载荷模型使用向后兼容的 `Codable` 定义（新增字段带默认值，未知枚举保留 fallback），确保跨版本升级不崩不丢配置。
4. **Swift 6 严格并发**：全部模块开启 `SWIFT_STRICT_CONCURRENCY = complete`，核心模型满足 `Sendable`，状态协调器通过 `actor` 保证串行一致性。

## 4. 里程碑路线

- **M0（当前）**：多平台工程骨架、`HealthExportCore` 领域模型 + HAE v2 JSON/CSV/GPX 序列化 + REST Webhook 目标 + `ExportCoordinator` + 工程守卫与单测。
- **M1（MVP：Core + 公开接收协议）**：Core 修复、样本级去重（HealthKit 样本 UUID）、空页不盲目推进游标、接收协议 v1 与参考接收端。
- **M2（v1）**：首项为 watchOS 独立上报（与 PR #2 设计对齐），随后 `HealthExportHealthKit`、iPhone 手动导出、Keychain、后台投递与 REST / Home Assistant / MQTT 目标。
- **M3（v2）**：CloudKit 配置与快照同步、macOS 控制台与菜单栏、watchOS 训练触发与复杂功能、扩展目标端。
详见 `docs/design/architecture-roadmap.md` §3。
