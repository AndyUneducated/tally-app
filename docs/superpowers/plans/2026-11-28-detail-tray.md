# 底部详情托盘 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用一个原生外观、不遮挡主界面的底部托盘取代"撤销"黑色提示条和从它打开的整页补充面板；点方块后可直接填第一个可选字段，并可原地展开填写全部字段。同时把方块改矮。发布为 0.1.1。

**Architecture:** 托盘的规则（显示哪个字段、"全部 n 项"、自动消失计时、状态转换）是 Core 里的两个纯值类型，用 `swift test` 测试。界面是一个系统 `.sheet`，靠 `presentationDetents` 在三个高度间切换、靠 `presentationBackgroundInteraction` 让背景方块可点。字段列表从 `EntrySheet` 抽出为共用视图，`EntrySheet`（历史记录编辑）与托盘展开状态共用它。

**Tech Stack:** Swift 6.4、SwiftUI、SwiftData、Swift Testing、XCUITest。

**Spec:** `docs/superpowers/specs/2026-11-28-detail-tray-design.md`（行为规则 1–10 为准）；总体规范 `docs/superpowers/specs/2026-11-26-eventlog-design.md`。

## Global Constraints

- 没碰过的字段不存任何值；托盘控件的写入规则与 `EntrySheet` 完全相同（`NumberFieldText` 脏标记、`DurationEntry` 展开/写入规则不变）。
- 无必填字段的项目，记录只需一次点击、无确认。
- 每个进程只有一个 `ModelContainer`（`SharedStore`）；写入走 `EntryService`（失败时由 `WriteJournal` 撤销，不得使用 `rollback()`）。
- 所有界面文字走 String Catalog，en 与 zh-Hans；颜色、字体、圆角只经 `Theme`；数字等宽、文字比例字体；选中态用项目标识色。
- 现有无障碍标识符除被本计划明确替换的以外保持不变；被替换的标识符在所有测试中同步更新。
- 主界面除方块、头部、托盘外不新增任何东西。
- DEBUG 专用代码留在 `#if DEBUG` 内；测试钩子不进入 Release。
- 测试命令：`swift test --package-path Packages/EventLogCore`；构建：`xcodegen generate && xcodebuild -project EventLog.xcodeproj -scheme EventLog -destination 'platform=iOS Simulator,name=iPhone 17' build`；App/界面测试加 `-test-timeouts-enabled YES -default-test-execution-time-allowance 60 -maximum-test-execution-time-allowance 120`。
- 模拟器里 App 崩溃时不得反复重跑：读一次最新的 `~/Library/Logs/DiagnosticReports/EventLog-*.ips`，找到原因修好后再跑一次。任何 xcodebuild 运行超过 15 分钟即终止并报告。
- 每个提交以 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` 结尾。

## Review Focus

1. **托盘打开时连续点别的方块**：旧托盘被新记录替换，旧记录已填的值仍在、没有重复记录，新托盘显示新项目的字段。→ Task A
2. **在收起状态的数字/文本框里输入时托盘不能自动消失**，键盘出现不导致面板反复抖动。→ Task A
3. **撤销发生在已填了详情之后**：记录和它的所有字段值一起删除，不留孤立 `FieldValue`。→ Task A
4. **项目所有启用字段都是必填**：必填面板之后的托盘不显示字段控件、只显示"全部 n 项"，不出现空白控件区。→ Task A
5. **托盘打开时用户长按另一个方块进入详情、或从小组件链接打开**：托盘关闭，不出现两个面板叠加或 `pendingRequired` 残留。→ Task A

---

## File Structure

```
Packages/EventLogCore/Sources/EventLogCore/
  TrayPlan.swift          # 选哪个字段、"全部 n 项"、起始模式
  TrayLifecycle.swift     # 模式转换与自动消失计时
Packages/EventLogCore/Tests/EventLogCoreTests/
  TrayPlanTests.swift, TrayLifecycleTests.swift
EventLog/Entry/
  EntryFieldList.swift    # 从 EntrySheet 抽出的字段列表（含日期行），EntrySheet 与托盘共用
  EntrySheet.swift        # 改为使用 EntryFieldList
EventLog/Home/
  DetailTray.swift        # 托盘视图（收起 / 窄条 / 展开）
  HomeModel.swift         # toast → tray 状态
  HomeView.swift          # 呈现托盘 sheet，去掉 LogToast
  LogToast.swift          # 删除
  ProjectTile.swift       # Task B：改矮
```

---

### Task A: 托盘逻辑与界面

**Files:**
- Create: `TrayPlan.swift`, `TrayLifecycle.swift` 及其测试；`EventLog/Entry/EntryFieldList.swift`；`EventLog/Home/DetailTray.swift`
- Modify: `EventLog/Entry/EntrySheet.swift`, `EventLog/Home/HomeModel.swift`, `EventLog/Home/HomeView.swift`, `EventLog/Localizable.xcstrings`, 引用 `toast-*` 标识符的测试
- Delete: `EventLog/Home/LogToast.swift`

**Interfaces:**
- Consumes: `EntryService`（`setValue`、`input(for:in:)`、`delete`、`move`、`requiredFields(of:)`）、`ProjectService.activeFields(of:)`、`HomeModel` 现有的 `tap`、`completeRequired`、`openLogLink`、`widgetsDidChange`。
- Produces:

```swift
// Core
public struct TrayFieldInfo: Equatable, Sendable {
    public let id: UUID
    public let isRequired: Bool
    public init(id: UUID, isRequired: Bool)
}

public struct TrayPlan: Equatable, Sendable {
    /// activeFields 按字段排序传入（ProjectService.activeFields 的顺序）
    public init(activeFields: [TrayFieldInfo])
    public let quickFieldID: UUID?     // 第一个非必填字段；没有则 nil
    public let totalFields: Int        // 启用字段总数
    public var isStrip: Bool { get }   // totalFields == 0
    /// "全部 n 项"是否显示：有快捷字段时 totalFields > 1；无快捷字段时 totalFields >= 1
    public var showsAllLink: Bool { get }
}

public enum TrayMode: Equatable, Sendable { case strip, collapsed, expanded }

public struct TrayLifecycle: Equatable, Sendable {
    public static let initialTimeout: Duration      // .seconds(6)
    public static let afterValueTimeout: Duration   // .seconds(4)
    public init(plan: TrayPlan)                      // strip 或 collapsed，autoDismissAfter = 6s
    public private(set) var mode: TrayMode
    /// nil 表示不自动消失；视图每次值变化时用它重启计时
    public private(set) var autoDismissAfter: Duration?
    public mutating func touched()          // 任何非写值的触碰（拖动、聚焦输入框、点开时长）：autoDismissAfter = nil
    public mutating func valueCommitted()   // 收起状态下写入了值：autoDismissAfter = 4s（每次写入重新计时）；展开状态无效果
    public mutating func expand()           // mode = .expanded，autoDismissAfter = nil，之后不再恢复计时
}

// App
struct LoggedTray: Identifiable { let id: UUID; let entry: Entry; let plan: TrayPlan; var lifecycle: TrayLifecycle }
// HomeModel：var tray: LoggedTray?  取代 var toast: LoggedToast?
//   tap / completeRequired / openLogLink 成功后显示托盘（替换现有的）
//   undo() 删除 tray.entry 并关闭；dismissTray()；trayTouched()；trayValueCommitted()；expandTray()
//   计时用一个可取消的 Task，按 lifecycle.autoDismissAfter 重启；时长可注入以便测试（沿用现有 toastDuration 的注入方式）
struct EntryFieldList: View { init(entry: Entry, tint: Color, onValueCommitted: () -> Void, onInteraction: () -> Void) }
struct DetailTray: View { init(model: HomeModel) }
```

无障碍标识符：`tray`（托盘根）、`tray-undo`、`tray-all`（"全部 n 项"）、`tray-done`；替换原来的 `toast-undo`、`toast-details`。

- [ ] **Step 1: 写失败的测试** `TrayPlanTests.swift`

```swift
@Test func picksFirstOptionalFieldAndCountsAll() {
    let a = UUID(), b = UUID(), c = UUID()
    let p = TrayPlan(activeFields: [.init(id: a, isRequired: true), .init(id: b, isRequired: false), .init(id: c, isRequired: false)])
    #expect(p.quickFieldID == b); #expect(p.totalFields == 3); #expect(p.showsAllLink); #expect(!p.isStrip)
}
@Test func singleOptionalFieldHasNoAllLink() {
    let p = TrayPlan(activeFields: [.init(id: UUID(), isRequired: false)])
    #expect(p.quickFieldID != nil); #expect(!p.showsAllLink)
}
@Test func allRequiredShowsLinkWithoutQuickField() {
    let p = TrayPlan(activeFields: [.init(id: UUID(), isRequired: true)])
    #expect(p.quickFieldID == nil); #expect(p.showsAllLink)
}
@Test func noFieldsIsStrip() {
    let p = TrayPlan(activeFields: [])
    #expect(p.isStrip); #expect(!p.showsAllLink); #expect(p.quickFieldID == nil)
}
```

`TrayLifecycleTests.swift`：

```swift
@Test func startsCollapsedWithSixSeconds()      // plan 有字段 -> .collapsed, 6s；无字段 -> .strip, 6s
@Test func touchStopsTheTimer()                 // touched() -> nil；之后 valueCommitted() -> 4s
@Test func valueRestartsFourSeconds()           // 未触碰时 valueCommitted() -> 4s
@Test func expandIsStickyAndNeverTimesOut()     // expand() -> .expanded, nil；之后 valueCommitted()、touched() 仍为 nil
```

- [ ] **Step 2:** 运行，预期失败（类型未定义）；实现两个类型；再运行，预期通过。记录 RED/GREEN。
- [ ] **Step 3:** 从 `EntrySheet` 抽出 `EntryFieldList`（全部启用字段 + 日期行，写入走现有绑定逻辑，包含保存失败时从 `EntryService.input(for:in:)` 重读的处理）。`EntrySheet` 改用它，外观与行为不变；运行 `EntrySheetTests` 与 `EntrySheetUITests`，必须仍通过。
- [ ] **Step 4:** 实现 `DetailTray` 与 `HomeModel` 的托盘状态，按规格行为规则 1–10：
  - 呈现：`HomeView` 用 `.sheet(item: $model.tray)`；收起状态的高度按内容测量（`.height`），窄条为窄条高度，展开为 `.large`；`presentationBackgroundInteraction(.enabled(upThrough:))` 覆盖收起与窄条档位；向上拖到 `.large` 等同 `expand()`；在展开状态向下拖或点"完成"关闭。系统默认面板材质与圆角，标题行与控件用 `Theme`。
  - 收起状态的单字段控件复用 `FieldControl`（与 `EntryFieldList` 同一实现）；时长控件点"设置"时先 `expand()` 再展开滚轮；数字/文本获得焦点时 `touched()`，并在键盘出现时把档位切到系统 `.medium`（防止抖动）。
  - 托盘内任何写入都即时保存；写入成功后 `valueCommitted()` 并刷新方块与小组件（沿用 `widgetsDidChange`，在托盘关闭时触发一次，不在每次按键时触发）。
  - 关闭托盘的所有途径（自动消失、完成、下拉、撤销、被新托盘替换、长按进入详情、打开设置、小组件链接）都不得留下 `pendingRequired` 或第二个面板。
  - 文案（en / zh-Hans）：`Logged %@` / `已记录 %@`（沿用已有键则复用）、`Undo` / `撤销`、`All %lld details` / `全部 %lld 项`、`Done` / `完成`。
- [ ] **Step 5:** 删除 `LogToast.swift`；把所有 `toast-undo`/`toast-details` 用法替换为 `tray-undo`/`tray-all`；更新 `HomeModelTests` 中对 toast 的断言为 tray（包括计时测试，用注入的短时长）。
- [ ] **Step 6: 托管测试**（`EventLogTests`，`HomeModel` 层）覆盖 Review Focus 1、3、4、5：连续 `tap` 两个项目只剩一个托盘、旧记录值保留、记录总数正确；填值后 `undo()` 删除记录与其 `FieldValue`（经新 `ModelContext(container)` 读取验证）；全必填项目在 `completeRequired` 后 `tray.plan.quickFieldID == nil` 且 `showsAllLink`；托盘打开时 `openLogLink` / 进入详情会先关闭托盘、`pendingRequired` 不残留。
- [ ] **Step 7: 界面测试**（`EventLogUITests`）：点有字段的方块 → `tray` 出现且含第一个可选字段控件 → 点一个选项 → 托盘仍在、值被选中 → 点 `tray-all` → 出现全部字段与 `tray-done` → 点 `tray-done` 关闭 → 长按方块进入详情，历史第一条摘要包含所选值。另一条：点无字段项目 → 窄条 → `tray-undo` → 方块状态回到原值。Review Focus 2：在收起状态的数字框输入时等待超过 7 秒，托盘仍在。
- [ ] **Step 8:** 运行 `swift test`、构建、以及一次完整 `xcodebuild test`，全部通过；贴出摘要行。
- [ ] **Step 9:** 提交：`Replace the undo toast with a native detail tray`。

---

### Task B: 方块改矮、截图检查、版本号

**Files:**
- Modify: `EventLog/Home/ProjectTile.swift`（及 `NewProjectTile` 所在文件）、`project.yml`（版本号）、截图测试 `FinalScreenshotUITests`

- [ ] **Step 1:** 方块改矮：去掉名称上移后空出的下半部分，使默认字号下 iPhone 17 一屏至少显示 4 排方块（7 个项目 + 新建）；名称同排对齐规则不变；最大辅助字号下单列且至少看到两个方块；"新建项目"方块与项目方块同高。
- [ ] **Step 2:** `project.yml` 版本号改为 0.1.1（build 2），App 与小组件一致。
- [ ] **Step 3:** 扩展截图测试，覆盖：主界面（含一个今天记过 ×2 的项目）、托盘收起（有字段）、托盘收起后选中一个值、窄条、托盘展开、展开后在数字框输入（键盘弹出）、时长"设置"触发展开；en light、en dark、zh-Hans dark、zh-Hans light；以及 en 与 zh-Hans 最大辅助字号下的主界面与托盘收起。用 `TEST_RUNNER_SCREENSHOTS=1` 输出到工作区 `screens/tray/`，**逐张查看**英文全部与中文深色全部，对照规格行为规则逐条检查，发现问题当场修复并重拍。
- [ ] **Step 4:** 运行 `swift test`、构建、一次完整 `xcodebuild test`、以及 Release 配置构建（`-configuration Release -destination 'generic/platform=iOS Simulator'`），全部通过；贴出摘要行。
- [ ] **Step 5:** 提交：`Shorten tiles and bump to 0.1.1`。
