# Tally · 多久了

[English](#english) · [中文](#中文)

## English

A one-tap event logger for iPhone and iPad. Each time something happens (a headache, a haircut, a can of cola), tap its tile. Tally shows how long it has been, and works out the statistics when you want them.

- **Fast.** One tap logs. Siri, Shortcuts and the Home Screen and Lock Screen widgets log without opening the app.
- **Gestures on a tile.** Swipe left for the project's history and statistics, swipe right to log a past day, touch and hold to drag it to another place.
- **Your own projects.** Each project can have details you define: numbers, counts, durations, ratings, yes/no, choices, tags, levels and text.
- **Statistics per project.** Intervals, trends and breakdowns. Exact times, predictions with reminders, and links between projects are off until you turn them on.
- **Your data stays yours.** No account, no network, no tracking. Export everything as CSV and JSON, with a README that people and AI tools can read; import it back, or import any CSV.
- **Backups.** Tally copies its data once a day when something changed, and before an update, an import, a restore or deleting a project. Go back to any copy in Settings › Backups.
- English and Simplified Chinese, light and dark, Dynamic Type and VoiceOver.

### Backups and exports

Backups stay on the device and are removed with the app. **Export your data now and then** to keep a copy elsewhere. Importing an export adds what is missing and never overwrites; restoring a backup replaces everything (and first backs up what you have).

### Build

Needs Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen). There is no App Store version yet.

```bash
xcodegen generate
open EventLog.xcodeproj
```

To run on your own device, change `DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER_PREFIX` and `APP_GROUP_ID` in `project.yml`, and `Store.appGroupID` to match.

| Folder | What it is |
|---|---|
| `Packages/EventLogCore` | Models, storage, statistics, import and export, backups. No UI. |
| `EventLog` | The app (SwiftUI) and its App Intents |
| `EventLogWidgets` | Home Screen and Lock Screen widgets |
| `EventLogTests`, `EventLogWidgetRenderTests`, `EventLogUITests` | App, widget and UI tests |
| `docs` | Design documents (Chinese) |

### Test

```bash
swift test --package-path Packages/EventLogCore
```

```bash
xcodebuild test -project EventLog.xcodeproj -scheme EventLog -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Changing the data model

People's records are on their phones, so a change must open every older store:

1. Only add attributes that have a default value. Never rename one without `@Attribute(originalName:)`.
2. Copy the new attribute in `StoreCopy`, the export and the import.
3. Add a store written by the last release to `Tests/EventLogCoreTests/Fixtures`, and to `SchemaTests`, which fails until the change is acknowledged there.

---

## 中文

iPhone 和 iPad 上的一键事件记录器。某件事每发生一次（头疼、理发、喝可乐），点一下方块就记好了。它会告诉你距上次多久，需要时再给出统计。

- **快。** 点一下就记录。用 Siri、快捷指令、主屏幕和锁屏小组件，不打开 App 也能记。
- **方块上的手势。** 左滑看项目的历史和统计，右滑补记过去某一天，长按拖动可以调整位置。
- **项目自己定。** 每个项目可以加自定义详情：数字、计数、时长、评分、是/否、单选、标签、等级和文字。
- **每个项目都有统计。** 间隔、趋势和分布。精确时间、预测与提醒、项目之间的关联默认关闭，需要时再打开。
- **数据归你。** 没有账号，不联网，不追踪。可以把全部数据导出为 CSV 和 JSON，附一份人和 AI 都能读懂的说明；可以再导入，也可以导入任意 CSV。
- **备份。** 内容有变化时每天自动备份一次；更新、导入、恢复和删除项目之前也会备份。在“设置 › 备份”里可以回到任意一份。
- 支持英文和简体中文、浅色和深色、动态字体和旁白。

### 备份和导出

备份只存在这台设备上，删除 App 后就没有了。**请偶尔导出一次数据**，在别处留一份。导入导出文件只补上缺少的内容，不会覆盖；恢复备份会替换全部内容（并先备份当前数据）。

### 构建

需要 Xcode 26 或更新版本，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。目前还没有上架 App Store。

```bash
xcodegen generate
open EventLog.xcodeproj
```

要装到自己的设备上，请修改 `project.yml` 里的 `DEVELOPMENT_TEAM`、`PRODUCT_BUNDLE_IDENTIFIER_PREFIX` 和 `APP_GROUP_ID`，并让 `Store.appGroupID` 与之一致。

| 目录 | 内容 |
|---|---|
| `Packages/EventLogCore` | 数据模型、存储、统计、导入导出、备份，不含界面 |
| `EventLog` | App（SwiftUI）和 App Intents |
| `EventLogWidgets` | 主屏幕和锁屏小组件 |
| `EventLogTests`、`EventLogWidgetRenderTests`、`EventLogUITests` | App、小组件和界面测试 |
| `docs` | 设计文档 |

### 测试

```bash
swift test --package-path Packages/EventLogCore
```

```bash
xcodebuild test -project EventLog.xcodeproj -scheme EventLog -destination 'platform=iOS Simulator,name=iPhone 17'
```

### 修改数据模型

用户的记录都在自己的手机上，所以改动后必须仍能打开每一个旧版本的数据库：

1. 只新增带默认值的属性。不要直接改名，改名必须写 `@Attribute(originalName:)`。
2. 在 `StoreCopy`、导出和导入里也处理新属性。
3. 把上一个发布版写出的数据库放进 `Tests/EventLogCoreTests/Fixtures`，并加到 `SchemaTests`；在那里确认之前，测试会一直失败。
