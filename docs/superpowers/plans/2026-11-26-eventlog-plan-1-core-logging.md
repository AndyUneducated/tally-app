# EventLog 计划一：能力验证与核心记录 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 做出一个能装到 iPhone 上日常使用的版本：新建项目和字段、主界面点一下记录、撤销、补充、查看和修改历史；并先验证免费账号下 Siri、小组件、App Group 是否可用。

**Architecture:** 所有数据模型和业务逻辑放在本地 Swift 包 `EventLogCore` 里（不依赖界面，可用 `swift test` 在 Mac 上快速测试，也便于以后给手表、iPad、Mac 复用）。App 目标 `EventLog` 只有 SwiftUI 界面，调用 Core。小组件扩展 `EventLogWidgets` 与 App 通过 App Group 共用同一个 SwiftData 存储。Xcode 工程由 XcodeGen 从 `project.yml` 生成，不手改 `.xcodeproj`。

**Tech Stack:** Swift 6.4、SwiftUI、SwiftData、App Intents、WidgetKit、String Catalog、Swift Testing、XcodeGen（仅开发工具，已安装在 `/opt/homebrew/bin/xcodegen`）。

**Spec:** `docs/superpowers/specs/2026-11-26-eventlog-design.md`。本计划覆盖其第 12 节的阶段 1 和阶段 2。阶段 3–7（分析、导入导出、Siri 和小组件正式功能、高级功能、打磨）各自另写计划，阶段 1 的验证结论会影响它们。

## Global Constraints

- 最低系统 iOS 26；Core 包同时声明 macOS 26 以便 `swift test`。
- 不引入任何第三方运行时依赖。
- SwiftData 模型必须满足 CloudKit 约束：所有属性有默认值或可空，所有关系可空，不使用 `@Attribute(.unique)`。
- 所有实体用 `UUID` 作为稳定标识。
- 界面文字全部走 String Catalog，提供 `en` 和 `zh-Hans`；开发语言为 `en`。不翻译使用者输入的内容。
- 外观和语言跟随系统，App 内不设开关。
- 颜色只通过 `Theme` 里的语义色使用，每个颜色有浅色和深色两套；数字用等宽字体。
- 没碰过的字段不存任何值（没有对应的 `FieldValue` 行）。
- 主界面不得出现图表、连续天数、成就、庆祝动画。
- 无必填字段的项目，记录只需一次点击，不得有确认弹窗。
- 暂定标识：App 名 `EventLog`，Bundle ID `dev.eventlog.app`，小组件 `dev.eventlog.app.widgets`，App Group `group.dev.eventlog.app`。若个人团队签名时冲突，统一加后缀并在 `project.yml` 一处修改。
- 测试命令：`swift test --package-path Packages/EventLogCore`。
- 构建命令：`xcodegen generate && xcodebuild -project EventLog.xcodeproj -scheme EventLog -destination 'platform=iOS Simulator,name=iPhone 17' build`。
- 每个任务结束时提交一次；提交信息用英文祈使句。

## Review Focus

以下五类情况设计文档没有逐条写明，但最可能在实际使用中出问题。每条的测试已加到对应任务里。

1. **换时区或出国后**，已有记录的日期不能变（在北京 23:30 记的头疼，到纽约后仍是那一天）。→ Task 2
2. **连续快速点同一个方块**：每次点击都应产生一条记录，提示条的"撤销"只撤销最后一条。→ Task 3
3. **项目名只有空格、或与已有项目重名**：纯空白应被拒绝，首尾空白应被去掉，重名允许。→ Task 4
4. **删掉一个已被历史记录用过的选项或标签**：历史记录仍要显示原来的文字，新录入时不再出现。→ Task 4
5. **数字字段的非常规输入**：小数点用逗号的地区、负数、空字符串、非数字文本。能解析的按地区解析，不能解析的不保存且不清掉原值。→ Task 7

---

## File Structure

```
project.yml                                   XcodeGen 工程定义（三个目标 + 包依赖 + entitlements）
Packages/EventLogCore/
  Package.swift
  Sources/EventLogCore/
    LocalDay.swift                            日历日值类型与相对天数
    FieldType.swift                           FieldType 枚举、FieldOption
    Models.swift                              四个 @Model：Project / FieldDefinition / Entry / FieldValue
    Store.swift                               ModelContainer 工厂（App Group 路径、内存模式）
    FieldInput.swift                          FieldInput 枚举与数字解析
    EntryService.swift                        记录、撤销、读写字段值、必填检查
    ProjectService.swift                      项目与字段的增删改、排序、归档
    ProjectSummary.swift                      主界面方块所需的汇总
  Tests/EventLogCoreTests/                    每个源文件对应一个测试文件
EventLog/                                     App 目标
  EventLogApp.swift
  Theme/Theme.swift                           语义色、项目调色板、字体
  Localizable.xcstrings
  Home/HomeView.swift, ProjectTile.swift, LogToast.swift, HomeModel.swift
  Entry/EntrySheet.swift, RequiredFieldsSheet.swift, FieldControls.swift
  ProjectEditor/ProjectEditorView.swift, FieldEditorView.swift
  Detail/ProjectDetailView.swift
  Settings/SettingsView.swift
  Intents/LogEntryIntent.swift                阶段 1 验证用的最小 Siri 动作
  EventLog.entitlements
EventLogWidgets/                              小组件扩展
  EventLogWidgets.swift                       阶段 1 验证用的最小交互小组件
  EventLogWidgets.entitlements
EventLogUITests/CoreFlowUITests.swift
docs/phase1-findings.md                       能力验证结论
```

---

### Task 1: 工程骨架

**Files:**
- Create: `project.yml`, `.gitignore`, `Packages/EventLogCore/Package.swift`, `Packages/EventLogCore/Sources/EventLogCore/Store.swift`, `Packages/EventLogCore/Tests/EventLogCoreTests/StoreTests.swift`, `EventLog/EventLogApp.swift`, `EventLog/EventLog.entitlements`, `EventLogWidgets/EventLogWidgets.swift`, `EventLogWidgets/EventLogWidgets.entitlements`

**Interfaces:**
- Produces:
  - `public enum Store { public static let appGroupID = "group.dev.eventlog.app"; public static func container(inMemory: Bool = false) throws -> ModelContainer }`。非内存模式下，存储文件放在 App Group 容器内的 `EventLog.store`；App Group 容器取不到时回落到应用支持目录。此任务里 schema 先为空数组，Task 2 补上模型。
  - Xcode scheme `EventLog`、`EventLogWidgets`；包产品 `EventLogCore`。

- [ ] **Step 1:** `git init`，写 `.gitignore`（忽略 `*.xcodeproj`、`.build/`、`DerivedData/`、`.superpowers/`、`xcuserdata/`）。
- [ ] **Step 2:** 写 `Package.swift`：`swift-tools-version: 6.2`，platforms `.iOS(.v26), .macOS(.v26)`，库产品 `EventLogCore`，测试目标 `EventLogCoreTests`。
- [ ] **Step 3: 写失败的测试** `StoreTests.swift`

```swift
import Testing
import SwiftData
@testable import EventLogCore

@Test func inMemoryContainerOpens() throws {
    let container = try Store.container(inMemory: true)
    #expect(container.configurations.first?.isStoredInMemoryOnly == true)
}
```

- [ ] **Step 4:** 运行 `swift test --package-path Packages/EventLogCore`，预期失败：`Store` 未定义。
- [ ] **Step 5:** 在 `Store.swift` 实现上述接口。
- [ ] **Step 6:** 再次运行测试，预期通过。
- [ ] **Step 7:** 写 `project.yml`：iOS 部署目标 26.0；应用目标 `EventLog`（源目录 `EventLog/`，依赖本地包 `EventLogCore` 和扩展 `EventLogWidgets`）；app-extension 目标 `EventLogWidgets`（源目录 `EventLogWidgets/`，依赖 `EventLogCore`）；UI 测试目标 `EventLogUITests`；两个目标的 entitlements 都含 `com.apple.security.application-groups = [group.dev.eventlog.app]`；`CODE_SIGN_STYLE: Automatic`，`DEVELOPMENT_TEAM` 留空由使用者在 Xcode 里选择；本地化 `en`、`zh-Hans`。
- [ ] **Step 8:** 写最小的 `EventLogApp.swift`（一个显示 "EventLog" 文字的窗口，`.modelContainer(try! Store.container())`）和最小的 `EventLogWidgets.swift`（一个只显示静态文字的 `StaticConfiguration` 小组件，Task 5 替换）。
- [ ] **Step 9:** 运行构建命令，预期 `** BUILD SUCCEEDED **`。
- [ ] **Step 10:** 提交：`chore: scaffold project, core package and targets`。

---

### Task 2: 日期与数据模型

**Files:**
- Create: `Sources/EventLogCore/LocalDay.swift`, `FieldType.swift`, `Models.swift`；`Tests/EventLogCoreTests/LocalDayTests.swift`, `ModelsTests.swift`
- Modify: `Sources/EventLogCore/Store.swift`（schema 改为四个模型）

**Interfaces:**
- Produces:

```swift
public struct LocalDay: Hashable, Comparable, Codable, Sendable {
    public let year: Int, month: Int, day: Int
    public init(year: Int, month: Int, day: Int)
    public init(date: Date, calendar: Calendar = .current)     // 取该时刻在 calendar 时区下的日历日
    public init?(key: Int)                                      // 20261126 -> 2026-11-26；非法返回 nil
    public var key: Int { get }                                 // year*10000 + month*100 + day
    public func days(until other: LocalDay) -> Int              // 用公历（UTC）计算，other 较晚为正
    public func adding(days: Int) -> LocalDay
    public static func today(calendar: Calendar = .current, now: Date = .now) -> LocalDay
}

public enum FieldType: String, Codable, CaseIterable, Sendable {
    case number, count, scale, rating, boolean, singleChoice, multiTag, duration, text
}

public struct FieldOption: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var isRemoved: Bool      // 软删除：历史仍可显示
}

@Model public final class Project {
    public var id: UUID = UUID()
    public var name: String = ""
    public var colorIndex: Int = 0
    public var symbolName: String? = nil
    public var sortIndex: Int = 0
    public var tracksTime: Bool = false
    public var isArchived: Bool = false
    public var createdAt: Date = Date.now
    @Relationship(deleteRule: .cascade, inverse: \FieldDefinition.project) public var fields: [FieldDefinition]? = []
    @Relationship(deleteRule: .cascade, inverse: \Entry.project) public var entries: [Entry]? = []
}

@Model public final class FieldDefinition {
    public var id: UUID = UUID()
    public var name: String = ""
    public var typeRaw: String = FieldType.text.rawValue
    public var isRequired: Bool = false
    public var isDisabled: Bool = false
    public var sortIndex: Int = 0
    public var unit: String? = nil          // number
    public var decimals: Int = 2            // number
    public var ratingMax: Int = 5           // rating：5 或 10
    public var options: [FieldOption] = []  // scale（顺序即档位高低）/ singleChoice / multiTag
    public var project: Project? = nil
    @Relationship(deleteRule: .cascade, inverse: \FieldValue.field) public var values: [FieldValue]? = []
    public var type: FieldType { get set }  // 包装 typeRaw
}

@Model public final class Entry {
    public var id: UUID = UUID()
    public var dayKey: Int = 0              // LocalDay.key，统计基准，创建后不随时区变化
    public var occurredAt: Date? = nil      // 即时记录时保存当前时刻；补记为 nil
    public var createdAt: Date = Date.now
    public var project: Project? = nil
    @Relationship(deleteRule: .cascade, inverse: \FieldValue.entry) public var values: [FieldValue]? = []
    public var day: LocalDay { get }
}

@Model public final class FieldValue {
    public var id: UUID = UUID()
    public var number: Double? = nil        // number / count / rating / duration（分钟）
    public var bool: Bool? = nil            // boolean
    public var text: String? = nil          // text
    public var optionIDs: [UUID] = []       // scale / singleChoice（一个）/ multiTag（多个）
    public var entry: Entry? = nil
    public var field: FieldDefinition? = nil
}
```

- [ ] **Step 1: 写失败的测试** `LocalDayTests.swift`

```swift
@Test func keyRoundTrips() {
    let d = LocalDay(year: 2026, month: 11, day: 26)
    #expect(d.key == 20261126)
    #expect(LocalDay(key: 20261126) == d)
    #expect(LocalDay(key: 20261341) == nil)
}

@Test func daysAcrossYearAndLeapDay() {
    #expect(LocalDay(year: 2026, month: 12, day: 30).days(until: LocalDay(year: 2027, month: 1, day: 2)) == 3)
    #expect(LocalDay(year: 2028, month: 2, day: 28).days(until: LocalDay(year: 2028, month: 3, day: 1)) == 2)
    #expect(LocalDay(year: 2026, month: 11, day: 26).adding(days: -40) == LocalDay(year: 2026, month: 10, day: 17))
}

@Test func daysUnaffectedByDaylightSaving() {
    // 美国 2026-03-08 进入夏令时，当天只有 23 小时
    #expect(LocalDay(year: 2026, month: 3, day: 7).days(until: LocalDay(year: 2026, month: 3, day: 9)) == 2)
}

@Test func dayTakenInGivenTimeZone() {
    var beijing = Calendar(identifier: .gregorian); beijing.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    var newYork = Calendar(identifier: .gregorian); newYork.timeZone = TimeZone(identifier: "America/New_York")!
    let instant = ISO8601DateFormatter().date(from: "2026-11-26T15:30:00Z")!   // 北京 23:30
    #expect(LocalDay(date: instant, calendar: beijing) == LocalDay(year: 2026, month: 11, day: 26))
    #expect(LocalDay(date: instant, calendar: newYork) == LocalDay(year: 2026, month: 11, day: 26))
    let late = ISO8601DateFormatter().date(from: "2026-11-26T17:00:00Z")!      // 北京次日 01:00
    #expect(LocalDay(date: late, calendar: beijing) == LocalDay(year: 2026, month: 11, day: 27))
}
```

- [ ] **Step 2:** 运行测试，预期失败：`LocalDay` 未定义。
- [ ] **Step 3:** 实现 `LocalDay.swift`。`days(until:)` 和 `adding(days:)` 一律用固定 UTC 的公历日历计算，避免夏令时影响。
- [ ] **Step 4:** 运行测试，预期通过。
- [ ] **Step 5: 写失败的测试** `ModelsTests.swift`

```swift
@Test func entryDayIsFixedAtCreation() throws {     // Review Focus 1
    let ctx = ModelContext(try Store.container(inMemory: true))
    let e = Entry(); e.dayKey = 20261126
    e.occurredAt = ISO8601DateFormatter().date(from: "2026-11-26T15:30:00Z")
    ctx.insert(e); try ctx.save()
    // 无论当前设备时区如何，day 只由 dayKey 决定
    #expect(e.day == LocalDay(year: 2026, month: 11, day: 26))
}

@Test func deletingProjectCascades() throws {
    let ctx = ModelContext(try Store.container(inMemory: true))
    let p = Project(); let f = FieldDefinition(); let e = Entry(); let v = FieldValue()
    ctx.insert(p); f.project = p; e.project = p; v.entry = e; v.field = f
    ctx.insert(f); ctx.insert(e); ctx.insert(v); try ctx.save()
    ctx.delete(p); try ctx.save()
    #expect(try ctx.fetchCount(FetchDescriptor<Entry>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<FieldDefinition>()) == 0)
    #expect(try ctx.fetchCount(FetchDescriptor<FieldValue>()) == 0)
}

@Test func fieldTypeWrapsRawValue() {
    let f = FieldDefinition(); f.type = .multiTag
    #expect(f.typeRaw == "multiTag")
}
```

- [ ] **Step 6:** 运行测试，预期失败。
- [ ] **Step 7:** 实现 `FieldType.swift`、`Models.swift`，并把四个模型加入 `Store.container` 的 schema。
- [ ] **Step 8:** 运行测试，预期全部通过。
- [ ] **Step 9:** 提交：`feat(core): add LocalDay and data models`。

---

### Task 3: 记录服务

**Files:**
- Create: `Sources/EventLogCore/FieldInput.swift`, `EntryService.swift`, `ProjectSummary.swift`；`Tests/EventLogCoreTests/EntryServiceTests.swift`, `ProjectSummaryTests.swift`

**Interfaces:**
- Consumes: Task 2 的模型和 `LocalDay`。
- Produces:

```swift
public enum FieldInput: Equatable, Sendable {
    case number(Double)          // number / count / rating / duration(分钟)
    case bool(Bool)
    case text(String)
    case options([UUID])         // scale / singleChoice 传一个，multiTag 传多个
}

public enum EntryServiceError: Error, Equatable { case typeMismatch, missingRequired([UUID]) }

@MainActor public struct EntryService {
    public init(context: ModelContext)

    /// 即时记录：day = 今天，occurredAt = now。不检查必填（由界面先收集）。
    @discardableResult public func logNow(_ project: Project, now: Date = .now, calendar: Calendar = .current) throws -> Entry
    /// 补记：occurredAt = nil。
    @discardableResult public func logPast(_ project: Project, on day: LocalDay) throws -> Entry
    /// 带初始值创建；缺少必填字段时抛 missingRequired 且不创建记录。
    @discardableResult public func log(_ project: Project, on day: LocalDay?, values: [UUID: FieldInput], now: Date = .now, calendar: Calendar = .current) throws -> Entry

    public func delete(_ entry: Entry) throws                                   // 撤销与删除共用
    public func setValue(_ input: FieldInput?, for field: FieldDefinition, in entry: Entry) throws
        // nil、空字符串（去空白后）、空 options 都表示"未填"：删除对应 FieldValue 行
    public func input(for field: FieldDefinition, in entry: Entry) -> FieldInput?
    public func missingRequiredFields(in entry: Entry) -> [FieldDefinition]     // 只看启用且必填的字段
    public func requiredFields(of project: Project) -> [FieldDefinition]        // 启用且必填，按 sortIndex
    public func move(_ entry: Entry, to day: LocalDay) throws                   // 改日期；occurredAt 置 nil
}

public struct ProjectSummary: Equatable, Sendable {
    public let lastDay: LocalDay?
    public let daysSinceLast: Int?       // 今天记过则为 0
    public let todayCount: Int
    public let lastSevenDays: [Bool]     // 共 7 个，从 6 天前到今天
    public init(project: Project, today: LocalDay)
}
```

- [ ] **Step 1: 写失败的测试** `EntryServiceTests.swift`（每个测试用内存容器新建一个带字段的 `Project`）

```swift
@Test func logNowStoresDayAndTimeWithoutValues() throws {
    // logNow 后：entry.day == 传入 calendar 下的今天；occurredAt == now；values 为空
}
@Test func rapidTapsCreateSeparateEntriesAndUndoRemovesOnlyLast() throws {   // Review Focus 2
    // 连续三次 logNow -> entries.count == 3；delete(最后一条) -> count == 2，前两条 id 不变
}
@Test func logPastHasNoTime() throws {
    // logPast(on: 2026-11-20) -> dayKey == 20261120, occurredAt == nil
}
@Test func setValueNilRemovesRow() throws {
    // setValue(.bool(false)) 后 input == .bool(false)（"否"是一个值，不是未填）
    // setValue(nil) 后 input == nil 且 FieldValue 总数为 0
}
@Test func blankTextAndEmptyOptionsMeanUnset() throws {
    // setValue(.text("   ")) 和 setValue(.options([])) 都不留下 FieldValue 行
}
@Test func typeMismatchThrows() throws {
    // 对 boolean 字段 setValue(.number(1)) 抛 EntryServiceError.typeMismatch，原值不变
}
@Test func logWithMissingRequiredCreatesNothing() throws {
    // 项目有必填字段 f；log(values: [:]) 抛 .missingRequired([f.id])；Entry 总数为 0
}
@Test func disabledRequiredFieldIsNotRequired() throws {
    // f.isRequired = true, f.isDisabled = true -> requiredFields(of:) 为空
}
@Test func moveChangesDayAndClearsTime() throws
```

`ProjectSummaryTests.swift`：

```swift
@Test func summaryForProjectLoggedTwiceToday() throws {
    // today = 2026-11-26，两条今天的记录、一条 11-23 的记录
    // todayCount == 2, daysSinceLast == 0, lastSevenDays == [false,false,false,true,false,false,true]
}
@Test func summaryForNeverLoggedProject() throws {
    // lastDay == nil, daysSinceLast == nil, todayCount == 0, lastSevenDays 全 false
}
@Test func summaryFortyDaysAgo() throws { /* daysSinceLast == 40 */ }
```

- [ ] **Step 2:** 运行测试，预期失败：类型未定义。
- [ ] **Step 3:** 实现三个源文件。`setValue` 的类型匹配规则：`.number` 对应 number/count/rating/duration，`.bool` 对应 boolean，`.text` 对应 text，`.options` 对应 scale/singleChoice/multiTag；scale 和 singleChoice 传入多个 id 时只保留第一个。
- [ ] **Step 4:** 运行测试，预期全部通过。
- [ ] **Step 5:** 提交：`feat(core): add entry logging service and project summary`。

---

### Task 4: 项目与字段管理服务

**Files:**
- Create: `Sources/EventLogCore/ProjectService.swift`；`Tests/EventLogCoreTests/ProjectServiceTests.swift`

**Interfaces:**
- Consumes: Task 2 模型。
- Produces:

```swift
public enum ProjectServiceError: Error, Equatable { case emptyName, typeLockedByData, fieldHasData }

@MainActor public struct ProjectService {
    public static let paletteCount = 10
    public init(context: ModelContext)

    @discardableResult public func createProject(name: String) throws -> Project
        // name 去首尾空白；为空抛 emptyName；sortIndex 排到最后；colorIndex 取未被使用的最小下标，都用过则取使用最少的
    public func rename(_ project: Project, to name: String) throws
    public func activeProjects() throws -> [Project]          // 未归档，按 sortIndex
    public func archivedProjects() throws -> [Project]
    public func reorder(_ projects: [Project]) throws         // 按数组顺序重写 sortIndex
    public func setArchived(_ project: Project, _ archived: Bool) throws
    public func delete(_ project: Project) throws

    @discardableResult public func addField(to project: Project, name: String, type: FieldType) throws -> FieldDefinition
    public func hasData(_ field: FieldDefinition) -> Bool
    public func changeType(of field: FieldDefinition, to type: FieldType) throws   // hasData 时抛 typeLockedByData
    public func deleteField(_ field: FieldDefinition) throws                       // hasData 时抛 fieldHasData，应改用停用
    public func reorderFields(_ fields: [FieldDefinition]) throws
    @discardableResult public func addOption(to field: FieldDefinition, label: String) throws -> FieldOption
        // 去空白；与某个未移除选项同名（不分大小写）时返回已有的那个；与已移除的同名则恢复它
    public func removeOption(_ optionID: UUID, from field: FieldDefinition) throws
        // 有记录引用时软删除（isRemoved = true），否则真正移除
    public func activeFields(of project: Project) -> [FieldDefinition]            // 启用，按 sortIndex
    public func activeOptions(of field: FieldDefinition) -> [FieldOption]         // 未移除，保持顺序
}
```

- [ ] **Step 1: 写失败的测试**

```swift
@Test func nameIsTrimmedAndBlankRejected() throws {            // Review Focus 3
    // createProject("  头疼 ").name == "头疼"
    // createProject("   ") 抛 .emptyName，项目总数不变
    // 再次 createProject("头疼") 成功，共两个同名项目，id 不同
}
@Test func colorsAreAssignedWithoutRepeatUntilPaletteExhausted() throws {
    // 连建 10 个项目，colorIndex 集合 == Set(0..<10)；第 11 个的 colorIndex 在 0..<10 内
}
@Test func newProjectGoesLast_andReorderPersists() throws
@Test func archivedProjectsLeaveActiveList() throws
@Test func typeChangeAllowedOnlyWithoutData() throws {
    // 无数据：changeType 成功。写入一个值后：抛 .typeLockedByData，type 不变
}
@Test func fieldWithDataCannotBeDeletedButCanBeDisabled() throws {
    // deleteField 抛 .fieldHasData；isDisabled = true 后 activeFields 不含它，FieldValue 仍在
}
@Test func removedOptionStaysReadableInHistory() throws {      // Review Focus 4
    // 选项 "熬夜" 被一条记录引用后 removeOption：
    //   field.options 仍含该 id 且 isRemoved == true；activeOptions 不含它；
    //   该记录的 optionIDs 仍含该 id，可查回 label "熬夜"
    // 未被引用的选项 removeOption 后从 field.options 中消失
}
@Test func addingDuplicateOptionReturnsExistingAndRestoresRemoved() throws
```

- [ ] **Step 2:** 运行测试，预期失败。
- [ ] **Step 3:** 实现 `ProjectService.swift`。
- [ ] **Step 4:** 运行测试，预期全部通过。
- [ ] **Step 5:** 提交：`feat(core): add project and field management service`。

---

### Task 5: 能力验证（阶段 1 的闸门）

目的：在投入界面开发前，确认免费账号下三项能力可用。这一步需要使用者配合，完成后**停下来向使用者汇报**，再继续 Task 6。

**Files:**
- Create: `EventLog/Intents/LogEntryIntent.swift`, `docs/phase1-findings.md`
- Modify: `EventLogWidgets/EventLogWidgets.swift`, `EventLog/EventLogApp.swift`

**Interfaces:**
- Consumes: `Store.container()`, `EntryService.logNow`, `ProjectService.createProject/activeProjects`。
- Produces（后续 Siri/小组件计划会扩展它们）:
  - `struct ProjectEntity: AppEntity`（`id: UUID`，显示名为项目名，`EntityStringQuery` 按名称匹配未归档项目）
  - `struct LogEntryIntent: AppIntent`（参数 `project: ProjectEntity`；`perform()` 调 `EntryService.logNow`，返回含项目名的对话结果；`openAppWhenRun = false`）
  - `struct EventLogShortcuts: AppShortcutsProvider`，短语 `"Log \(\.$project) in \(.applicationName)"` 及对应中文 `"用\(.applicationName)记\(\.$project)"`
  - 小号主屏小组件：显示第一个未归档项目的名称和 `daysSinceLast`，一个 `Button(intent: LogEntryIntent(...))`

- [ ] **Step 1:** 实现上述 Intent、实体、短语提供者；App 启动时若没有任何项目，创建一个名为 "Test" 的项目（仅此任务临时使用，Task 6 删除这段）。App 主窗口显示该项目的记录总数。
- [ ] **Step 2:** 实现交互小组件，点击按钮调用 `LogEntryIntent`，完成后 `WidgetCenter.shared.reloadAllTimelines()`。
- [ ] **Step 3:** 运行构建命令，预期 `** BUILD SUCCEEDED **`。
- [ ] **Step 4（模拟器）:** 安装到 iPhone 17 模拟器。验证并记录：
  - 在"快捷指令"App 里能看到并运行 "Log Test in EventLog"，App 内计数加 1。
  - 主屏添加小组件，点按钮后不打开 App，回到 App 计数加 1（证明 App Group 共享存储生效）。
- [ ] **Step 5（真机，需要使用者）:** 请使用者：在 Xcode 的 Settings → Accounts 登录自己的 Apple ID；用数据线连接 iPhone 并在手机上开启开发者模式；在 `project.yml` 填入其个人团队 ID 后重新生成工程；运行到真机；在手机 设置 → 通用 → VPN 与设备管理 中信任开发者。然后验证并记录：
  - 签名是否成功（App Group 权限在个人团队下是否被接受）。
  - 对 Siri 说 "Log Test in EventLog"（英文系统）或 "用 EventLog 记 Test"（中文系统）是否被识别并执行。
  - 不带 App 名的说法是否可用（预期不可用）。
  - 主屏小组件和锁屏小组件的按钮是否能直接记录。
- [ ] **Step 6:** 把每一项的结果（可用 / 不可用 / 有条件可用，及报错原文）写进 `docs/phase1-findings.md`。
- [ ] **Step 7:** 提交：`feat: capability spike for Siri, widget and app group`。
- [ ] **Step 8: 停下并汇报。** 全部可用则继续。任何一项不可用时，向使用者说明影响和可选方案（例如购买开发者账号、小组件改为点击后打开 App），由使用者决定，不自行绕过。

---

### Task 6: 主题、双语与主界面

**Files:**
- Create: `EventLog/Theme/Theme.swift`, `EventLog/Localizable.xcstrings`, `EventLog/Home/HomeModel.swift`, `HomeView.swift`, `ProjectTile.swift`, `LogToast.swift`；`Packages/EventLogCore/Sources/EventLogCore/RelativeDayText.swift`；`Tests/EventLogCoreTests/RelativeDayTextTests.swift`
- Modify: `EventLog/EventLogApp.swift`（根视图改为 `HomeView`，删除 Task 5 的临时 "Test" 项目逻辑）

**Interfaces:**
- Consumes: `ProjectService`, `EntryService`, `ProjectSummary`。
- Produces:

```swift
// Core
public enum RelativeDay: Equatable, Sendable {
    case never, today(count: Int), daysAgo(Int)
    public init(summary: ProjectSummary)
}

// App
enum Theme {
    static let background: Color, tile: Color, tileBorder: Color, textPrimary: Color, textSecondary: Color, dotOff: Color
    static func projectColor(_ index: Int) -> Color     // 10 色，各有浅/深两套，定义在资源目录
    static let numberFont: Font                         // 等宽，用于大数字
}

@MainActor @Observable final class HomeModel {
    init(context: ModelContext)
    var projects: [Project]
    var toast: LoggedToast?                             // struct LoggedToast { let entry: Entry; let projectName: String }
    var pendingRequired: Project?                       // 非 nil 时界面弹出必填面板
    func tap(_ project: Project)                        // 无必填：logNow + 设置 toast + 触感；有必填：设置 pendingRequired
    func undo()                                         // 删除 toast.entry 并清空 toast
    func dismissToast()
    func summary(for project: Project) -> ProjectSummary
    func reload()
}
```

  - 提示条显示 5 秒后自动消失；显示期间再次记录则替换为新的并重新计时。
  - 相对时间文案（String Catalog，英文需处理单复数）：never → "未记录" / "Not yet"；today(1) → "今天" / "Today"；today(n>1) → "今天 ×n" / "Today ×n"；daysAgo(1) → "1 天前" / "1 day ago"；daysAgo(n) → "n 天前" / "n days ago"。
  - 方块布局依据 `docs/mockups/data-style-light-dark.html`：左上项目色圆点、右上七个小点、项目名、大号等宽数字加小号单位。
  - 首次长按提示：主界面底部一行小字"长按方块查看详情" / "Touch and hold a tile for details"，使用者第一次成功长按进入详情后永久隐藏（`@AppStorage("didLongPress")`）。
  - 没有项目时：只显示"新建"方块和一句"点 ＋ 新建第一个项目" / "Tap + to create your first project"。
  - 每个方块设置 `accessibilityIdentifier("tile-\(project.name)")`，"新建"方块为 `"tile-new"`，提示条按钮为 `"toast-undo"`、`"toast-details"`。

- [ ] **Step 1: 写失败的测试** `RelativeDayTextTests.swift`

```swift
@Test func relativeDayFromSummary() {
    // todayCount 2 -> .today(count: 2)；daysSinceLast 3 -> .daysAgo(3)；lastDay nil -> .never
}
```

- [ ] **Step 2:** 运行测试，预期失败；实现 `RelativeDay`；再运行，预期通过。
- [ ] **Step 3:** 实现 `Theme.swift` 和颜色资源；建立 `Localizable.xcstrings`，含本任务全部文案的 `en` 和 `zh-Hans`。
- [ ] **Step 4:** 实现 `HomeModel`、`ProjectTile`、`LogToast`、`HomeView`（两列 `LazyVGrid`；点击调 `tap`；`.onLongPressGesture` 导航到详情，此任务先导航到占位页；右上角齿轮先导航到占位的设置页；编辑模式下可拖动排序并调用 `ProjectService.reorder`）。"新建"方块此任务先弹出只含名称输入框的简易对话框，Task 8 替换为完整编辑页。
- [ ] **Step 5:** 运行构建命令，预期成功；`swift test` 全部通过。
- [ ] **Step 6:** 在模拟器里新建"喝可乐"，点两次，截图确认显示"今天 ×2"、提示条出现、点"撤销"后变回"今天"。分别切换浅色/深色、中文/英文各截一张，对照样图检查。
- [ ] **Step 7:** 提交：`feat(app): home grid with one-tap logging, undo toast, theme and localization`。

---

### Task 7: 字段控件与补充面板

**Files:**
- Create: `EventLog/Entry/FieldControls.swift`, `EntrySheet.swift`, `RequiredFieldsSheet.swift`；`Packages/EventLogCore/Sources/EventLogCore/NumberParsing.swift`；`Tests/EventLogCoreTests/NumberParsingTests.swift`
- Modify: `EventLog/Home/HomeView.swift`（接入两个面板）

**Interfaces:**
- Consumes: `EntryService.setValue/input/requiredFields/log/move/delete`, `ProjectService.activeFields/activeOptions/addOption`。
- Produces:

```swift
// Core
public enum NumberParsing {
    public static func parse(_ text: String, locale: Locale = .current) -> Double?
        // 去空白；按 locale 的小数点和分组符解析；允许负数；空串、非数字、非有限值返回 nil
    public static func format(_ value: Double, decimals: Int, locale: Locale = .current) -> String
}

// App
struct FieldControl: View { init(field: FieldDefinition, value: Binding<FieldInput?>) }   // 按 field.type 分派
struct EntrySheet: View { init(entry: Entry) }                    // 全部启用字段 + 日期 +（tracksTime 时）时刻 + 删除
struct RequiredFieldsSheet: View { init(project: Project, onDone: (Entry) -> Void) }
```

  各类型的控件与"未填"状态（设计文档 5.2、5.3）：
  - number：数字键盘文本框，占位符显示单位；失去焦点时用 `NumberParsing.parse`，解析失败则恢复为原值的显示，不写入。
  - count：`－ 数值 ＋`，未填时数值显示"–"，点"＋"变为 1，减到 0 以下不允许，另有"清除"。
  - scale / singleChoice：一排（放不下则换行）可点按钮，再点已选中的取消选择。
  - rating：1…ratingMax 的一排数字，再点取消。
  - boolean："是｜否"两个按钮，初始都不选中，再点取消。
  - multiTag：可点标签（`activeOptions`），末尾"＋"当场新增（调 `addOption`）并自动选中。
  - duration：时/分滚轮，另有"清除"；存为分钟数。
  - text：多行文本框。
  - 记录引用了已移除的选项时，该选项仍以弱化样式显示在该条记录的面板里，可取消选择。

  `EntrySheet`：每次改动立即调用 `setValue` 保存，没有"保存"按钮，只有"完成"用于关闭。日期行可改（调 `move`），不允许选未来日期。必填字段在名称旁标"必填"，但历史记录缺少必填值时不阻止关闭。底部有"删除这条记录"，需二次确认。
  `RequiredFieldsSheet`：只列出 `requiredFields(of:)`；全部填好前"完成"不可点；完成时调 `EntryService.log(project, on: nil, values:)`；取消则不创建记录。

- [ ] **Step 1: 写失败的测试** `NumberParsingTests.swift`（Review Focus 5）

```swift
@Test func parsesByLocale() {
    #expect(NumberParsing.parse("68.5", locale: Locale(identifier: "en_US")) == 68.5)
    #expect(NumberParsing.parse("68,5", locale: Locale(identifier: "de_DE")) == 68.5)
    #expect(NumberParsing.parse("1,234.5", locale: Locale(identifier: "en_US")) == 1234.5)
    #expect(NumberParsing.parse(" -3 ", locale: Locale(identifier: "zh_CN")) == -3)
}
@Test func rejectsNonNumbers() {
    for bad in ["", "   ", "abc", "12abc", "--1", "1.2.3"] {
        #expect(NumberParsing.parse(bad, locale: Locale(identifier: "en_US")) == nil)
    }
}
@Test func formatsWithDecimals() {
    #expect(NumberParsing.format(68, decimals: 0, locale: Locale(identifier: "en_US")) == "68")
    #expect(NumberParsing.format(68.5, decimals: 2, locale: Locale(identifier: "en_US")) == "68.50")
}
```

- [ ] **Step 2:** 运行测试，预期失败；实现 `NumberParsing`；再运行，预期通过。
- [ ] **Step 3:** 实现 `FieldControls.swift`（九种控件，文案加入 String Catalog）。
- [ ] **Step 4:** 实现 `EntrySheet` 和 `RequiredFieldsSheet`，并在 `HomeView` 接入：提示条"补充"打开 `EntrySheet(toast.entry)`；`pendingRequired` 非空时弹出 `RequiredFieldsSheet`，完成后显示提示条。
- [ ] **Step 5:** 运行构建命令和 `swift test`，预期都通过。
- [ ] **Step 6:** 模拟器验证并截图：为项目加齐九种字段（此时可在调试菜单或测试数据里添加，Task 8 才有正式入口——用 `#if DEBUG` 的启动参数 `-seedDemo` 生成"头疼"示例项目），逐个控件设置值、取消值，关闭面板重开后值保持；把一个字段设为必填后点方块，确认弹出必填面板，取消不产生记录。
- [ ] **Step 7:** 提交：`feat(app): field controls, entry sheet and required-fields sheet`。

---

### Task 8: 新建与编辑项目

**Files:**
- Create: `EventLog/ProjectEditor/ProjectEditorView.swift`, `FieldEditorView.swift`
- Modify: `EventLog/Home/HomeView.swift`（"新建"方块改为弹出 `ProjectEditorView`）

**Interfaces:**
- Consumes: `ProjectService` 全部接口。
- Produces: `struct ProjectEditorView: View { init(project: Project?) }`（nil 表示新建）；`struct FieldEditorView: View { init(field: FieldDefinition) }`。

  行为：
  - 新建时名称输入框自动获得焦点；名称去空白后为空时"完成"不可点。输入名称后直接点"完成"即创建，其余都可不填。
  - 新建时点"取消"不留下任何数据（先在内存里编辑，完成时才写入）。
  - 字段列表：可拖动排序；"添加字段"先选类型（九种，每种一行名称加一句说明）再填名称。
  - `FieldEditorView`：名称、必填开关（默认关）、类型（`hasData` 时只读并注明"已有记录，不能更改类型"）、类型配置（number 的单位和小数位 0–3；rating 的上限 5 或 10；scale/singleChoice/multiTag 的选项列表，可增删改名，scale 可拖动调整档位顺序）、"停用此字段"开关、"删除字段"（`hasData` 时不显示，只提供停用）。
  - "更多"区：颜色（10 色）和图标（一组 SF Symbols，可不选）。**不显示"精确到时间"**——它属于高级功能，由后续计划在全局开关打开后才加到这里。
  - 编辑已有项目时底部无删除按钮；归档和删除在项目详情的菜单里（Task 9）。

- [ ] **Step 1:** 实现两个视图和全部文案（`en`、`zh-Hans`）。
- [ ] **Step 2:** 运行构建命令，预期成功。
- [ ] **Step 3:** 模拟器验证并截图：只输入"理发"点完成，主界面出现方块且可点击记录；再编辑它，加"价格"（数字，单位"元"，0 位小数）和"理发店"（单选，两个选项）；记录一次并补充这两个字段；回到编辑页确认"价格"的类型已变为只读。新建到一半点"取消"，主界面不多出方块。
- [ ] **Step 4:** 提交：`feat(app): project and field editor`。

---

### Task 9: 项目详情、设置与核心流程测试

**Files:**
- Create: `EventLog/Detail/ProjectDetailView.swift`, `EventLog/Settings/SettingsView.swift`, `EventLogUITests/CoreFlowUITests.swift`；`Packages/EventLogCore/Sources/EventLogCore/EntrySummaryText.swift`；`Tests/EventLogCoreTests/EntrySummaryTextTests.swift`
- Modify: `EventLog/Home/HomeView.swift`（长按和齿轮导航到真实页面）

**Interfaces:**
- Consumes: 前面全部。
- Produces:

```swift
// Core
public enum EntrySummaryText {
    /// 历史列表每行右侧的摘要：按字段顺序把已填的值用 " · " 连接；文本字段不进摘要；未填的跳过。
    /// 例：等级"中"、吃药 是、诱因 [熬夜] -> "中 · 吃药 · 熬夜"；数字 68 单位"元" -> "68 元"；时长 90 分钟 -> "1h 30m"
    /// boolean 为 true 时显示字段名，为 false 时显示 "字段名: 否"（由调用方传入本地化的否定词）
    public static func summary(for entry: Entry, noWord: String, locale: Locale = .current) -> String
}
```

  `ProjectDetailView`：
  - 顶部一个数字卡片"距上次"。（"本月""平均间隔"和图表属于阶段 3 的分析计划，此处不放占位。）
  - 历史列表：按 `dayKey` 降序、同日按 `createdAt` 降序；每行左侧日期（今年省略年份；`tracksTime` 关闭时不显示时刻），右侧 `EntrySummaryText`；点一行打开 `EntrySheet`；左滑删除需确认。
  - 右上角"…"菜单：编辑项目（`ProjectEditorView`）、添加过去的记录（先选日期，不可选未来，然后 `logPast` 并打开 `EntrySheet`；有必填字段时走 `RequiredFieldsSheet` 的带日期版本）、归档、删除项目（确认框写明"将同时删除 N 条记录，无法恢复"）。
  - 首次进入时设置 `didLongPress = true`。

  `SettingsView`：已归档的项目（可恢复、可删除）；关于（版本号）。高级功能开关和导入导出由后续计划加入，此处不留占位。

- [ ] **Step 1: 写失败的测试** `EntrySummaryTextTests.swift`

```swift
@Test func summaryJoinsFilledFieldsInOrderAndSkipsUnset() throws {
    // 字段顺序：程度(scale: 轻/中/重)、吃药(boolean)、诱因(multiTag)、备注(text)
    // 值：中、true、[熬夜]、"睡得晚" -> "中 · 吃药 · 熬夜"
    // 只填吃药 = false -> "吃药: 否"
    // 什么都没填 -> ""
}
@Test func summaryShowsRemovedOptionLabel() throws     // 被软删除的选项仍显示原文
@Test func summaryFormatsNumberUnitAndDuration() throws {
    // number 68, unit "元", decimals 0 -> "68 元"；duration 90 -> "1h 30m"
}
```

- [ ] **Step 2:** 运行测试，预期失败；实现 `EntrySummaryText`；再运行，预期通过。
- [ ] **Step 3:** 实现 `ProjectDetailView`、`SettingsView`，接入导航和文案。
- [ ] **Step 4: 写 UI 测试** `CoreFlowUITests.swift`（启动参数 `-inMemoryStore` 让 App 用内存容器，在 `EventLogApp` 里读取该参数）

```swift
func testCreateLogUndoAndOpenDetail() {
    // 点 tile-new，输入 "Cola"，完成 -> 存在 tile-Cola
    // 点 tile-Cola -> 出现 toast-undo；tile 文字含 "Today"
    // 再点一次 -> tile 文字含 "×2"
    // 点 toast-undo -> tile 文字不含 "×2"
    // 长按 tile-Cola -> 出现详情页标题 "Cola"，历史列表有 1 行
}
```

- [ ] **Step 5:** 运行 `xcodebuild test -project EventLog.xcodeproj -scheme EventLog -destination 'platform=iOS Simulator,name=iPhone 17'`，预期通过；`swift test` 全部通过。
- [ ] **Step 6:** 模拟器里按 浅色/深色 × 中文/英文 四种组合，对主界面、补充面板、项目编辑、项目详情各截一张，检查：文字不截断、对比度足够、最大动态字号下方块内容不重叠。发现的问题当场修复。
- [ ] **Step 7:** 真机验证（需要使用者）：安装到 iPhone，完成一次"新建项目 → 点击记录 → 撤销 → 补充 → 长按看历史 → 修改一条 → 补记一条"的完整流程。
- [ ] **Step 8:** 提交：`feat(app): project detail, settings and core flow UI test`。

---

### Task 10: 品牌——名称与图标

使用者在执行过程中决定：App 名称为 **多久了 / Since**，图标为"正字"（四道竖线加一道斜杠的计数符号）。

**Files:**
- Create: `EventLog/Assets.xcassets/AppIcon.appiconset/`（`Contents.json` 与三张 1024×1024 PNG）、`tools/make_icon.swift`（生成这三张 PNG 的脚本，可重复运行）、`EventLog/InfoPlist.xcstrings`、`EventLogWidgets/InfoPlist.xcstrings`
- Modify: `project.yml`、`Packages/EventLogCore/Sources/EventLogCore/Store.swift`、`EventLog/AppShortcuts.xcstrings`、`EventLog/Settings/SettingsView.swift`、相关测试

**Interfaces:**
- Produces: 显示名 en `Since` / zh-Hans `多久了`；Bundle ID 前缀 `dev.sinceapp`（App `dev.sinceapp.app`，小组件 `dev.sinceapp.app.widgets`，App Group `group.dev.sinceapp.app`，`Store.appGroupID` 同步修改）。内部名称（target、scheme、`EventLogCore` 包、文件夹）保持不变。

图标规格（三个外观，asset catalog 的 Any / Dark / Tinted）：

| 外观 | 背景 | 四道竖线 | 斜杠 |
|---|---|---|---|
| Any（浅色） | 不透明 `#F3F3F5` | `#111114` | `#5856D6` |
| Dark | 透明（由系统提供深色底） | `#F2F2F7` | `#7D7AFF` |
| Tinted | 透明，整图为灰度 | `#FFFFFF` | `#B4B4B8` |

几何（在 1024 画布上）：四道竖线 x = 288、437、587、736，自 y = 320 到 y = 704；斜杠自 (192, 640) 到 (832, 384)；线宽 64，圆头。不要自行加圆角或内边距——系统会裁切。

- [ ] **Step 1:** 写 `tools/make_icon.swift`（CoreGraphics，无第三方依赖），运行后在 appiconset 里生成 `icon-any.png`、`icon-dark.png`、`icon-tinted.png`；写 `Contents.json` 声明三个外观。删除 `project.yml` 里的 `ASSETCATALOG_COMPILER_APPICON_NAME: ""` 权宜设置。
- [ ] **Step 2:** 用 `InfoPlist.xcstrings` 本地化 `CFBundleDisplayName`（App 与小组件）：en `Since`，zh-Hans `多久了`。设置页"关于"里显示的 App 名称取自 bundle 的本地化显示名，不写死字符串。
- [ ] **Step 3:** Siri：`INAlternativeAppNames` 去掉临时的"留痕"和"Event Log"，改为 `多久了`（发音提示 `duo jiu le`）与 `Since`，使两种系统语言下都能用任一名称唤起。中文口令保持 `用\(.applicationName)记\(\.$project)` 等三句不变。
- [ ] **Step 4:** `project.yml` 的 `PRODUCT_BUNDLE_IDENTIFIER_PREFIX` 改为 `dev.sinceapp`，`Store.appGroupID` 改为 `group.dev.sinceapp.app`；全仓库搜索 `eventlog`（不分大小写）确认没有遗漏的标识符或用户可见文字（内部 target/包/类型名除外）。
- [ ] **Step 5:** 加一个 Core 测试断言 `Store.appGroupID == "group.dev.sinceapp.app"`；更新受影响的测试。运行 `swift test`、构建命令、以及一次完整 `xcodebuild test`，全部通过。
- [ ] **Step 6:** 模拟器验证并截图（保存到工作区 `screens/task-10/`）：主屏上的图标在浅色、深色、着色三种外观下各一张；主屏图标下方的名称在英文与中文系统下各一张；设置页"关于"。逐张查看并如实报告。
- [ ] **Step 7:** 提交：`feat: brand as Since / 多久了 with tally app icon`。

---

### Task 11: 英文界面优化

使用者说明未来英文用户居多。本任务让英文界面与中文界面同样自然。

**Files:**
- Modify: `EventLog/Theme/Theme.swift`、`EventLog/Home/ProjectTile.swift`、`EventLog/Home/HomeView.swift`、`EventLog/Detail/*.swift`、`EventLog/Entry/FieldControls.swift`、`EventLog/Localizable.xcstrings`、`EventLogWidgets/Localizable.xcstrings`、`Packages/EventLogCore/Sources/EventLogCore/EntrySummaryText.swift` 及测试
- Create: `Packages/EventLogCore/Sources/EventLogCore/StatusText.swift`、`Tests/EventLogCoreTests/StatusTextTests.swift`

**Interfaces:**
- Produces:

```swift
/// 把方块/详情卡片的大字状态拆成"数字部分"和"文字部分"，供界面分别用等宽与比例字体渲染。
public struct StatusText: Equatable, Sendable {
    public enum Part: Equatable, Sendable { case number(String), word(String) }
    public let parts: [Part]
    /// number 为 nil 表示纯文字状态（Today / Not yet）
    public init(relativeDay: RelativeDay, todayWord: String, notYetWord: String, daysAgoFormat: (Int) -> String)
}
```

要求：
1. **只有数字用等宽字体。** "3 days ago" 中的 "3"、"×2" 中的数字保持等宽；"Today"、"Not yet"、"days ago" 用比例字体，不得出现被拉开的字距。中文同理（"今天""未记录""天前"）。
2. **英文下逐页检查并修复**（默认字号与最大辅助功能字号）：主界面、提示条、补充面板、必填面板、项目编辑、字段编辑、项目详情及其菜单、设置页。不得有截断成省略号的按钮文字、挤压重叠、孤立折行（如日期折成 "Thu," / "Nov 26"）。主界面头部在辅助功能字号下改为上下堆叠。方块最小高度在辅助功能字号下的放大幅度要有上限，使一屏至少能看到两个方块。
3. **未填状态要看得懂。** 计数和时长控件的未填状态不再只是一个"—"：计数显示占位文字（en `None` / zh-Hans `未填`）加"＋"；时长显示占位文字加一个"Set"/"设置"按钮。数字输入框的占位符为 `e.g. 37.5 °C` 形式（数值取该字段小数位数下的示例，单位随后），不再只有单位。
4. **单复数与格式。** 所有带数量的英文字符串有正确的单复数（`1 day ago / 3 days ago`、`1 entry / 4 entries`、`Today ×2`）；时长在摘要与控件中用同一种写法（en `1h 30m`，zh-Hans `1小时30分`）；日期用系统的本地化格式模板而非手写格式串。
5. **英文文案通读。** 句首大写（sentence case），按钮动词开头，无直译腔，无 "please"/"successfully"，错误信息说明发生了什么和怎么做。列出你改动的每一条及原因。
6. **小组件文字** `"%lld days since last"` 补英文单复数。

- [ ] **Step 1: 写失败的测试** `StatusTextTests.swift`

```swift
@Test func daysAgoSplitsNumberFromWords() {
    let s = StatusText(relativeDay: .daysAgo(3), todayWord: "Today", notYetWord: "Not yet") { n in n == 1 ? "day ago" : "days ago" }
    #expect(s.parts == [.number("3"), .word("days ago")])
}
@Test func todayWithCountKeepsCountAsNumber() {
    let s = StatusText(relativeDay: .today(count: 2), todayWord: "Today", notYetWord: "Not yet") { _ in "" }
    #expect(s.parts == [.word("Today"), .number("×2")])
}
@Test func todayOnceAndNeverAreWordsOnly() {
    #expect(StatusText(relativeDay: .today(count: 1), todayWord: "Today", notYetWord: "Not yet") { _ in "" }.parts == [.word("Today")])
    #expect(StatusText(relativeDay: .never, todayWord: "Today", notYetWord: "Not yet") { _ in "" }.parts == [.word("Not yet")])
}
```

- [ ] **Step 2:** 运行测试，预期失败；实现 `StatusText`；再运行，预期通过。
- [ ] **Step 3:** 在 `ProjectTile` 与详情页的"距上次"卡片中用 `StatusText` 渲染，数字用 `Theme` 的等宽字体，文字用比例字体。
- [ ] **Step 4:** 完成要求 2–6，并为时长格式、数字占位符示例各加 Core 测试。
- [ ] **Step 5:** 运行 `swift test`、构建命令、一次完整 `xcodebuild test`，全部通过。
- [ ] **Step 6:** 用 `SCREENSHOTS=1` 重新生成英文与中文、浅色与深色、默认与最大字号下各主要页面的截图到工作区 `screens/task-11/`，逐张查看，报告每一页修改前后的差异和仍存在的问题。
- [ ] **Step 7:** 提交：`feat(app): polish English layout and copy, number-only monospacing, clearer unset states`。

---

## 本计划完成后的状态

使用者可以在 iPhone 上日常使用核心记录功能。尚未包含：统计图表、导入导出、正式的 Siri 与小组件、高级功能。由于此时还没有导出功能而本机是唯一一份数据，下一份计划应优先做导入导出（设计文档阶段 4），再做基础分析（阶段 3）——这个顺序调整需在开始下一份计划前与使用者确认。
