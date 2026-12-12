# Phase 1 capability spike: findings

Scope: Siri / Shortcuts action (App Intents), interactive widget, and App Group shared storage.

Identifiers (current): app `dev.tallyapp.app`, widget `dev.tallyapp.app.widgets` (`PRODUCT_BUNDLE_IDENTIFIER_PREFIX` in `project.yml`); App Group `group.dev.tallyapp.app` (`APP_GROUP_ID`, mirrored in `Store.appGroupID`). Data from the earlier "Since" build (`dev.sinceapp.*`) moves over by export and import. The app's public name is "Tally" (zh-Hans still "多久了"); earlier it was "Since". The code name stays EventLog. Simulator rows below were recorded under the earlier name "EventLog" and the earlier `dev.eventlog.*` identifiers; the mechanisms are unchanged.
Simulator results below were observed on the iPhone 17 simulator (iOS 27.2 runtime, Xcode toolchain on the dev Mac), unsigned build.
"Verified" means it was observed; anything not observed is marked "not verified".

## Simulator (iPhone 17)

| # | Check | Result | How it was checked |
|---|-------|--------|--------------------|
| S1 | `xcodegen generate` + `xcodebuild ... build` | Verified: `** BUILD SUCCEEDED **` | Ran the build command from the plan |
| S2 | App installs, launches, shows the entry count | Verified | `simctl install/launch`; screenshot showed "Test" and "Entries: 0" |
| S3 | App and widget extension share one store (App Group) | Verified | Store file `EventLog.store` found in the simulator's `Containers/Shared/AppGroup/<id>` (group `group.dev.eventlog.app`); entitlement present in both `.xcent` files after the prefix change; widget tap changed the same store the app reads (see S7) |
| S4 | Shortcuts app lists the app's action and the Project picker lists "Test" | Verified | In the Shortcuts app searched "EventLog": action "Log Entry" appeared; its Project parameter "Choose" listed "Test" |
| S5 | Running the action logs an entry and answers with the project name | Verified | Ran it from the Shortcuts app: dialog "Logged Test"; `sqlite3` on the store showed 1 entry; app then showed "Entries: 1" |
| S6 | Intent performed against the shared store (automated) | Verified | `EventLogTests` (hosted in the app): `LogEntryIntentTests` passes 2/2 against an injected in-memory container (perform logs one entry; `ProjectQuery` finds active projects by name and skips archived) |
| S7 | Widget placed on the home screen; tapping its button logs without opening the app | Verified | Added the "Quick Log" widget via the home-screen editor; tapped "Log": store entry count went 1 to 2 while the home screen stayed up (app not opened); opening the app then showed "Entries: 2" |
| S8 | Same store location in app and widget (automated) | Verified | `Store` tests: `storeLivesInGroupContainerWhenAvailable`, `twoContainersAtTheSameURLShareData` (Core, 47/47 passing). Hosted tests do not touch the real App Group store. Note: this proves the resolution logic and cross-container sharing, not the entitlement itself (S3 covers that) |
| S9 | zh-Hans strings compile into the bundles | Verified (compiled output only) | `plutil -p` on `zh-Hans.lproj/*.strings` in app, widget and `AppShortcuts.strings` (phrase `用${applicationName}记${project}`) |
| S10 | Spoken Siri phrase ("Log Test in EventLog") recognised | Not verified | Siri voice cannot be driven in the simulator with the tools available |
| S11 | Phrase appears as a Siri shortcut in the Shortcuts app / Spotlight | Not verified | Only the action path was exercised |
| S12 | Chinese-language phrase and UI under a zh-Hans system | Not verified | Simulator was run in English |
| S13 | Widget number refreshes after a tap (`reloadAllTimelines`) | Not verified | The widget text read "0 days since last" before and after (it logs the same day), so a refresh is not distinguishable |
| S14 | Live refresh of the open app when an intent writes while the app is in the foreground | Not verified | Running the action from Shortcuts backgrounds the app, so a live update cannot be observed with the available tools; the app now shares one container with the intent (`SharedStore`), which is the precondition |
| S15 | Lock-screen (`accessoryRectangular`) widget builds | Verified (build only) | Layout added; not placed or tapped in the simulator |

Notes from the simulator:
- Two bugs found and fixed while testing: a `ModelContext` only holds its container weakly, so creating `Store.container().mainContext` and dropping the container crashes (fixed with a long-lived per-process container, `SharedStore`).
- On macOS (`swift test`) `containerURL(forSecurityApplicationGroupIdentifier:)` returns a path that cannot be created (permission error), so a default-argument `storeURL()` test is not portable; the tests inject the directory instead.

## Device (free Apple account)

Results from the owner's real iPhone (and an iPad build), signed with a free personal team.

| # | Check | Result | Notes |
|---|-------|--------|-------|
| D1 | Signing succeeds; App Group entitlement accepted under a personal team | Works | Built, installed and launched on a real iPhone; an iPad build was installed too |
| D2 | Siri with the app-name phrase (English) | Worked on the real iPhone | Only after `updateAppShortcutParameters()` registered the project parameter and parameterless phrases were added. Verified under the previous name "EventLog" and its alias; NOT yet re-verified under the new name "Since / 多久了" |
| D3 | Siri with the app-name phrase (Chinese) | Not yet re-verified under the new name | The zh-Hans phrases (`用${applicationName}记录` etc.) compile into `AppShortcuts.strings` |
| D4 | Phrase without the app name | Not available | Needs a shortcut the user creates; App Shortcuts phrases must contain the app name |
| D5 | Home-screen widget button logs directly | NOT yet verified on a device | Worked in the simulator (S7) |
| D6 | Lock-screen widget button logs directly | NOT yet verified on a device | Builds; worked in the simulator only as a build (S15) |
| D7 | Widget sees rows written by the app | NOT yet verified on a device | The app now reloads the widget timelines after every change it shows, and the widget reads through a fresh context per timeline |

## Decision

Proceed; no capability is blocked by the free account so far.
