# AI native 与锁屏限制调研（2026-12）

> 输入：`docs/design/architecture-roadmap.md`、`docs/research/competitors-2026-12.md`、`docs/design/watch-independent-upload.md`。
> 资料为 2026-12 公开检索（X、Hacker News、GitHub issue、厂商文档、新闻、Apple 开发者论坛与文档）。X 未登录，只能通过搜索引擎拿到公开帖子的标题与摘要，热度（转赞数）无法可靠获取，下文用「讨论量」做定性描述。标注「待核实」的条目来源单一或未在 Apple 官方文档中确认。

## 0. 结论先行

1. **趋势**：2026 年「Apple Health → LLM」已从极客玩法变成主流功能——ChatGPT Health（2026-01 试点，2026-07-23 向美国全量开放）与 Claude iOS 的 Apple Health 集成（2026-01-20 beta）都直接走 HealthKit。第三方 Health MCP server 已有 10+ 个（托管型收费 $5–9/月）。反复出现的需求：**桌面/网页端 Agent 也能用**、**数据不出本地**、**知道数据有多新**、**锁屏也能同步**。
2. **AI native**：值得做，但不做「又一个托管 MCP 云」。推荐 **「本地优先的结构化导出 + 公开 schema + 可选本地 MCP + App Intents」**：
   - 我们已有的公开协议（D6）+ 样本 UUID 去重 + `SyncHealth` 本身就是 Agent 最需要的语义层，补上单位/时区/来源/新鲜度即可；
   - MCP server 做成**读取我们导出产物的独立小程序**（Mac/自建服务器上），App 不内嵌 MCP；
   - App Intents 只暴露「状态」「立即同步」「最近摘要」三类低风险动作给 Siri / Apple Intelligence / Shortcuts。
3. **锁屏**：**锁定期间读取 HealthKit 做不到，任何 App 都做不到**（Apple 设计如此，`HKError.Code.errorDatabaseInaccessible`）。能做到的是：解锁期间后台持续增量、解锁瞬间补传、Watch 佩戴解锁时独立上报、离线批次幂等续传、以及诚实告诉用户「数据截至何时」。把「需要亮屏」体验做到最好的关键是**解锁即补传 + Watch 作为采集端 + 批次持久化**，而不是试图绕过限制。

## 1. X/Twitter 与社区趋势

### 1.1 代表性帖子与事件

| 日期 | 作者 / 来源 | 要点 | 链接 |
| --- | --- | --- | --- |
| 2025-12 | Peter Yang（X） | 问「有没有简单办法把 Apple Health / Fitbit 接到 Claude？MCP？」回复里推荐 `the-momentum/apple-health-mcp-server`、`neiltron/apple-health-mcp` 等 → 需求起点：**没有官方通道** | [x.com/petergyang](https://x.com/petergyang/status/1997789025676177631) |
| 2026-01-07 | OpenAI / 9to5Mac | ChatGPT Health 试点，接 Apple Health、MyFitnessPal | [9to5Mac](https://9to5mac.com/2026/01/07/apple-health-integration-launches-in-new-chatgpt-health-feature/) |
| 2026-01-20 | @claudeai（X） | Claude 接 Apple Health / Health Connect / HealthEx / Function Health（beta，美国 Pro/Max），显式授权、不用于训练 | [x.com/claudeai](https://x.com/claudeai/status/2013754136265621952) |
| 2026-01 | @GOROman（X，日文） | 「Claude 能连 iOS 健康了（日本用不了）」→ **地区限制**是非美用户的痛点 | [x.com/GOROman](https://x.com/GOROman/status/2013759248753402123) |
| 2026-01 | David Hendrickson（X） | 希望把 Claude 的分析共享给医生 → 「导出给第三方」需求 | [x.com/TeksEdge](https://x.com/TeksEdge/status/2013763504684364163) |
| 2026-02 | @curious_vii（X） | 用 Claude + Apple Health（含 Oura HRV、化验单）发现可行动的改变 → 用户愿意长期交出数据 | [x.com/curious_vii](https://x.com/curious_vii/status/2027383209336418358) |
| 2026 | @mikepat711（X 长文 *How I Built Coach Claude*） | 导出 export.zip + Garmin 原始数据，让 Claude Code 读目录出报告 → **「文件 + 本地 Agent」路线** | [x.com/mikepat711](https://x.com/mikepat711/article/2082654033471217779) |
| 2026-05 | @luthfi0x（X） | 「Claude 读 Apple Health 用哪个 MCP 最好？」→ 选择太多、缺少比较 | [x.com/luthfi0x](https://x.com/luthfi0x) |
| 2026-07-23 | OpenAI / MacRumors / AppleInsider | ChatGPT Health 向美国 18+ 全量开放（Free 也有）；AppleInsider 指出数据离开 Apple 的隐私风险 | [MacRumors](https://www.macrumors.com/2026/07/23/chatgpt-apple-health-integration/) · [AppleInsider](https://appleinsider.com/articles/26/07/23/connecting-apple-health-to-chatgpt-creates-privacy-risks-siri-ai-can-avoid) · [OpenAI](https://openai.com/index/health-in-chatgpt/) |
| 2025-07 → 2026 | HN *Show HN: Apple Health MCP Server*（neiltron，~199 分） | DuckDB 薄封装；评论：原生导出每年 1–2 GB XML、「没有自动化访问 Apple Health 的办法」 | [HN 44661673](https://news.ycombinator.com/item?id=44661673) |
| 2026-03 | HN *Show HN: Open Wearables* | 自托管多可穿戴聚合 + MCP AI 层 | [HN 47274252](https://news.ycombinator.com/item?id=47274252) |
| 2026 | DEV：*Your Agent's Apple Health MCP Server Should Not Need a Second Machine* | 主张读文件快照而非常驻守护进程；提供 **freshness 工具**让 Agent 说「这是 6 小时前的数据」 | [dev.to/philipad](https://dev.to/philipad/your-agents-apple-health-mcp-server-should-not-need-a-second-machine-iph) |
| 2026 | DEV：*How I give Claude Code 12 years of my Apple Health data* | 官方集成仅移动端；桌面端要靠导出 | [dev.to/garyzhang](https://dev.to/garyzhang/how-i-give-claude-code-12-years-of-my-apple-health-data-16lb) |

### 1.2 Health MCP 生态（2026-10/12 对比文章汇总）

- 汇总文章：[marrowhealthapp：14 个对比](https://marrowhealthapp.com/apple-health-mcp-server)、[freddy：10 种方式](https://freddy.coach/articles/apple-health-mcp-servers)、[athletedata 指南](https://www.athletedata.health/guides/apple-health-mcp-server)。
- **Apple 没有官方 MCP，也没有 HealthKit 服务端 API**：所有方案都必须「手机 App 读 HealthKit → 同步/导出」。
- 托管型（网页/手机版 ChatGPT、Claude 只能用远端 MCP）：[P.R.O.](https://proapp.uk/apple-health-mcp)（免费，OAuth）、athletedata（$9/月）、[HealthAPI](https://mcpservers.org/servers/healthapi-app-apple-health-mcp)、[Marrow](https://mcpservers.org/servers/marrowhealthapp-com-apple-health-mcp-server)（$4.99/月，可写）、Telo Health、Wellness Project。
- 本地/开源：`neiltron/apple-health-mcp`（568★，CSV+DuckDB）、`the-momentum/apple-health-mcp-server`（export.xml）、[Health Access MCP](https://healthaccessmcp.com/)（`npx` 本地）、Health.md CLI/MCP、MetricBridge `health-export-mcp`（读 JSON 快照，[隐私文章](https://www.healthexport.dev/blog/apple-health-data-privacy-with-ai-agents)）。

### 1.3 反复出现的需求 / 痛点

| # | 需求/痛点 | 讨论量（定性） | 对我们的含义 |
| --- | --- | --- | --- |
| T1 | 官方集成仅美国、仅移动端；桌面/Claude Code/Cursor 用不上 | 高 | 本地导出 + 本地 MCP 有真实空间 |
| T2 | 不想把健康数据交给第三方云 | 高（AppleInsider、MetricBridge、HN） | 本地优先、用户自选目标端是卖点 |
| T3 | 数据「多新」不知道；后台不按时跑 | 高（HAE 帮助中心、Health.md issue） | `SyncHealth` + freshness 字段 |
| T4 | **锁屏读不到**，凌晨定时触发失败，「允许锁定时运行」的快捷指令也没用 | 中高（HAE FAQ 2026-12-09 更新、Health.md #653/#763、多个开源项目 PR） | 见 §3 |
| T5 | export.xml 巨大难解析，Agent 上下文塞不下 | 中 | 需要聚合/摘要层，而非原始倾倒 |
| T6 | MCP 选择太多、质量参差、单位/去重不一致 | 中 | 公开 schema 是差异化 |

## 2. AI native 友好分析

### 2.1 Agent 真正需要什么

LLM 读健康数据的失败模式不是「拿不到」，而是**拿到了但读错**：单位混淆（kcal/kJ、mmol/L/mg/dL）、时区错位（日聚合按 UTC 切）、多来源重复计步（iPhone + Watch + Oura）、不知道数据截至何时、原始行太多撑爆上下文。所以 AI native 的核心是**语义正确的数据层**，传输方式（MCP、文件、REST）是次要的。

### 2.2 能力清单与平台限制

| 能力 | 做法 | 平台限制 | 竞品现状 | 建议阶段 |
| --- | --- | --- | --- | --- |
| **结构化 schema** | 在 `docs/protocol/` v1 中强制：每条样本 `id`（HK UUID）、`type`（HK 标识 + 稳定别名）、`value` + `unit`（UCUM 字符串，如 `count/min`、`kcal`）、`start`/`end`（带偏移的 RFC 3339，保留小数秒）、`tz`（IANA，采集时区）、`source`（bundleId、设备型号、名称）、`revision`、聚合桶带 `bucket_tz` 与边界 | 纯 Core，无平台限制 | 多数 MCP 只给值+日期；HAE 无 UUID | **MVP**（就是已规划的 D5/D6，补字段即可） |
| **新鲜度 / 完整性元数据** | 每次导出附 `manifest`：`data_through`（最后可读样本时间）、`exported_at`、`trigger`、`protected_data_gap`（因锁定跳过的时间段）、每类型条数与哈希 | 纯 Core | MetricBridge 有 freshness 工具 | **MVP** |
| **去重与来源优先级** | 原始层保留全部来源；聚合层用 `HKStatisticsQuery` 的系统去重结果（与健康 App 一致），并标注 `dedup: system` | 统计查询仅 iOS/watchOS | AI Analyzer 专做去重 | v1 |
| **LLM 摘要层** | Core 生成确定性的「日/周摘要 JSON」：每指标 min/max/mean/趋势/与 28 天基线的偏差、缺测日，体量 < 10 KB/周；**不在 App 内调用任何云端模型** | 纯 Core | ChatGPT/Claude 自己算；第三方 MCP 多直接返回原始行 | v1 |
| **文件目标端（Agent 友好布局）** | iCloud Drive / 本地目录按 `YYYY/MM/DD/<type>.jsonl` + `summary/` + `manifest.json` 写入，另附 `schema.json`；Claude Code、Cursor 直接读目录 | iOS 写 iCloud Drive 需文件协调；macOS 无 HealthKit，只能读 iPhone 写入的文件 | Health.md 写 Markdown；HAE 写 JSON/CSV | v1 |
| **本地 MCP server（独立仓库内子项目）** | `tools/health-export-mcp/`：只读我们的导出目录，提供 `list_metrics`、`query(type, range, aggregation)`、`daily_summary`、`freshness`、`workouts`；stdio 传输，供 Claude Desktop / Claude Code / Cursor | 不能跑在 iOS 上（iOS 无常驻本地服务器给外部 Agent）；macOS/Linux/NAS 上运行 | neiltron、Health Access MCP | v1 后半 |
| **远端 MCP（自托管）** | 参考接收端增加 Streamable HTTP MCP 端点 + OAuth/令牌，用户自建（NAS/VPS），**不提供官方托管** | 网页/手机版 ChatGPT、Claude 必须远端；需用户自己暴露 HTTPS | P.R.O.、athletedata 等托管收费 | v2 |
| **App Intents / Shortcuts / Siri** | `GetSyncStatusIntent`（返回 `SyncHealth`）、`SyncNowIntent`、`ExportSummaryIntent`（返回最近 N 天摘要文本/文件）；`AppEntity` 表示「目标端」「自动化」；Siri 与 Apple Intelligence 可调用 | **读 HealthKit 的 intent 在锁屏下照样失败**（见 §3.5），需声明 `authenticationPolicy = .requiresAuthentication`；iOS 27 `LongRunningIntent` 可用于大批量导出（待核实其后台时长） | Synctrain 有 Shortcuts 动作口碑好；HAE 有「运行自动化」动作 | v1（与已规划的「查询状态」「立即同步」合并） |
| **隐私** | 最小授权（按自动化所需类型逐项请求）；默认本地/自有目标端；可选脱敏：坐标截断/删路线、相对时间、去设备名；Agent 视图默认只给摘要层；不内置任何第三方 AI 上传 | iOS 27 用户可只授权 30 天历史（`earliestAuthorizedSampleDate(for:)`，待核实）→ 回补必须识别「授权窗口外」而非「没数据」 | ChatGPT/Claude 云端处理；AppleInsider 批评 | 贯穿 |

### 2.3 推荐架构

```text
iPhone / Watch (HealthKit)
   └─ HealthExportHealthKit ──► Core: 规范化(单位/时区/来源/UUID) ─► 摘要层 ─► manifest
                                                     │
                     ┌───────────────────────────────┼────────────────────────┐
                     ▼                               ▼                        ▼
          文件目标端(iCloud/目录)            REST/HA/MQTT 目标端        App Intents
                     │                               │                (Siri/Shortcuts/
                     ▼                               ▼                 Apple Intelligence)
          本地 MCP（Mac/Linux，只读）     参考接收端 + 可选远端 MCP（用户自建）
                     │                               │
        Claude Code / Desktop / Cursor      ChatGPT / Claude 网页与手机
```

原则：App 只负责**正确地把数据搬出来并说清楚它是什么、截至何时**；MCP 是导出产物的消费者，和 App 解耦、可独立发版、不进 App Store 审核面。

### 2.4 与现有路线衔接

| 阶段 | 原计划 | 追加（AI native） |
| --- | --- | --- |
| MVP | Core + 公开协议 v1 + 参考接收端 | schema 补 `unit`(UCUM)/`tz`/`source`/`revision`；`manifest`（`data_through`、`protected_data_gap`）；协议夹具含单位与时区用例 |
| v1 | Watch 独立上报 → iPhone 后台自动化、App Intents「查询状态」「立即同步」 | 摘要层（确定性 JSON）；文件目标端 Agent 布局；`ExportSummaryIntent`；本地 MCP 子项目（只读导出目录）|
| v2 | 流式全量、WebDAV、CloudKit、macOS 控制台 | 参考接收端的远端 MCP 端点（自托管）；macOS 端读同步来的文件给本地 Agent；脱敏策略 UI |

**不建议做**：App 内嵌 LLM 调用、官方托管 MCP 云（涉及 HIPAA 类合规与运营成本，与「开源、无订阅墙」定位冲突）、写回 HealthKit 的 AI 工具（误写风险高、收益低）。

## 3. 锁屏 / 亮屏限制（重点）

### 3.1 事实（按 Apple 文档与官方论坛答复）

| 事实 | 依据 |
| --- | --- |
| HealthKit 数据库受数据保护：**设备锁定时不可读**，查询返回 `HKError.Code.errorDatabaseInaccessible`（Code 6，"Protected health data is inaccessible"）| [HKError.Code](https://developer.apple.com/documentation/healthkit/hkerror/code/errordatabaseinaccessible)；Apple 论坛 [thread 666899](https://developer.apple.com/forums/thread/666899)、[730202](https://developer.apple.com/forums/thread/730202) |
| 锁定时**写**可以成功：写入暂存，解锁后合并 | Apple 论坛答复（同上） |
| 所谓「锁屏也能读」的个例，实际是 Face ID 已解锁但停在锁屏界面、或设置了永不锁定 | 论坛 666899 Apple 工程师答复 |
| Background delivery（`enableBackgroundDelivery(for:frequency:)`）唤醒 App 不保证在解锁时；锁定时被唤醒同样读不到，**这次唤醒就浪费了，系统不会补发** | [enableBackgroundDelivery](https://developer.apple.com/documentation/healthkit/hkhealthstore/enablebackgrounddelivery(for:frequency:withcompletion:))；多个开源项目实测（见 §3.6）|
| Background delivery 频率是**上限**：部分类型（如步数）最多每小时一次；需 `com.apple.developer.healthkit.background-delivery` 权利；未调用 completion handler 连续 3 次后系统退避 | 同上文档 |
| watchOS：后台投递与后台刷新共享预算（约每小时 4 次），只有在复杂功能/Dock 中的 App 预算更好 | [WKApplicationRefreshBackgroundTask](https://developer.apple.com/documentation/watchkit/wkapplicationrefreshbackgroundtask)、HealthKit watchOS 后台投递说明 |
| `BGAppRefreshTask` / `BGProcessingTask` 只设「最早开始时间」，系统决定是否执行；关闭后台 App 刷新、低电量模式、长期不打开 App 都会降低或停止调度；多数唤醒发生在用户常用设备的时段 | [BackgroundTasks](https://developer.apple.com/documentation/backgroundtasks)、[Choosing background strategies](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app) |
| App Intents / 快捷指令自动化即使「允许锁定时运行 / 立即运行」也**不会解锁健康数据** | [HAE 帮助中心 FAQ（2026-12-09 更新）](https://help.healthyapps.dev/en/health-auto-export/faq/)、[Health.md #653](https://github.com/CodyBontecou/health-md/issues/653)；App Intents 的 `authenticationPolicy` 只能**要求**认证，不能绕过数据保护 |
| `UIApplication.isProtectedDataAvailable` 与 `protectedDataDidBecomeAvailableNotification` 可提前判断与感知解锁；但通知只在进程活着（前台或后台未被挂起回收）时送达 | [isProtectedDataAvailable](https://developer.apple.com/documentation/uikit/uiapplication/isprotecteddataavailable) |
| Keychain 项用 `…WhenUnlocked` 时锁屏不可读；`AfterFirstUnlock` 首次解锁后可读 | [kSecAttrAccessible](https://developer.apple.com/documentation/security/ksecattraccessible) |
| Apple Watch 有自己的 HealthKit 库，**Watch 佩戴且已解锁**时可读本机样本，与 iPhone 是否锁定无关；离腕锁定后同样不可读 | `docs/design/watch-independent-upload.md` 与其引用 |
| **iOS 27 / watchOS 27 没有放宽锁屏读取**。新增的是 Workout Zones、可能的「仅授权最近 30 天历史」（待核实）、App Intents 的 `LongRunningIntent` 等；未见任何「锁定可读」API | [WWDC26 iOS guide](https://developer.apple.com/wwdc26/guides/ios/)、[_AppIntents_HealthKit 27 SDK 差异](https://miniswift.run/whats-new/_appintents_healthkit/)、[foulee #1054](https://github.com/getfoulee/foulee/issues/1054) |

### 3.2 能 / 不能

| 场景 | 能否 | 说明 |
| --- | --- | --- |
| iPhone 锁定期间读取任何健康数据 | **不能** | 无论前台/后台/Shortcuts/Siri/BGTask，任何第三方 App 都不行 |
| iPhone 锁定期间把**已准备好的批次**上传 | **能** | 解锁时已读出并持久化的批次，用后台 `URLSession` 在锁屏下完成传输（临时文件保护级别见 Watch 设计文档）|
| iPhone 解锁使用期间后台持续增量 | 能（尽力而为）| background delivery + 锚点查询；频率由系统决定 |
| 解锁后立即补传锁屏期间产生的数据 | 能（条件）| 进程活着时监听解锁通知立即跑；进程已被回收则依赖下次 background delivery / BGTask / 用户打开 App |
| Watch 佩戴解锁时独立上报（iPhone 锁定、关机或不在旁）| 能 | v1 首项，Watch 走自身 Wi-Fi/蜂窝 |
| 夜间睡眠数据「准点 7:00 到达」 | 不能保证 | 数据在**下次解锁**后才可读；Watch 若整夜佩戴且未锁，可由 Watch 先报 |
| 「保证每 15 分钟同步」 | 不能 | 只能展示实际运行时间 |

### 3.3 把「需要亮屏」体验做到最好的设计

1. **解锁即补传（iPhone）**
   - 进程内订阅 `protectedDataDidBecomeAvailableNotification`，以及场景 `willEnterForeground`；触发源记为 `.unlock`，进入同一个按自动化串行的入口（路线图 P2 的 in-flight 合并）。
   - background delivery / BGTask 被唤醒时先查 `isProtectedDataAvailable`：不可用则**立即结束且不计失败**，记录 `waitingForUnlock`，保留游标（与 MVP「空页不推进游标」同一原则）；`errorDatabaseInaccessible` 作为兜底同样映射为 `waitingForUnlock`，不进崩溃上报。
   - 长期运行的 `HKAnchoredObjectQuery` / `HKObserverQuery` 收到该错误后会停住：解锁时从上次锚点**重建查询**。
   - 观察到 background delivery 唤醒大多集中在用户使用手机的时段：设置 `frequency: .immediate` 的同时注册 BGAppRefresh 兜底，二者不互斥。
2. **两段式：解锁时读、锁屏时传**
   - 解锁窗口内只做「读 + 规范化 + 写批次文件」（快、确定）；上传交给后台 `URLSession`，可跨锁屏和进程被杀完成。批次持久化与幂等回执沿用 Watch 设计文档的 prepare / apply 拆分，iPhone 复用同一 Core 实现。
3. **Watch 作为采集端**
   - Watch 戴在手上、解锁的时间远多于 iPhone 解锁时间（尤其夜间与运动），对心率、HRV、睡眠阶段、训练等**由 Watch 产生**的类型，优先由 Watch 直报；iPhone 产生的类型（步数中手机部分、营养、体重等手动记录）仍由 iPhone 报。接收端按样本 UUID 去重，两端重复上报无害。
4. **诚实状态与提示**
   - `SyncHealth` 增加 `waitingForUnlock` 状态与「数据截至 hh:mm（设备锁定后的数据将在下次解锁时同步）」文案；manifest 写 `protected_data_gap`，下游 Agent 能说清「凌晨 1–7 点数据尚未到达」。
   - 引导而非承诺：首页说明 Apple 限制；提供「解锁时同步」开关解释；可选本地通知「超过 N 小时未同步，点此打开」——通知本身不运行导出（HAE 的经验），点按打开 App 即在前台补传。
   - 锁屏小组件 / 控制中心控件（Control Widget）只显示状态与「打开并同步」，不承诺锁屏读取。
5. **运维型细节**
   - 凭据 Keychain 用 `AfterFirstUnlockThisDeviceOnly`，确保锁屏时后台上传能取到令牌（令牌不是健康数据，风险可接受），健康数据批次文件用 `complete` / `completeUnlessOpen` 保护。
   - 重启后首次解锁前：什么都不读，只记录状态。

### 3.4 需要真机验证的项

| # | 用例 | 记录 |
| --- | --- | --- |
| V1 | iPhone 锁定 30 min 后 background delivery 是否唤醒、唤醒时 `isProtectedDataAvailable` 值 | 唤醒次数、时间、类型 |
| V2 | 解锁后 `protectedDataDidBecomeAvailable` 送达率（App 后台挂起 / 被回收两种）到首个批次入队的延迟 | p50/p95 延迟 |
| V3 | 锁屏下后台 `URLSession` 完成已入队批次（含断网恢复）| 成功率 |
| V4 | Face ID 已识别但停在锁屏界面时能否读 | 是/否，系统版本 |
| V5 | Watch 整夜佩戴：睡眠与心率样本在 iPhone 未解锁情况下由 Watch 送达的时间 | 每类首条到达时间 |
| V6 | Shortcuts 个人自动化（时间触发、允许锁定运行）调用 `SyncNowIntent`：锁定 / 解锁各一次 | 返回状态是否为 `waitingForUnlock` |
| V7 | iOS 27 「仅授权最近 30 天」时回补行为与 `earliestAuthorizedSampleDate(for:)` 是否存在 | API 可用性 |
| V8 | 低电量模式、关闭后台 App 刷新、7 天不打开 App 后的调度变化 | 日均运行次数 |

### 3.5 App Intents 在锁屏下的具体行为

- 不读 HealthKit 的 intent（`GetSyncStatusIntent`、读本地 `SyncHealth`）可在锁屏运行，但状态文件若用 `complete` 保护则也读不到——状态文件单独用 `completeUntilFirstUserAuthentication`（不含健康数值）。
- 读 HealthKit 的 intent（`SyncNowIntent`、`ExportSummaryIntent`）：设 `authenticationPolicy = .requiresAuthentication`，由系统在锁屏时要求用户解锁后再执行；在无人值守的自动化中会失败，返回明确的 `waitingForUnlock` 结果而非笼统失败。

### 3.6 社区实证

- 开源项目对同一问题的处理：[workout-mcp #96](https://github.com/gja/workout-mcp/pull/96)（解锁后重跑锚点查询）、[ryft-app #11](https://github.com/timkrebs/ryft-app/pull/11)（`waitingForUnlock` 状态）、[bissbilanz #795](https://github.com/OrellBuehler/bissbilanz/pull/795)（从 Sentry 过滤）、[SparkyFitness #2851](https://github.com/CodeWithCJ/SparkyFitness/issues/2851)（锁定时重复调度、要求保留游标）、[craft #580](https://github.com/craft-native/craft/issues/580)（锁屏后实时心率流停止且不恢复）。
- HAE 官方：[FAQ](https://help.healthyapps.dev/en/health-auto-export/faq/)、[Troubleshooting](https://help.healthyapps.dev/en/health-auto-export/troubleshooting/)——「Apple 施加的限制，无法规避」。

## 来源（汇总）

除表内链接外：[Claude 支持文档：Use Claude with iOS apps](https://support.claude.com/en/articles/11869619-use-claude-with-ios-apps)、[MacRumors：Claude 接 Apple Health](https://www.macrumors.com/2026/01/22/claude-ai-adds-apple-health-connectivity/)、[NBC：Anthropic 健康工具](https://www.nbcnews.com/tech/tech-news/anthropic-health-care-rcna252872)、[9to5Mac：ChatGPT Health 重新上线](https://9to5mac.com/2026/07/23/openai-relaunches-apple-health-connected-chatgpt-feature-with-expanded-access/)、[Momentum HealthKit 集成指南](https://www.themomentum.ai/blog/apple-healthkit-integration)、[Open Wearables 故障排查](https://openwearables.io/docs/sdk/ios/troubleshooting)、[Health.md #689](https://github.com/CodyBontecou/health-md/issues/689)、[Apple 论坛 824819](https://developer.apple.com/forums/thread/824819)、[DEV：iOS 27 LongRunningIntent](https://dev.to/muhittin_camdali/app-intents-on-ios-27-longrunningintent-and-siri-4ogb)。
