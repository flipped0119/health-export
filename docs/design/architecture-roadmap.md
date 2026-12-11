# 架构评审与迭代路线（2026-12）

> 输入：`ARCHITECTURE.md`、现有代码（`HealthExportCore` 约 580 行 + 1 个测试文件）、竞品调研 `docs/research/competitors-2026-12.md`。
> 本文是对 `ARCHITECTURE.md` 的评审与细化；落地后把结论回写进 `ARCHITECTURE.md`，本文保留为决策记录。

## 1. 现状评审

### 1.1 做得对的

- 平台能力表与「Core 不 import HealthKit/SwiftUI」边界正确，且有 `ci/check_engineering_guards.sh` 静态守卫。
- 「先送达再推进游标」不变量已在 `ExportCoordinator` 实现并有测试。
- 凭据只存 `credentialRef`，`HTTPTransport` / `CredentialProvider` 可注入，测试不碰网络。
- `project.yml` + `.gitignore` 已排除工程文件与签名材料。

### 1.2 问题（按严重度）

| # | 严重度 | 位置 | 问题 | 建议 |
| --- | --- | --- | --- | --- |
| P1 | 高 | `ExportAutomation`、`ExportFormat` 等 | 用合成 `Codable`：新增字段时旧数据缺 key 直接解码失败；枚举遇未知值抛错。**违反 CLAUDE.md「持久化 Codable 向前/向后兼容」** | 手写 `init(from:)`，所有字段 `decodeIfPresent ?? 默认`；枚举实现 `unknown(String)` 降级或 `RawRepresentable` + fallback；加「旧 JSON 夹具」回归测试 |
| P2 | 高 | `ExportCoordinator.run` | actor 在 `await` 处可重入：同一自动化被后台投递与 BGTask 同时触发时会**重复发送且游标竞争**（后写覆盖先写，可能回退） | 每个 automation 一把 in-flight 锁（`[UUID: Task]`），重复触发合并到同一个 Task；游标保存用 CAS（`expected previous`） |
| P3 | 高 | 增量语义 | `SyncAnchor` 只适合原始样本；对 `aggregation = hour/day`，当前桶未封口时推进游标会**永久漏掉桶内后续数据** | 拆成 `SampleAnchor`（HKQueryAnchor）与 `WindowCursor`（最后一个已封口桶的结束时间）；开窗桶重复发送，靠幂等键去重 |
| P4 | 中 | `RESTWebhookDestination` | ① 允许 `http` 且会带 Bearer → 明文泄露 token；② `extraHeaders` 写在 `Content-Type` 之后、`Authorization` 之前：有 `credentialRef` 时 `Authorization` 不会被覆盖，但 `Content-Type` 会被覆盖，无凭据时 `Authorization` 可由 `extraHeaders` 任意设置；③ 错误不分可重试/不可重试；④ 无幂等键；⑤ 无分片 | http 仅在无凭据或显式「局域网例外」时允许；保留头名单（`Content-Type`、`Authorization`、`Idempotency-Key` 由 Core 统一设置，`extraHeaders` 中同名项拒绝保存）；`DeliveryError.retryable/permanent`；`Idempotency-Key: <automationID>-<batchHash>`；按字节分片 |
| P5 | 中 | `ExportCoordinator` | `isEnabled`、`wifiOnly` 未生效；错误用 `String(describing:)` 进日志，可能带出 URL 查询串里的密钥 | 约束检查前置为 `RunPolicy`（注入网络/电量状态）；`errorMessage` 改为结构化 `ExportErrorCode` + 脱敏摘要 |
| P6 | 中 | `HealthExportSerializer` | CSV 丢弃训练；未防 CSV 公式注入（`=`,`+`,`-`,`@` 开头）；`ISO8601DateFormatter` 丢小数秒且固定 UTC，日聚合对用户「当天」有歧义；`schemaVersion` 不是 HAE 字段，「HAE 兼容」声明不可验证 | 序列化器拆成 `ExportEncoder` 协议 + 每种格式一个实现；CSV 单元格前缀 `'` 转义；时间带时区偏移；HAE 兼容另设 `haeV2` 编码器，用真实样本夹具做 golden test |
| P7 | 低 | `project.yml` / Info.plist | watchOS App 没有 `WKApplication`/伴随声明是否满足 watchOS 11 独立安装需要确认；Release 与 Debug 共用同一 xcconfig；`deploymentTarget` 与 Package 平台版本两处维护 | Release 单独 xcconfig（关闭 testability 等）；版本号以 `Config.defaults.xcconfig` 为单一来源 |
| P8 | 低 | 工程 | 无 CI、无 PR/Issue 模板、无 lint；`ARCHITECTURE.md` 写「iPadOS 17+」与部署目标 18.0 不一致 | 本分支落地 CI 与模板；文档统一为 18.0 |

## 2. 目标模块划分

依赖方向单向向下，括号内为可依赖的平台框架。

```text
Apps/{iOS,macOS,watchOS}          组合根：依赖注入、场景、Info.plist/entitlements
        │
        ▼
HealthExportUI        (SwiftUI)   设计系统 Tokens、通用组件、自动化编辑器、运行时间线、载荷预览
        │
        ├────────────► HealthExportFeatures（按需拆）  ManualExport / Automations / History / Settings 的 ViewModel
        ▼
HealthExportSync      (BackgroundTasks, WatchConnectivity, CloudKit)
                                  Scheduler 协议 + BGTask/WKRefresh 实现、配置与快照同步、离线重试队列持久化
HealthExportHealthKit (HealthKit) HealthKitDataSource、类型目录、统计查询、Observer + 后台投递、锚点序列化
HealthExportDestinations (Network, Security)
                                  Keychain CredentialProvider、HA（REST /api/states 或 webhook）、MQTT、文件/iCloud Drive、WebDAV/S3
        │
        ▼
HealthExportCore      (Foundation only)
                                  领域模型、编码器（HAE v2 / JSON / CSV / GPX）、ExportDestination/Scheduler/DataSource 协议、
                                  ExportCoordinator、RunPolicy、重试策略、DestinationRegistry、内存实现
```

### 关键设计决策

1. **SwiftPM 本地包 + XcodeGen，不上 Bazel/Tuist**：模块数预计 ≤ 8，SwiftPM 已能由编译器强制边界；Telegram 的 Bazel 收益在数百模块时才成立。
2. **目标端注册表（借鉴 Persona 的 module registry）**：`DestinationRegistry` 按 `ExportDestinationKind` 注册工厂与配置 schema，UI 根据 schema 渲染表单；新增目标端不改壳层与编辑器。
3. **配置与密钥分离**：`ExportAutomation` 可经 CloudKit 同步到 macOS/watchOS；密钥只在 Keychain（同步需显式开启 iCloud Keychain 访问组），macOS 编辑后由用户在 iPhone 端确认授权。
4. **投递语义 = at-least-once + 接收端幂等**：游标 CAS、按片确认、幂等键。不追求 exactly-once。
5. **设计系统集中（借鉴 TelegramPresentationData）**：颜色/间距/字体 Token 与文案集中在 `HealthExportUI/DesignSystem`，各平台只做布局差异（iPhone Tab、iPad/Mac `NavigationSplitView`、watch 列表）。
6. **调度抽象**：Core 只定义 `TriggerSource`（backgroundDelivery / bgTask / manual / shortcut / watchWorkoutEnded / remote），平台层决定何时调用 `ExportCoordinator.run`；运行历史记录触发源，向用户解释「为何没按时跑」。

7. 【2026-12-10 新增】**修订感知增量（D1）**：原始样本走 `HKAnchoredObjectQuery`；聚合指标在 Core 维护 `DirtyBucketSet`——新样本（含回填）落入已封口桶时把该桶标脏，下次运行重算并重发，幂等键不变、载荷带 `revision`。解决 HAE #56/#61 的「回填永久漏」。
8. 【2026-12-10 新增】**诚实状态（D2/D3）**：Core 定义 `SyncHealth`（上次实际成功、触发源、积压条数、连续失败次数、`ExportErrorCode` + 修复建议）；UI 只展示它，不显示笼统「已同步」；超阈值本地通知。
9. 【2026-12-10 新增】**接收端协议公开（D6）**：`docs/protocol/`（v1 JSON Schema、幂等与重试语义、可选 HMAC 签名头），编码器分 `nativeV1` 与 `haeCompat`；仓库内附最小参考接收端（脚本/容器，非 App 依赖）。
10. 【2026-12-10 新增】**目标端为一级概念 + 送达徽标**（借鉴 HealthFit/HealthSave）：先配「目标」（支持扫码/粘贴配对串导入 URL+凭据），自动化引用目标；每个运行/训练显示已送达目标的徽标。

### UI 信息架构

| 平台 | 导航 | 页面 |
| --- | --- | --- |
| iPhone | TabView：概览（SyncHealth）/ 目标 / 自动化 / 历史 【2026-12-10 改：「导出」并入概览的快捷操作，「目标」升为一级】 | 自动化编辑器四段：目标 → 数据 → 格式与聚合 → 触发；顶部「测试发送」 |
| iPad / macOS | `NavigationSplitView`：侧栏自动化列表 → 详情（编辑）→ 检查器（载荷预览 + 最近运行） | macOS 额外：菜单栏状态、本地导出、接收端连通性测试 |
| watchOS | 列表：自动化状态 + 「立即同步」 | 训练结束触发、离线队列条数 |

## 3. 分阶段路线

> 【2026-12-11 调整，与 PR #2（watchOS 独立后台上报设计）对齐】首版收窄为「Core + 公开接收协议」；watchOS 独立上报从 v2 提前为 v1 首项。原 MVP 的 iPhone 手动导出与 HealthKit 采集顺延到 v1。

### MVP（M1）：Core + 公开接收协议

- 交付：P1/P2/P3/P4/P6 修复；`SyncHealth` 与 `ExportErrorCode` 模型；`DirtyBucketSet` 纯 Core 实现；接收协议 v1（`docs/protocol/`：JSON Schema、幂等与重试语义、整批提交回执）与最小参考接收端。
- 样本级去重：原始样本以 HealthKit 样本 UUID 作为样本 ID（`DataSource` 协议携带，Core 不依赖 HealthKit），载荷逐条带 ID，接收端按 ID 幂等写入；批次另带 `Idempotency-Key`。
- 游标推进规则：空页（查询返回 0 条）**不盲目推进游标**——未授权与「确实没有新数据」在 HealthKit 读权限下不可区分，空页只在数据源明确给出新锚点且授权状态已知时才提交，否则保留旧游标，避免授权后丢失历史。
- 验收：
  - `swift test` 覆盖：旧版 JSON 配置解码、并发重复触发只发送一次、开窗桶不漏数据、CSV 注入转义、同一样本 UUID 重发不重复入库、未授权空页不推进游标；Core 行覆盖率 ≥ 80%。
  - 参考接收端用协议夹具（含重发、乱序、断网重试）跑通，按样本 ID 零重复。
  - 回填测试：向已封口桶插入历史样本后下次运行重发该桶且仅该桶。
  - CI 全绿：guards、swift test、SwiftFormat lint、iOS/macOS/watchOS 三个 scheme 无签名构建。

### v1（M2）：watchOS 独立上报优先，随后 iPhone 可靠后台自动化

- 首项（详见 PR #2 设计）：Apple Watch 在 iPhone 不在旁时独立上报一条心率任务到支持幂等回执的 HTTPS 接收端，覆盖 Watch 锁定/熄屏、断网、丢回执与进程重启后的恢复。
- 随后：`HealthExportHealthKit`（授权、常用指标、统计查询、训练+路线）；iPhone 手动导出 JSON/CSV/GPX；目标配对导入、送达徽标、超期未运行本地通知、App Intents「查询状态」「立即同步」；Keychain 凭据；`HKObserverQuery` + 后台投递 + `BGAppRefreshTask`；HA、MQTT、iCloud Drive 目标；持久化重试队列（指数退避，4xx 暂停）；运行历史时间线。
- 验收：
  - Watch 独立链路：真机 iPhone 关机/离开时，Watch 上报的心率样本在接收端按样本 ID 零丢失、零重复。
  - 断网 24 h 恢复后数据零丢失、按幂等键零重复（集成测试 + mock 接收端）。
  - 真机 30 天数据手动导出 < 5 s；真机连续 7 天后台运行，日均成功运行 ≥ 12 次，失败均有分类原因。
  - 日志与导出中扫描不到任何 token / 完整 URL 查询串。

### v2（M3）：多端协同与扩展

- 交付：流式全量导出（清单含条数/哈希）、export.zip 导入、WebDAV、可选 HMAC 签名、InfluxDB/HA 参考接收端；CloudKit 同步配置与运行状态到 macOS / watchOS；macOS 控制台 + 菜单栏；watchOS 训练结束触发与复杂功能；删除传播（tombstone）；FIT、InfluxDB line protocol；iPad 区间回补。
- 验收：
  - macOS 修改配置后 iPhone 60 s 内生效（前台），密钥不出 Keychain。
  - 「关闭所有可选目标端模块仍可构建运行」（模块化验收）。
  - 回补 1 年分钟级心率不 OOM（峰值内存 < 200 MB），按片断点续传。

### 定位调整（2026-12-10，依据调研 §10）

HA 官方 Companion 2026.11 已免费提供「今日值」传感器，不再以此为卖点；差异化收敛为：**回填可靠（D1）+ 诚实状态（D2/D3）+ 公开协议（D6）+ 训练一等公民（D9）+ 无订阅墙（D4）**。

## 4. CI 设计（`.github/workflows`）

| Workflow | 触发 | Job |
| --- | --- | --- |
| `ci.yml` | PR、push main | `guards`（ubuntu，静态守卫 + 文件行数检查）→ `core-tests`（macOS，调用 `ci/run_all_tests.sh`，与 release 同一入口）→ `lint`（SwiftFormat 固定版本 + SHA256 校验，阻塞）→ `build-apps`（macOS，xcodegen 生成后对 iOS 模拟器/macOS/watchOS 模拟器做 `CODE_SIGNING_ALLOWED=NO` 构建，矩阵） |
| `secret-scan.yml` | PR、push | gitleaks 扫描（固定版本 + SHA256 校验，用仓库已有 `.gitleaks.toml`），PR 时扫全历史 |
| `release.yml` | 推 `v*` tag | 跑完整 CI → 生成 Release Notes 草稿；归档/上传 TestFlight 需要签名密钥，等配置 Secrets 后再启用（当前仅占位，不含任何密钥） |

约定：`concurrency` 取消同分支旧运行；Xcode 版本在 workflow 中显式选择；所有第三方 Action 用主版本 tag，后续可改为 SHA 钉住。

## 5. 开发 Workflow

- **分支**：`main` 受保护、只接受 PR（squash merge）；分支名 `feat/`、`fix/`、`chore/`、`docs/`、`refactor/`；大改动用 worktree。
- **提交**：Conventional Commits（`feat(core): ...`），scope 取模块名。
- **PR**：模板强制勾选：测试已补（正常/失败/取消/边界）、`bash ci/run_all_tests.sh` 通过、Codable 兼容、隐私检查（无内网地址/个人路径/密钥）。
- **Issue**：Bug / Feature 两个表单模板，Bug 要求平台与系统版本、复现、脱敏日志；空白 issue 关闭。
- **CODEOWNERS**：全仓库默认维护者；`ci/`、`.github/`、`project.yml`、`Apps/*/Info.plist`（TCC 文案）单列，便于后续加审阅人。
- **Release**：语义化版本；`MARKETING_VERSION` 在 `Config.defaults.xcconfig` 单一来源；流程 = 更新版本号 PR → 合入 → 打 `vX.Y.Z` tag → `release.yml` 产出草稿 → 人工发布 / 上传 TestFlight。
