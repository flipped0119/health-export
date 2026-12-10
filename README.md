# Health Export

开源的原生 Apple 生态健康数据自动导出工具，覆盖 **iOS、iPadOS、macOS 与 watchOS**，对标并扩展 App Store 上 Health Auto Export 的核心能力。

## 为什么做这个项目

- **原生、开源、可审计**：健康数据是最敏感的个人数据；采集、聚合、脱敏、凭据存储与网络外发全链路透明可控。
- **兼容既有生态**：原生兼容 Health Auto Export v2 JSON 载荷格式，可直接对接现有 Home Assistant、InfluxDB / Grafana、Webhook 与自建数据库接收端。
- **跨平台统一体验**：iOS、iPadOS、watchOS 原生直连 HealthKit；macOS 作为原生控制台与同步伴侣（通过 iCloud / CloudKit 与移动端协同配置、查看同步历史、管理导出目标与本地落盘）。

## 核心功能规划

| 领域 | 能力 |
| --- | --- |
| **数据类型** | 150+ HealthKit 指标（心率/HRV/血氧/步数/能量/体征/营养/呼吸等）、睡眠分期、运动记录、GPS 路线（`HKWorkoutRoute`）、心电图（ECG）与心搏序列、症状与心境 |
| **聚合与增量** | 按秒/分/时/日/周/月聚合（sum / avg / min / max / raw）、单位偏好、基于 `HKQueryAnchor` 的断点增量同步与历史区间回补 |
| **导出格式** | JSON（HAE v2 兼容格式 + 版本化原生 Schema）、CSV、GPX 1.1（运动轨迹） |
| **自动化目标** | REST API / Webhook（自定义 Header / Bearer / Basic / Gzip / 指数退避重试与离线死信队列）、Home Assistant、MQTT（含 Discovery）、iCloud Drive / 本地目录 |
| **后台调度** | `HKObserverQuery` + `enableBackgroundDelivery`、`BGAppRefreshTask` / `BGProcessingTask`、Wi-Fi / 充电 / 电量约束、Apple Shortcuts（App Intents） |
| **平台矩阵** | **iOS / iPadOS**：完整采集 + 自动化 + 手动导出；**watchOS**：手腕端独立采集、运动结束触发与状态小组件；**macOS**：自动化配置中心、同步监控、载荷预览、本地文件导出与菜单栏状态 |

## 仓库结构

```text
health-export/
├── project.yml                  # XcodeGen 工程声明（iOS / iPadOS / macOS / watchOS）
├── Config.defaults.xcconfig     # 默认构建配置（签名项由本地 Config.xcconfig 覆盖）
├── Packages/
│   └── HealthExportCore/        # 纯 Swift 6 跨平台核心引擎（模型、序列化、目标协议、调度器）
├── Apps/
│   ├── iOS/                     # iOS & iPadOS App（TARGETED_DEVICE_FAMILY=1,2）
│   ├── macOS/                   # macOS 原生伴侣与控制台 App
│   └── watchOS/                 # watchOS 独立/伴侣 App
├── ci/                          # 工程安全守卫与全量测试脚本
├── ARCHITECTURE.md              # 架构设计与平台边界说明
└── CLAUDE.md                    # 工程协作与代码质量规范
```

## 快速开始

### 运行核心包测试（仅需 Swift 6+ 工具链）

```bash
bash ci/run_all_tests.sh
```

### 生成 Xcode 工程（需安装 Xcode 与 XcodeGen）

```bash
cp Config.xcconfig.example Config.xcconfig
# 在 Config.xcconfig 中填入你自己的 DEVELOPMENT_TEAM 与 Bundle ID 前缀
xcodegen generate
open HealthExport.xcodeproj
```

## 许可

[MIT License](LICENSE)
