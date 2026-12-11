# UI/UX 设计规范（2026-12）

> 输入：`ARCHITECTURE.md`、`docs/design/architecture-roadmap.md`（§2 UI 信息架构、决策 8/10）、`docs/research/competitors-2026-12.md`（§2、§8、§9、§10）。
> 原型代码：`Packages/HealthExportUI`（内存假数据，不 import HealthKit）。截图：不入库，压缩为 JPEG 放在 Release [design-screenshots-2026-12](https://github.com/flipped0119/health-export/releases/tag/design-screenshots-2026-12)（浅色全页，深色只留概览与 Watch）。

## 1. 设计原则

| 原则 | 含义 | 反例（竞品） | 落地 |
| --- | --- | --- | --- |
| **诚实状态** | 只展示事实：最近一次*实际*送达时间、触发源、积压条数、错误码。永不出现笼统的「已同步」 | HAE 只显示最近一次结果；Möbius「已同步」实际停在上次打开 | `SyncStatus.derive`、`HEFormat.headline`（单测断言不含「已同步」） |
| **少配置** | 目标端是一级概念，一次配好被多个自动化引用；配对串/扫码导入；编辑器四段折叠，默认值可直接用 | HAE 单页平铺 10+ 项 | 目标 Tab、编辑器摘要行、顶部「测试发送」 |
| **可回填** | 历史回填是一等操作：先预估、按天分片、可中断续传、幂等重发；回填导致的修订在历史里可见 | HAE #56/#61 回填永久漏 | 概览快捷操作「回填历史」、历史筛选「含修订」 |
| **错误可修** | 每个错误 = 错误码 + 发生了什么 + 你能做什么 + 一键操作；区分可重试（自动退避，不打扰）与需用户处理（暂停并提示） | HAE「错误信息无帮助」 | `ExportErrorCodeDisplay`、`ErrorFixBanner` |
| **说明系统限制** | 后台时机由 iOS 决定，界面直说，并给出超期提醒与手动兜底 | 用户不理解为何没按 15 分钟跑 | 概览底部说明、编辑器触发段说明 |

## 2. 信息架构

### 2.1 iPhone：TabView

```mermaid
flowchart LR
  T[TabView] --> O[概览] & D[目标] & A[自动化] & H[历史]
  O --> AE[自动化编辑器] & BF[回填历史]
  A --> AE
  H --> RD[运行详情] --> AE
  D --> DE[目标编辑 / 配对导入]
```

概览 Tab 在存在「需要处理」时显示角标 1。

外壳只按**水平 size class / 容器宽度**选择，不判断设备型号：compact → TabView（§2.1），regular → NavigationSplitView（§2.2）。导航状态（当前 Tab、各栈、侧栏选中项）存在 `AdaptiveNavigation`，编辑中的表单存在 `PrototypeStore.editorDrafts`，所以外壳整体替换（分屏拖宽、折叠屏开合）时不丢页面、不丢输入。

iPhone 线框（compact，393pt 宽）：

```text
┌───────────────────────┐
│ 概览              [+] │  大标题；右上新建自动化
│ ┌───────────────────┐ │
│ │ [需要处理]        │ │  摘要卡
│ │ 18 分钟前|1,286|3 │ │
│ └───────────────────┘ │
│ [E_AUTH …  编辑目标]  │  仅 actionRequired
│ 自动化 · 快捷操作     │
│ 说明：后台时机由系统决定│
├───────────────────────┤
│ 概览¹ 目标 自动化 历史 │  TabView，概览带角标
└───────────────────────┘
```

### 2.2 iPad：NavigationSplitView（regular）

侧栏 → 详情 → 检查器（仅自动化选中时，显示最近 8 次运行）。侧栏把「自动化」从 Tab 升级为直接列出每个自动化（带状态图标），减少一层跳转。

```text
┌──────────────┬────────────────────────────┬───────────────┐
│ Health Export│ 活动与睡眠 → InfluxDB       │ 最近运行       │
│ 概览          │ [测试发送]       [需要处理] │ ✕ 后台刷新 E_AUTH│
│ 目标          │ [E_AUTH 接收端拒绝了凭据]   │ ✕ 后台刷新 E_AUTH│
│ 历史          │ ▸ 1 目标  InfluxDB 健康库   │ ✓ 后台刷新 214 条│
│ 自动化        │ ▾ 2 数据  步数、睡眠        │               │
│ ✓ 生命体征→HA │   [x]步数 [ ]心率 …          │               │
│ ! 活动与睡眠  │ ▸ 3 格式与聚合 · 4 触发      │               │
│ ⚠ 训练归档    │                            │               │
└──────────────┴────────────────────────────┴───────────────┘
 侧栏 220–260pt      详情（自适应）              检查器 240–300pt
```

分屏/Stage Manager 把窗口拖到 compact 时自动换成 §2.1 的 TabView，状态按 §2.3 的映射保持。

### 2.3 折叠屏 iPhone

不新增第三种外壳，只复用两种：**折叠态 = compact = iPhone TabView；展开态 = regular = iPad 分栏**（展开后宽度约 780pt，侧栏 + 详情；检查器宽度不足时由系统折叠）。

开合时的状态映射（`AdaptiveNavigation`，单测覆盖）：

| 折叠态（Tab + 栈） | 展开态（侧栏选中 + 详情栈） |
| --- | --- |
| 自动化 Tab，栈 `[编辑器(A), 运行详情]` | 侧栏选中自动化 A，详情栈 `[运行详情]` |
| 自动化 Tab，栈为空（列表） | 侧栏选中概览（列表已在侧栏里） |
| 历史 Tab，栈 `[运行详情]` | 侧栏选中历史，详情栈 `[运行详情]` |
| 概览 Tab，栈 `[回填]` | 侧栏选中概览，详情栈 `[回填]` |

- **当前页**：栈原样保留；被侧栏吸收的栈底（编辑器 A）折叠回去时重新压回栈。
- **选中项**：每个 Tab 的栈各自保留，展开态切换侧栏再折叠回来不会清掉别的 Tab。
- **编辑中的表单**：草稿（名称、目标、指标勾选、展开的步骤、测试发送结果）按路由存 store，不在视图 `@State`；开合后编辑器重建，读回同一份草稿。未保存的草稿离开编辑器也保留，直到保存或放弃。
- **过渡**：外壳切换用 `.smooth(0.35s)`；遵守「减弱动态效果」时直接切换。不弹窗、不重置滚动以外的状态（滚动位置由系统尽力保持）。

### 2.4 macOS：分栏窗口 + 菜单栏

主窗口同 §2.2（最小 900×560），工具栏放「立即同步」；Mac 不读健康数据，状态经 iCloud 同步自 iPhone。菜单栏常驻（`MenuBarExtra`，`.window` 样式）：

```text
  ♥ ← 菜单栏图标（需要处理时带紫点）
┌──────────────────────────────┐
│ [需要处理]  有自动化需要处理   │
│ ✓ 生命体征 → HA     18 分钟前 │
│ ! 活动与睡眠 → Influx  2 小时前│
│ ⚠ 训练 GPX 归档       9 小时前 │
│ Mac 不读取健康数据，状态经 iCloud 同步自 iPhone │
│ [打开 Health Export]   [退出] │
└──────────────────────────────┘
```

### 2.5 watchOS：列表 + 复杂功能

列表（`WatchStatusList`）：总状态 + 最近送达大数字 → 每个自动化（名称 + 状态）→「立即同步」→ 离线队列条数；纵向翻页第二页为复杂功能画廊。

```text
┌──────────────┐   复杂功能（`ComplicationViews.swift`，M3 放进 WidgetKit）
│ Health Export│   圆形   ( ! 999+ )  状态图标 + 待发条数
│ [需要处理]   │   矩形   ♥ Health Export
│ 18 分钟前    │          ! 需要处理
│ 最近实际送达 │          18 分钟前 · 1,286 待发
│ 生命体征→HA ✓│   内联   ! 需要处理 · 18 分钟前
│ [立即同步]   │
│ 离线队列 3 条│
└──────────────┘
```

watchOS 只有深色外观，watch 截图只有深色一组。

## 3. 页面规格

以下线框以 iPhone 为准；iPad/Mac 同一页面放在详情栏，watch 只保留 §2.5 的精简版。每页都必须定义四种非正常状态：**空 / 加载 / 错误 / 权限被拒**。统一用 `StatePlaceholder`（空、加载、权限）与 `ErrorFixBanner`（错误）。

### 3.1 概览

```text
┌──────────────────────────────┐
│ 概览                          │
│ ┌──────────────────────────┐ │
│ │ [需要处理]                │ │  StatusBadge（图标+文字）
│ │ 有自动化需要你处理，       │ │  HEFormat.headline
│ │ 1,286 条数据已保留        │ │
│ │ 18 分钟前 | 1,286 | 3     │ │  MetricTile × 3
│ └──────────────────────────┘ │
│ ┌ E_AUTH 接收端拒绝了凭据 ──┐ │  ErrorFixBanner（仅 actionRequired）
│ │ 检查 Token…  [编辑目标]   │ │
│ └──────────────────────────┘ │
│ 自动化                        │
│ [图标] 生命体征 → HA  [正常]  │  AutomationRow
│ [图标] 活动与睡眠…   [需要处理]│
│ 快捷操作：立即同步全部 / 回填历史 / 导出文件 │
│ 注：后台时机由系统决定…        │
└──────────────────────────────┘
```

| 状态 | 表现 |
| --- | --- |
| 空 | 「还没有自动化」+ 主按钮「新建第一个自动化」 |
| 加载 | 居中 ProgressView「正在读取同步状态…」 |
| 错误 | 摘要卡变「重试中 / 需要处理」，可修复错误以横幅置顶 |
| 权限被拒 | 锁图标 + 去设置的路径 + 「打开系统设置」 |

### 3.2 目标

列表行：类型图标 / 名称 / 类型 · 端点（中间截断）/ 被 N 个自动化使用 · 连通性检查时间 / 右侧可连通图标。分组「添加」：粘贴配对串、扫码、手动填写。页脚说明凭据只在钥匙串。空状态解释「目标是什么」并给「添加目标」。

### 3.3 自动化列表与编辑器

列表行：名称 / 指标摘要 / 触发源 + 时间 / 状态徽标；左滑「暂停 / 启用」。

编辑器：

```text
[测试发送]                    [状态]
✓ HTTP 200 · 发送 1 条样本 · 182 B · 0.4 秒   ← 测试结果（请求/响应）
(若有错误) ErrorFixBanner
▸ 1 目标      家里的 Home Assistant      ← 折叠时显示摘要
▾ 2 数据      步数、心率 …  （展开：开关）
▸ 3 格式与聚合 json_v2 · hour
▸ 4 触发      新数据到达时 · 仅 Wi-Fi 关
```

一次只展开一段；保存前若从未测试成功，「保存」按钮旁提示「建议先测试发送」（不强制）。

### 3.4 历史与运行详情

时间线行：结果图标 / 自动化名 / 多久前 / 触发源 / 「条数 · 大小 · 耗时 · 修订 N 个时间桶」或「错误码 · 标题」。筛选：全部 / 失败 / 含修订。失败行左滑「重试」。
运行详情：错误横幅 → 运行字段（触发源、开始、耗时、条数、大小、修订桶）→ 请求与响应（**脱敏**：Token 显示为 ••••）→ 说明「游标未前进，修复后自动补发」。

### 3.5 首次授权

三条承诺（只读不写 / 只发给你配置的目标 / 诚实状态）→ 说明下一步是系统弹窗 →「继续并授权」。被拒后不再反复弹窗，显示 `E_HEALTH_PERMISSION` 横幅与「暂不授权，先看看」。

### 3.6 回填历史

范围（自动化、过去 N 天 1–730）→ 预估（条数、大小、分片数）+ 幂等说明 →「开始回填」→ 进度「已完成 x / N 天」+「可离开此页面，中断后从下一片继续」。

## 4. 核心流程

```mermaid
flowchart TD
  subgraph 首次授权
    A1[启动] --> A2[承诺页] --> A3{系统权限}
    A3 -- 允许 --> A4[概览·空状态]
    A3 -- 拒绝 --> A5[被拒横幅 + 设置路径] --> A4
  end
  subgraph 新建第一个自动化
    B1[概览空状态 / 新建] --> B2{已有目标?}
    B2 -- 否 --> B3[粘贴配对串 / 扫码 / 手填] --> B4
    B2 -- 是 --> B4[编辑器 1 目标]
    B4 --> B5[2 数据·模板默认] --> B6[3 格式] --> B7[4 触发] --> B8[测试发送]
    B8 -- 200 --> B9[保存 → 概览显示「尚未运行」→ 首次送达后「正常」]
    B8 -- 错误 --> B10[ErrorFixBanner → 修改] --> B8
  end
  subgraph 排查失败
    C1[概览角标 / 本地通知] --> C2[错误横幅] --> C3[运行详情：请求/响应] --> C4[一键操作：编辑目标/打开设置/重试] --> C5[测试发送 → 积压自动补发]
  end
  subgraph 回填历史
    D1[概览·回填历史] --> D2[选自动化+天数] --> D3[预估] --> D4[分片执行·可中断] --> D5[历史中显示「历史回填」与修订桶]
  end
```

超期提醒：任一启用自动化超过 6 小时无成功送达 → 状态「落后」；超过 24 小时 → 本地通知（含「立即同步」按钮，提醒本身不执行同步，点按后才运行）。

## 5. 状态与文案规范

### 5.1 状态推导（`SyncStatus.derive`，按顺序）

1. 未启用 → **已暂停**
2. 最近错误不可重试 → **需要处理**（暂停该自动化，数据保留）
3. 连续失败 > 0 → **重试中**（指数退避，不打扰）
4. 从未成功 → **尚未运行**
5. 距最近成功 > 6 小时 → **落后**，否则 **正常**

总状态取最差：需要处理 > 重试中 > 落后 > 尚未运行 > 正常 > 已暂停。

### 5.2 文案

- 时间说「多久前」（刚刚 / N 分钟前 / N 小时前 / N 天前），详情里再给绝对时间。
- 结论句先说事实再说影响：「正在重试，1,286 条数据已保留」。
- 禁用：「已同步」「未知错误」「请稍后再试」「操作失败」。
- 数据安全要说出来：失败场景都带「数据已保留」。

### 5.3 错误码 → 修复建议

| 码 | 来源 | 标题 | 建议 | 一键操作 | 可重试 |
| --- | --- | --- | --- | --- | --- |
| E_AUTH | 401/403 | 接收端拒绝了凭据 | 检查 Token 是否过期，重新粘贴后测试发送 | 编辑目标 | 否 |
| E_NOT_FOUND | 404/410 | 接收端地址不存在 | 核对路径、末尾斜杠、/api 前缀 | 编辑目标 | 否 |
| E_PAYLOAD | 其他 4xx | 接收端不接受数据格式 | 切换 HAE 兼容编码 | 编辑目标 | 否 |
| E_RATE_LIMIT | 429 | 接收端要求放慢发送 | 已自动退避；频繁可改小时聚合 | — | 是 |
| E_SERVER | 5xx | 接收端暂时不可用 | 数据已保留，恢复后自动补发 | 立即重试 | 是 |
| E_OFFLINE | 网络 | 设备离线 | 联网后自动补发 | 立即重试 | 是 |
| E_TIMEOUT | 408/超时 | 连接超时 | 自动重试；持续则查接收端负载 | 立即重试 | 是 |
| E_TLS | TLS | 无法建立安全连接 | 检查证书；自签名需导入信任 | 编辑目标 | 否 |
| E_CREDENTIAL | 钥匙串 | 找不到已保存的凭据 | 换机/恢复后重新填写 | 编辑目标 | 否 |
| E_HEALTH_PERMISSION | HealthKit | 没有读取健康数据的权限 | 设置 › 健康 › 数据访问与设备 | 打开系统设置 | 否 |
| E_DEVICE_LOCKED | HealthKit | 设备锁定，无法读取 | 解锁后自动继续 | — | 是 |
| E_BG_REFRESH_OFF | 系统 | 后台 App 刷新已关闭 | 设置 › 通用 › 后台 App 刷新 | 打开系统设置 | 否 |
| E_LOW_POWER | 系统 | 低电量模式推迟了同步 | 关闭后恢复，或手动同步 | 立即重试 | 是 |
| E_UNEXPECTED_STATUS | HTTP 1xx/3xx/越界 | 接收端返回了意外的状态码 | 多半是 URL 被重定向，检查地址 | 编辑目标 | 否 |

实现：`ExportErrorCodeDisplay`，HTTP 映射与「每个码都有可操作建议」由单测覆盖。正式实现时 Core 的 `ExportErrorCode` 与此表一一对应。

## 6. 无障碍与深色模式

- **动态字体**：所有字体走 Text Style（`HEFont`），数字用 `monospacedDigit`；`MetricTile` 用 `minimumScaleFactor(0.6)` 防止截断；长文案 `fixedSize(vertical:)` 允许换行。最大辅助字号下摘要卡 3 个指标改纵向排列（待实现，M1 验收项）。
- **VoiceOver**：状态徽标朗读「状态：需要处理」（图标与文字双编码，不只依赖颜色）；行级 `accessibilityElement(children: .combine)` + hint「打开自动化详情」；装饰图标 `accessibilityHidden`；分组标题加 `.isHeader`。
- **颜色**：状态色用系统语义色（green/orange/red/purple），自动适配深色与增强对比度；徽标背景 14% 透明度保证两种模式下文字对比度。
- **深色模式**：背景/卡片用 `systemGroupedBackground` / `secondarySystemGroupedBackground`，不写死黑白；截图每页浅色、深色各一张。
- 减弱动态效果：原型无自定义动画；后续进度动画需遵守 `accessibilityReduceMotion`。

## 7. 设计 Token（`HealthExportUI/DesignSystem/Tokens.swift`）

| 类别 | Token | 值 |
| --- | --- | --- |
| 颜色 | accent | RGB(0.94, 0.27, 0.40) 心率红粉 |
| | ok / stale / failure / actionRequired / idle | green / orange / red / purple / secondary |
| | background / card | systemGroupedBackground / secondarySystemGroupedBackground |
| 间距（4pt 网格） | xxs xs s m l xl xxl | 2 4 8 12 16 24 32 |
| 圆角 | badge / control / card | 6 / 10 / 14 |
| 字体 | largeNumber / metric | largeTitle / title2，rounded semibold 等宽数字 |
| | title / body / caption / code | headline / body / caption / footnote monospaced |

## 8. 原型与截图

运行方式：iOS App 占位页点「打开 UI 原型」，或用启动参数直达（截图即用此方式）：

```bash
xcrun simctl launch <device> io.healthexport.ios -HEPrototypeScreen history -HEPrototypeScenario failing
```

`screen` ∈ overview/destinations/automations/history/editor/runDetail/backfill/onboarding/menubar/complications；`scenario` ∈ normal/empty/loading/failing/permissionDenied。macOS App 直接进入原型并带菜单栏；watchOS App 显示 `WatchPrototypeView`（`-HEPrototypeScreen complications` 打开复杂功能页）。
折叠屏模拟：`-HEPrototypeFold folded|unfolded [-HEPrototypeFoldToggleAfter 秒]`（iOS，见下）。Mac 截图：Debug 版 `-HEPrototypeSnapshot <png> -HEPrototypeAppearance light|dark` 自截窗口后退出。

| 页面 | 浅色 | 深色 |
| --- | --- | --- |
| 概览 · 正常 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-overview-normal-light.jpg) | — |
| 概览 · 需要处理 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-overview-failing-light.jpg) | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-overview-failing-dark.jpg) |
| 概览 · 空 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-overview-empty-light.jpg) | — |
| 概览 · 权限被拒 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-overview-permissionDenied-light.jpg) | — |
| 目标 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-destinations-normal-light.jpg) | — |
| 自动化 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-automations-normal-light.jpg) | — |
| 编辑器 · 失败 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-editor-failing-light.jpg) | — |
| 历史 · 失败 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-history-failing-light.jpg) | — |
| 运行详情 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-runDetail-failing-light.jpg) | — |
| 回填历史 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-backfill-normal-light.jpg) | — |
| 首次授权 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/iphone-onboarding-normal-light.jpg) | — |
| iPad 概览 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/ipad-overview-failing-light.jpg) | — |
| iPad 编辑器 + 检查器 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/ipad-editor-normal-light.jpg) | — |
| iPad 历史 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/ipad-history-failing-light.jpg) | — |
| 折叠屏 · 折叠态 编辑器 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/fold-folded-editor-light.jpg) | — |
| 折叠屏 · 展开态 编辑器 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/fold-unfolded-editor-light.jpg) | — |
| 折叠屏 · 折叠态 历史 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/fold-folded-history-light.jpg) | — |
| 折叠屏 · 展开态 历史 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/fold-unfolded-history-light.jpg) | — |
| 折叠屏 · 折叠→展开后（编辑器保持） | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/fold-toggle-editor-light.jpg) | — |
| Mac 概览 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/mac-overview-failing-light.jpg) | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/mac-overview-failing-dark.jpg) |
| Mac 编辑器 + 检查器 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/mac-editor-normal-light.jpg) | — |
| Mac 历史 | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/mac-history-failing-light.jpg) | — |
| Mac 菜单栏弹窗（放进窗口截图） | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/mac-menubar-failing-light.jpg) | — |
| Watch 列表 · 需要处理 | — | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/watch-overview-failing-dark.jpg) |
| Watch 列表 · 空 | — | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/watch-overview-empty-dark.jpg) |
| Watch 复杂功能 | — | ![](https://github.com/flipped0119/health-export/releases/download/design-screenshots-2026-12/watch-complications-failing-dark.jpg) |

截图环境与说明（如实）：

- iPhone 18 Pro / iPad Pro 13-inch 模拟器（iOS 27.2），状态栏固定 9:41。
- **折叠屏是模拟的**：测试机上有 `iPhone Duo` 设备类型，但 iOS 27.2 运行时报「Incompatible device」，无法启动。截图在 iPad 模拟器里用 `FoldSimulatorView` 按两种容器宽度渲染（折叠态 393×852pt compact，展开态 780×960pt regular，尺寸为近似值），切换图为启动后 3 秒自动展开、7 秒后截取，同一个 store。
- Watch：Apple Watch Series 12 46mm（watchOS 27.2）。watchOS 不支持浅色外观，只有深色。
- Mac：App 自截窗口（`cacheDisplay`，不依赖屏幕录制权限）。局限：macOS 27 的悬浮玻璃侧栏不在视图树里，截图中**侧栏显示为空白**，实际运行时侧栏内容同 iPad 截图。

## 9. 原型的局限（转正式实现时处理）

- 展示模型（`AutomationDisplay` 等）是 UI 层临时类型；M1/M2 由 Core 的 `SyncHealth`、`ExportRunLog`、`ExportErrorCode` 替换，`ExportErrorCodeDisplay` 改为对 Core 枚举的展示扩展。
- 目标编辑、配对串解析、保存流程、本地通知为占位。
- 最大辅助字号下的布局改纵向尚未实现；watch 复杂功能只有视图，WidgetKit 扩展与时间线在 M3。
- 折叠屏未在真实设备/模拟器验证，拿到可用模拟器后补截图与开合测试。
