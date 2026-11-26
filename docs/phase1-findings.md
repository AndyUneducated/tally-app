# Phase 1 capability spike: findings

Scope: Siri / Shortcuts action (App Intents), interactive widget, and App Group shared storage.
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

## Device (free Apple account): pending

First device attempt (owner): signing, App Group entitlement and install succeeded; Siri did NOT work. Code review found three defects, fixed in a follow-up (not yet re-tested on device):
- `updateAppShortcutParameters()` was never called, so Siri had no registered `project` values for the parameterized phrase. Now called at app launch after seeding (later tasks must call it whenever the project list changes).
- Only one phrase existed and it required the parameter. Added parameterless phrases ("Log in ...", "Log an entry in ...", zh-Hans "用...记录", "用...记一笔"); the `project` parameter now prompts ("Which project?" / "记哪个项目？") when missing.
- "EventLog" is hard to recognise as a spoken word. Added `INAlternativeAppNames` ("Event Log"; temporary Chinese alias "留痕" with hint "liu hen"; final app name undecided).
- The seed now ensures two projects, "Test" and "头疼", and the spike screen lists each with its entry count.
Simulator re-checks after this change: build and compiled outputs only (Info.plist alias entries, zh-Hans phrases); Siri behaviour itself is not verified.

To be filled in by the owner together with the controller. Leave blank until run.

| # | Check | Result | Error text / notes |
|---|-------|--------|--------------------|
| D1 | Signing succeeds; App Group entitlement accepted under a personal team | | |
| D2 | Siri recognises "Log Test in EventLog" (English system) | | |
| D3 | Siri recognises "用 EventLog 记 Test" (Chinese system) | | |
| D4 | Phrase without the app name works (expected: not available) | | |
| D5 | Home-screen widget button logs directly | | |
| D6 | Lock-screen widget button logs directly (widget now declares `accessoryRectangular`) | | |

## Decision

Pending the device results.
