# 同类产品与参考架构调研（2026-12）

> 范围：Apple Health 导出 / 自动同步类 App，以及可借鉴的大型模块化 iOS 客户端。
> 资料来自 App Store 页面、官方文档与开源仓库 README（2026-12 检索），功能以公开描述为准，未实际购买验证的项标注「公开资料」。

## 1. 功能矩阵

| 产品 | 形态 | 数据范围 | 格式 | 目标端 | 自动化 / 后台 | 聚合 | 定价模型 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Health Auto Export**（HAE） | iOS + macOS 伴侣，闭源 | 150+ 指标、体能训练+路线、State of Mind、经期、ECG、心率通知 | JSON、CSV、Markdown、FIT、GPX | iCloud Drive、Google Drive、Dropbox、REST API、Home Assistant、MQTT、日历、Email、Sync to Mac、内置 TCP Server | 「Automations」：每条自动化独立配置类型/格式/周期/聚合/同步频率（如每 15 分钟），后台投递 + Shortcuts | 秒/分/时/日/周/月/年 | 免费基础 + 订阅高级（REST/MQTT/HA 为付费） |
| **Simple Health Export CSV** | iOS，闭源 | 全部 quantity 类型、体能训练 | CSV（zip） | 系统分享面板 | 无 | 原始记录（不聚合，行数大） | 免费 |
| **QS Access** | iOS，闭源，久未更新 | 常用指标，无体能训练 | CSV | 分享面板 | 无 | 小时 / 日 | 免费 |
| **Health Export CSV（HealthExport）** | iOS，闭源 | 可选类型、时间段 | CSV、GPX | 文件、远程看板（端到端加密） | 借 Shortcuts | 自定义分组 | 买断 |
| **HealthFit** | iOS + watchOS，闭源 | 专注体能训练（多运动、泳池、分段） | FIT、GPX、CSV、Markdown 报告、Google Sheets | Strava、TrainingPeaks、Garmin 等平台；iCloud/Dropbox | 后台自动同步新训练 | 训练分段 / 自动分圈 | 买断 + 订阅 |
| **Hozz**（开源） | iOS | Health 常用指标 | JSON、InfluxDB line protocol | Mac、文件夹、Home Assistant、InfluxDB 1.8/2.x、MQTT、自定义端点 | 按需 + 自动 | — | 开源 |
| **Health Relay**（healthkit-relay，开源 MIT） | iOS+watchOS App + 自建服务端 | 心率、HRV、睡眠、训练、GPS、ECG | 无损 Parquet 归档 | 自建服务端 → DuckDB / VictoriaMetrics / InfluxDB → Grafana | 后台同步 | 无损原始 | 开源（需自签） |
| **HAE 接收端生态**（apple-health-ingester、apple-health-ingestor 等） | 服务端 | 取决于 HAE | HAE JSON | InfluxDB、本地文件 | 依赖 HAE 重试；接收端写库失败返回 503 触发重试 | — | 开源 |
| **一次性导入**（applehealth2influx、apple-health-grafana） | 脚本 | 系统导出的 export.zip | XML → Influx | InfluxDB + Grafana | 手动 | 原始 | 开源 |

**结论**

1. 市场分两类：**一次性导出**（CSV/GPX，交互简单）和**持续自动同步**（HAE 一家独大，开源替代 Hozz / Health Relay 刚起步）。我们的差异化应在后者：免订阅墙的 REST/HA/MQTT、可验证的「不丢不重」投递语义、真正的 macOS/watchOS 协同。
2. **HAE JSON 是事实标准**：多个开源接收端直接按它的 `data.metrics[] / data.workouts[]` 结构解析。保持「HAE 兼容模式」可零成本接入现有生态（Hozz 也是 opt-in 兼容）。但 HAE 文档已从 GitHub Wiki 迁到其帮助中心，字段细节需按样本回归测试锁定，不要凭记忆实现。
3. **接收端用 HTTP 状态码表达重试语义**（503 → 客户端重试）。我们的 REST 目标必须区分可重试（408/429/5xx/网络错误）与不可重试（4xx 配置错误），后者要暂停自动化并提示用户，而不是无限重试。
4. 原始 vs 聚合是用户最大痛点（Simple Health Export 原始记录过多、QS Access 日聚合时间恒为 00:00）。聚合要明确时区与桶边界，并且原始/聚合两种模式都要支持。
5. 体能训练是独立赛道（HealthFit）：FIT/GPX、分段、多运动。MVP 只做 GPX + 训练摘要，FIT 放到 v2。

## 2. 界面结构对比

### Health Auto Export（参考对象，公开资料 + 典型配置流程）

- **Tab 结构**：Manual Export（手动导出）/ Automations（自动化列表）/ 设置。
- **自动化编辑页**：类型（REST API / HA / MQTT / 云盘…）→ 目标配置（URL、Header、Token）→ 数据（指标多选、是否含训练）→ 格式（JSON/CSV）→ 时间范围（Today / 过去 N 天）→ 聚合（Days 等）→ 同步频率（如 15 分钟）→「手动运行」与最近一次结果。
- **问题**：配置项平铺，一屏很长；同步状态与失败原因分散；依赖 iOS 后台调度，用户常不理解「为什么没按 15 分钟跑」。

### 可借鉴的交互

- 编辑器分步折叠：**目标 → 数据 → 格式与聚合 → 触发条件**，每步有摘要行；顶部固定「测试发送」（发 1 条样本、展示请求/响应），这一步能消除大部分配置错误。
- 运行历史做成时间线：每次运行的触发源（后台投递/BGTask/手动/Shortcuts）、条数、字节、耗时、错误分类；失败行一键重试。
- 明确告诉用户系统限制：后台频率由 iOS 决定，展示「上次实际运行时间」而不是承诺周期。
- 载荷预览（JSON/CSV 前 N 行）与 HA 实体映射预览，减少「数据到了但字段对不上」。

## 3. 数据模型与同步策略

| 维度 | HAE（公开资料） | 开源实现普遍做法 | 本项目取舍 |
| --- | --- | --- | --- |
| 增量 | 按时间窗「Period: Today / 最近 N 天」重复发送 | 接收端按时间戳覆盖写，天然幂等 | **双游标**：原始样本用 `HKQueryAnchor`（新增+删除），聚合指标用「已封口时间窗」游标；开窗桶可重复发送，接收端按 `(metric, bucketStart, source)` 幂等 |
| 去重 | 依赖接收端 | 时序库 upsert | 每条载荷带 `exportId` 与幂等键 Header（`Idempotency-Key`） |
| 失败 | 下次周期重试 | 接收端 503 | 游标不前进 + 指数退避；4xx 进入「需用户处理」 |
| 删除 | 不传播 | 无 | v2：`HKAnchoredObjectQuery` 的 deletedObjects 作为 tombstone 可选下发 |
| 大载荷 | 未知 | — | 按条数/字节分片，每片独立确认推进游标 |

## 4. 架构参考：Telegram iOS（开源客户端）

- 约 270+ 个模块，**一目录一模块**，每个模块显式声明依赖；Bazel 组装成一个 IPA；Make.py 统一入口，Xcode/Bazel 版本固定在 `versions.json`。
- 分层清晰：`MtProtoKit`（网络）→ `Postbox`（存储）→ `TelegramCore`（领域引擎）→ `TelegramUI`；`TelegramPresentationData` 集中主题与文案；`ComponentFlow` 是声明式组件层。
- 大量模块只有 1~2 个文件——用模块边界换编译并行度与依赖可控。

**可借鉴**：分层单向依赖、展示数据（主题/字符串）集中成独立模块、工具链版本钉死、统一构建入口脚本。
**不照搬**：Bazel 与自研 UI 框架对单人/小团队过重；我们用 SwiftPM 本地包 + XcodeGen 即可达到「模块边界由编译器强制」的效果。

## 5. 架构参考：Persona（nwverse/persona，开源 iOS/watchOS）

- 现状痛点（其 issue #13432 自述）：功能入口硬编码在 Shell 路由枚举里，`AppModel` 的事件 switch 直接调用各业务，`ChatView` 聚合多个业务渲染器——典型的「壳层知道所有功能」。
- 其方案：先在单 target 内建**模块注册表**（Module registry + 模块 API 协议），把调用点改成注册；再把目录搬成一个功能一个 Swift Package；验收标准是「所有模块关掉，App 仍能编译、启动、聊天」。

**可借鉴**：目标端（REST/HA/MQTT/文件）做成注册式插件——`DestinationRegistry` 按 `ExportDestinationKind` 查工厂，壳层与编辑器 UI 不 `switch` 具体目标；用「关掉可选模块仍能构建」作为模块化验收标准。

## 来源

- [Lybron/health-auto-export（HAE API 文档仓库）](https://github.com/Lybron/health-auto-export)
- [Health Auto Export – App Store](https://apps.apple.com/us/app/health-auto-export-json-csv/id1115567069)
- [Health Auto Export – Personal Science Wiki](https://wiki.openhumans.org/wiki/Health_Auto_Export_(Apple))
- [Simple Health Export CSV – App Store](https://apps.apple.com/us/app/simple-health-export-csv/id1535380115)
- [Health Export CSV – App Store](https://apps.apple.com/us/app/health-export-csv/id1477944755)
- [HealthFit – App Store](https://apps.apple.com/us/app/healthfit/id1202650514)
- [Apple Health 数据导出与分析（含 QS Access）](https://www.markwk.com/data-analysis-for-apple-health.html)
- [brandomoore/Hozz](https://github.com/brandomoore/Hozz)
- [leblancfg/healthkit-relay](https://github.com/leblancfg/healthkit-relay)
- [irvinlim/apple-health-ingester](https://github.com/irvinlim/apple-health-ingester/blob/main/README.md)
- [a7d-corp/apple-health-ingestor](https://github.com/a7d-corp/apple-health-ingestor)
- [po4yka/apple-health-export-automation-backup](https://github.com/po4yka/apple-health-export-automation-backup)
- [dobernhardt/applehealth2influx](https://github.com/dobernhardt/applehealth2influx)
- [k0rventen/apple-health-grafana](https://github.com/k0rventen/apple-health-grafana)
- [Telegram iOS Internals](https://telegram-internals.hidandelion.com/)
- [Source Code Walkthrough of Telegram-iOS](https://itnext.io/source-code-walkthrough-of-telegram-ios-part-1-adee673e2202)
- [DeepWiki: Telegram-iOS](https://deepwiki.com/peter-iakovlev/Telegram-iOS)
- [nwverse/persona – iOS 文档](https://github.com/nwverse/persona/blob/main/docs/apple/ios.md)
- [nwverse/persona issue #13432](https://github.com/nwverse/persona/issues/13432)
