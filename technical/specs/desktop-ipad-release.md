# Spec: Desktop (Mac) and iPad Release

## Purpose & User Problem

CareKeeper is built for fast entry on the phone and the watch. Caregivers who sit at a
computer or use an iPad have no good way to use it: the iPad build is the iPhone layout
stretched out, and there is no Mac app. The desktop is where people review a day's
history, tidy up entries, and see what another caregiver logged, so a wide-screen layout
is worth having.

Priority order: **Mac first, iPad second**. iPhone and Apple Watch stay the primary
targets and must not regress.

### Where the app stands (verified in the repo)

- The iOS target already builds for iPad (`TARGETED_DEVICE_FAMILY: "1,2"` in
  `project.yml`), but nothing adapts to a wide screen. The root is a `TabView` (Carees,
  Shared) in `CareKeeper/iOS/Views/ContentView.swift`, each tab pushing screens on a stack.
  There is no `NavigationSplitView`, no size-class handling, no keyboard shortcuts, no
  context menus and no menu commands anywhere in `CareKeeper/iOS`.
- Mac Catalyst is off (`SUPPORTS_MACCATALYST: NO`).
- UIKit-bound code is about ten files: `AppDelegate`, `SceneDelegate`, `CloudSharingView`
  (`UICloudSharingController`), `ShareSheet`, `HelpView` (`WKWebView`),
  `ShareThumbnailProvider`, `UIImage` use in views and `CloudKitDataService`, and a few
  `UIApplication.shared.open` calls. All of these exist on Mac Catalyst.
- The iOS target embeds the watch app and the iOS widget as dependencies. Neither can be
  part of a Mac build.
- CI (`.github/workflows/ci.yml`) builds the `CareKeeper` scheme (iOS app and watch app)
  and runs `CareKeeperTests` on an iPhone 16 Pro simulator. Nothing runs on iPad or Mac.
- Tapping a shared-activity notification posts `OpenActivityDetail` from
  `AppDelegate.swift`, but no view observes it, so the tap does not navigate today. This
  is a bug on iPhone now, not only a gap in the new layout, so it is fixed first.

### Approach

1. **iPhone fixes first.** Make notification taps open the activity, and make caree order
   personal so any caree can be reordered without affecting other users. Both help
   today's users, and both put in place pieces the iPad and Mac layout reuses.
2. **Adaptive layout** for iPad and Mac, built once.
3. **Mac Catalyst** to ship that same build as a Mac app, under the same bundle ID
   (`com.kareemf.CareKeeper`), so it is one purchase and uses the same CloudKit container
   and the same share links.

A separate native macOS target was considered and rejected for now: it adds 3–5 weeks on
top of the layout work, needs Mac rewrites of the ten UIKit-bound files, and CloudKit
sharing would have to be rebuilt on `NSSharingService`. Revisit only if the Catalyst app
does not feel good enough, or a menu bar quick-log becomes a goal.

### Effort

| Phase | Effort | Result |
|---|---|---|
| 0. iPhone fixes | 5–7 days | Notification taps open the activity; personal caree order |
| 1. Safety net | 1–2 days | Baseline and CI coverage before any layout change |
| 2. Adaptive layout | 1–2 weeks | A real iPad app; the base for the Mac app |
| 3. Mac Catalyst | 1–2 weeks | Mac app in TestFlight, then the Mac App Store |
| 4. Desktop extras | optional | Activity table, multiple windows, drag and drop |

## Success Criteria

1. On iPhone, tapping a shared-activity notification opens that activity, whether the app
   was running, in the background, or not running. This ships on its own, ahead of the
   rest.
2. A user can reorder any caree, owned or shared, in one list. The order follows them
   across their own iPhone, iPad, Mac and Apple Watch, and no other user's list changes.
3. A Mac app ships from the existing iOS target with the same bundle ID, and reads and
   writes the same owned and shared carees as the phone.
4. On iPad and Mac the app opens in a sidebar layout: carees on the left, the selected
   caree's detail on the right, activity detail in a side panel.
5. Logging an activity on Mac needs no mouse: a shortcut opens tracking, and ⌘1–9 logs the
   matching activity type for the selected caree.
6. Sharing a caree, accepting a share, push notifications, reminders, import and export
   all work on Mac.
7. **iPhone:** apart from the Phase 0 fixes, what the user sees and can do is
   unchanged. Existing unit and UI tests pass unmodified, and before/after screenshots
   match.
8. **Watch:** the only watch source changes are applying the personal caree order and,
   for shared carees, the personal activity type order in `WatchDataProvider` (the second
   approved by the owner, 2026-12-21). Nothing else under `CareKeeper Watch App/`, `CareKeeper/watchOS/`
   or `CareKeeper Widget/` changes, and the iPhone archive still embeds the watch app and
   the iOS widget.
9. No CloudKit schema change.
10. CI builds and tests on an iPad simulator and builds the Mac Catalyst variant.

## Scope & Constraints

- **Branch on device, not on size class.** iPhone always gets the existing `ContentView`.
  iPad and Mac get the new root. A size-class check would change large iPhones in
  landscape, which report a regular width. `NavigationSplitView` already collapses to a
  stack when an iPad window is narrow, so the new root handles Split View and Slide Over
  without swapping roots (which would throw away navigation state).
- **Do not rewrite existing iPhone views.** Where a shared view must behave differently on
  a wide screen (for example, activity detail as a side panel instead of a sheet), inject
  the behaviour through the SwiftUI environment with a default that keeps today's
  behaviour. iPhone never sets the value, so its path is the code that runs today.
- **Do not change `CareKeeper/Shared/` semantics.** That folder compiles into the watch
  app. Mac-only code goes in `CareKeeper/iOS/` behind
  `#if targetEnvironment(macCatalyst)`, or in a new `CareKeeper/iOS/Mac/` folder. The
  exceptions are three **new** files, `DeepLinkRouter`, `CareeOrderService` and
  `ActivityTypeOrderService` (Phase 0; the third approved by the owner, 2026-12-21).
  They add types and change no existing one. Both must compile for watchOS, so no UIKit.
- **No CloudKit schema changes.** The watch depends on fields such as `CD_id` and
  `CD_creatorUserRecordID` exactly as they are. No new record types or fields.
- **Keep Mac build settings out of the iOS build.** Mac entitlements go in their own file,
  selected with `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`. `CareKeeper/CareKeeper.entitlements`
  is not edited.
- `project.yml` is the source of truth. Regenerate the Xcode project with XcodeGen in the
  same commit as any `project.yml` change.
- One commit per task below, per the repo's Git workflow.

## Technical Considerations

Line numbers below are as of commit `085ac18`. Re-check them before relying on one.

### Build, lint and process (read before the first commit)

- **The Xcode project is checked in, and nothing regenerates it for you in CI.** GitHub
  Actions and Xcode Cloud build `CareKeeper.xcodeproj` as committed; CI installs XcodeGen
  but never runs it. A new Swift file is invisible to every build until `xcodegen generate`
  has been run and the project change committed with it.
- **Never hand-edit `CareKeeper/Info.plist` or `CareKeeper/CareKeeper.entitlements`.**
  XcodeGen rewrites both from the `info:` and `entitlements:` blocks in `project.yml` on
  every run. Change `project.yml` instead.
- **The pre-commit hook stages more than you asked for.** With
  `git config core.hooksPath .githooks`, the hook runs `swiftformat .`, then `git add -u`
  (every modified tracked file), then SwiftLint, git-secrets and XcodeGen. Keep the working
  tree free of unrelated edits or they will ride along and break one-commit-per-task.
- **Lint is strict in CI:** `swiftformat --lint .` (max width 130) and
  `swiftlint --strict`, with `sorted_imports` opted in.
- **`CareKeeper/Shared/Config.plist` is gitignored** and the build fails without it. On a
  fresh clone, create it (see `scripts/ensure-config.sh`) before building.
- **Shared sources compile into the test bundle as well as the app.** `CareKeeperTests`
  lists `Shared/Models`, `Shared/Services` and `watchOS` as its own sources *and* does
  `@testable import CareKeeper`. A type in those folders exists twice, and the test
  bundle's copy wins. A singleton reached from a test is therefore not the app's instance.
  Tests must build their own instances.
- **UI tests are in no shared scheme.** The `CareKeeper` scheme's test action lists only
  `CareKeeperTests`, so `-only-testing CareKeeperUITests/...` fails against it. Add a
  separate scheme for UI tests in `project.yml`. Do not add the UI test target to the
  `CareKeeper` scheme: the existing UI tests are known to be flaky and that scheme feeds
  the TestFlight build.
- **Existing UI tests assume the iPhone layout.** Once iPad gets a different root, run
  them on an iPhone destination only.
- **`scripts/capture-screenshots.sh` is an interactive helper** that expects a locally
  named simulator ("17 pro w/ watch"). For a baseline, drive `xcrun simctl io <device>
  screenshot` directly on a named iPhone simulator.
- **Task bookkeeping** follows the other specs in this folder: under a task, add
  `- branch: impl/<slug>` and `- status: claimed`, commit as `Claim task: …`, do the work
  on that branch, merge with `Merge task: …`, then tick the box and set
  `status: complete` in a `Mark complete: …` commit, with a `- result:` line saying what
  was built and run. Findings outside scope go in a "Follow-up Findings" section at the
  end of this file, not into the code.

### Notification taps (iPhone, Phase 0)

Today `AppDelegate.userNotificationCenter(_:didReceive:)` (`AppDelegate.swift:109`)
extracts the activity and caree IDs and posts `OpenActivityDetail` to
`NotificationCenter`. Two things are wrong: nothing listens, and a post is lost when the
tap launches the app, because no view exists yet.

**Router**

- Add `DeepLinkRouter` in `CareKeeper/Shared/Services/`: a `@MainActor ObservableObject`
  with a published pending target (caree ID and activity ID). It **holds** the target
  until a view takes it, which covers the cold-launch case. A newer tap replaces an
  untaken one.
- This is the one permitted addition under `Shared/`. It lives there so the watch can
  reuse it later (see "Deferred: watch notification taps"). It must import only
  Foundation and Combine, because `Shared/` compiles for watchOS.
- Taking the target must be atomic: a `take()` that returns the target once and clears
  it. The app declares `UIApplicationSupportsMultipleScenes`, so on iPad several windows
  observe the same router, and only one may navigate.
- The delegate method is `async` and not main-actor isolated. Set the target on the main
  actor. Remove the `OpenActivityDetail` post; nothing else references that name.
- The notification center delegate is already assigned in `didFinishLaunching`, which is
  what makes cold-launch taps arrive. Leave that as is.

**Navigation**

- `ContentView` observes the router and sets `selectedTab = 0`.
- Convert the caree list to a path-based stack. In `CareeListView.swift`: the
  `NavigationStack` at `:111` takes a path, the row link at `:340` becomes
  `NavigationLink(value: caree.id)`, and one `.navigationDestination(for: UUID.self)` on
  `mainContent` builds `CareeDetailView(careeID:)`. A deep link then sets the path to that
  one caree, which also pops whatever was open. This is a one-link change, and it avoids
  pushing a second copy of a caree that is already showing.
  - Put the `navigationDestination` on `mainContent`, never inside the `List`.
  - The toolbar menu's link to `WatchDiagnosticsView` (`:226`) and the links inside
    `CareeDetailView` stay destination-based. That mix is supported.
  - Check that swipe-to-delete, reordering, row transitions and "View All" behave as
    before, and that the existing iPhone UI tests pass unmodified.
- Push the caree detail **immediately**; do not wait for the cache. `CareeDetailView`
  already handles a caree that is not cached yet: its `.task(id: careeID)` (`:243`) loads
  shared carees and shows "Caree not found" if the caree is gone. That is acceptable for
  a removed share.
- Present the activity only after confirming it is in the cache, using the same lookup
  `ActivityDetailView` uses (`:20`: search `myCarees + sharedCarees` for the activity).
  Its not-found state is a bare "Activity not found" label with no Done button, and its
  refresh `.task` is attached inside the found branch, so the view never recovers on its
  own. If the activity is missing, refresh once
  (`sharedRecordsService.fetchSharedCarees()` for a shared caree,
  `cloudKitService.refreshOwnedCareesFromCloudKit()` for an owned one), look again, and
  if it is still missing stay on the caree detail.
- Present it as a sheet from `CareeListView`, the same presentation a row tap uses.
  Sheets inherit the environment objects `ActivityDetailView` needs.
- **A sheet may already be open** (for example Track Activity left open before the app
  was backgrounded). SwiftUI silently drops a second sheet presented from an ancestor
  while a descendant's sheet is up. Test this case explicitly. The intended behaviour is:
  dismiss what is open, then navigate. If dismissing through UIKit leaves the child's
  `isPresented` state stale, record that under Follow-up Findings and ask before building
  anything more elaborate.

**Verification**

- Unit tests cover the router only (hold, take once, replaced by a newer tap), on
  instances the test creates.
- `xcrun simctl push <device> com.kareemf.CareKeeper payload.json` delivers a tappable
  notification. The payload needs an `aps.alert`, plus top-level string keys `activityID`
  and `careeID`, which is what `UserNotificationService.handleNotificationTap` reads.
- The IDs must belong to a caree and activity that exist in the app's cache, so this
  needs a simulator signed in to iCloud (or a device) and real IDs. That step needs a
  person. Check three states: app in the foreground, in the background, and not running.

### Adaptive root

- Add a `RootView` that `CareKeeperApp` shows instead of `ContentView`. It picks
  `ContentView` when `UIDevice.current.userInterfaceIdiom == .phone`, otherwise
  `SplitRootView`. Test for `.phone`, not for `.pad`: an optimised Mac build reports
  `.mac`. The environment objects, `.task`, alerts and `.modelContainer` chain in
  `CareKeeperApp.swift:168` stays exactly as it is, attached to `RootView`.
- `SplitRootView` is a two-column `NavigationSplitView`:
  - **Sidebar:** the same flat caree list the Carees tab shows, in the user's personal
    order, each row marked by `CareeListRowView`, plus a "Sharing" entry.
  - **Detail:** a `NavigationStack` holding `CareeDetailView(careeID:)` for the selection,
    so its existing pushes ("View All" to `ActivityListView`) keep working.
- **Do not split the sidebar into "My Carees" and "Shared with Me" sections.** The
  personal order (Phase 0) lets a user interleave owned and shared carees, which sections
  cannot show. `CareeListView` also deletes and reorders by index into the flat array
  (`careeToDelete` offsets at `:25`, `deleteCarees` at `:402`, `moveCarees` at `:457`),
  and per-section offsets would hit the wrong caree.
- `CareeListView` (722 lines) owns add, delete with progress, reorder, export, import and
  help. Make a mechanical split: keep `CareeListView` as the `NavigationStack` wrapper and
  move its body into a content view that takes an optional selection binding. With no
  binding it renders its links exactly as it does after Phase 0.
- **Give the detail column `.id(selectedCareeID)`.** `CareeDetailView` re-resolves its
  caree through `.task(id: careeID)`, but its sheet flags, pending-delete items, export
  item and sync flags are plain `@State` (`:20`–`:54`) and would carry over from the
  previous caree. On iPhone every push builds a fresh view, so this never shows there.
- **Clear the selection when the selected caree disappears** (deleted, or a share left),
  or the detail column sits on "Caree not found". Do not clear it while the cache is
  still empty at launch, or a deep link's selection is wiped before its caree loads.
- The Shared tab (`SharingView`) holds more than a list: the "Your Display Name" field and
  per-share details. The sidebar's "Sharing" entry shows that content in the detail
  column, through the same wrapper/content split.
- **Five views wrap themselves in the deprecated `NavigationView`:** `SharingView:37`,
  `TrackActivityView:36`, `ActivityDetailView:52`, `ActivityTypeEditView:38`,
  `CareeEditView:34`. On a wide iPad screen `NavigationView` defaults to a column layout,
  so the Shared tab probably already renders as an unintended split view on iPad today.
  Record what it does in the Phase 1 baseline. Where one misrenders, add
  `.navigationViewStyle(.stack)`, which changes nothing on iPhone, in preference to
  migrating the view to `NavigationStack`.
- **Activity detail as a side panel.** `ActivityRowView` owns its own sheet
  (`ActivityRowView.swift:64`) and is used by both `CareeDetailView` and
  `ActivityListView`. Add an environment value (an optional "select activity" action,
  default `nil`). When it is `nil` the row presents the sheet as today. `SplitRootView`
  sets it and shows the selected activity with `.inspector`.
  - Give the inspector content `.id(activityID)`: `ActivityDetailView` seeds its edit
    fields in `.onAppear` (`:122`), which does not re-run when only the ID changes.
  - `ActivityDetailView` closes itself with `dismiss()` in two places: Done (`:70`) and
    after a delete (`:546`). In an inspector both must clear the selection instead. Add
    an optional close callback whose default keeps `dismiss()`.
- **Sheets on wide screens.** `TrackActivityView`, `CareeEditView` and
  `ActivityTypeEditView` are forms presented as sheets. Check them at iPad and Mac sizes
  and apply `.presentationSizing(.form)` where they stretch.
- **Notification taps.** `SplitRootView` takes the same `DeepLinkRouter` target as the
  iPhone path and selects the caree and the activity, with the same activity-in-cache
  check.

### Input

- **Context menus** mirror the swipe actions and are added alongside them, never in their
  place. The sites are `CareeDetailView.swift:97` (activity), `:116` (activity type) and
  `SharingView.swift:111`. The caree list uses `.onDelete`, so its context menu calls the
  same confirmation path.
- **Pull to refresh does not exist with a pointer.** Every `.refreshable` needs a keyboard
  or toolbar equivalent on wide screens that calls the same function
  (`refreshAllCarees`, `refreshCareeData`).
- **Keyboard shortcuts:** ⌘N log an activity for the selected caree, ⌘1–9 quick-log the
  activity type at that position, ⌘R refresh, ⌘⌫ delete the selection (with the existing
  confirmation). Use ⌘⌫, not a bare Delete key, which would steal the key from text
  fields.
  - Attach shortcuts inside `SplitRootView`, not to views iPhone shares, or an iPhone
    with a hardware keyboard gains them too.
  - **⌘N collides on Mac.** Because the app supports multiple windows, Catalyst adds
    File > New Window on ⌘N. Replace that command group (`CommandGroup(replacing:
    .newItem)`) until multiple windows are a deliberate feature (Phase 4).
- **Quick-log must not bypass the save path** in `TrackActivityView.saveActivity`
  (`:248`). That path prompts for a display name the first time someone logs on a shared
  caree, calls `cloudKitService.createActivity`, and reloads widget timelines. Quick-log
  saves directly only when the type has no quantity **and** no display-name prompt is
  due. Otherwise it opens `TrackActivityView` with the type preselected.
  - `TrackActivityView` cannot preselect a type today: its only input is `caree`, and
    `selectedActivityType` is private state. Add an optional initial type, default `nil`.
- **Menu bar** (`.commands`, Mac only): File > New Caree, Log Activity, Import, Export;
  View > Refresh; Help opens the existing `HelpView`.

### Mac Catalyst

- `project.yml`, iOS target: set `SUPPORTS_MACCATALYST: YES`, and add `platformFilter: iOS`
  to the watch app and iOS widget dependencies so the Mac build skips them.
  `LSRequiresIPhoneOS` can stay.
- **Set `DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER: NO`.** Without it Xcode gives the
  Mac build the ID `maccatalyst.com.kareemf.CareKeeper`, which breaks the same-bundle-ID
  requirement and with it universal purchase and the push topic.
- **Add `LSApplicationCategoryType`** through `project.yml`. The Mac App Store rejects an
  upload without it.
- **Mac entitlements** go in a hand-written file outside the target's source paths, for
  example `CareKeeper/CareKeeper-Mac.entitlements`, selected with
  `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`. It needs: app sandbox, outgoing network (CloudKit
  and the Help web view), location, calendars (EventKit reminders), user-selected file
  read/write (import and export), the iCloud container and services, and
  `com.apple.developer.aps-environment` (the Mac key for push; iOS uses
  `aps-environment`).
- **Do not use the app group for the SwiftData stores on Mac.** On macOS,
  `containerURL(forSecurityApplicationGroupIdentifier:)` returns a URL even when the app
  is not entitled to the group, so the `nil` check in `resolvedGroupContainer()`
  (`CareKeeperApp.swift:141`) cannot protect a Mac build. A bad group would surface as
  `fatalError("Cannot create ModelContainer")` at launch. Return `nil` from that function
  under `#if targetEnvironment(macCatalyst)`. Nothing on Mac shares the store: there is
  no watch, and the widget is excluded. `UserNotificationPreferences` already falls back
  to standard defaults.
- **Expected trouble: system controllers embedded in sheets.** Export uses `ShareSheet`
  (a `UIActivityViewController` used as sheet content, at `CareeDetailView.swift:220` and
  in `BackupRestoreSheets`), and sharing uses `CloudSharingView` (a
  `UICloudSharingController` used the same way, `CareeShareButton.swift:61`). Embedding
  works on iPhone. On Mac both are popover-style system panels and may come up empty.
  Check these two first in the first Catalyst build. If they fail on Mac: export moves to
  `.fileExporter`, and the sharing controller is presented from the root view controller
  with a popover source. Keep the iPhone presentation as it is.
- **Mac idiom.** Start with "Optimize Interface for Mac", which is
  `TARGETED_DEVICE_FAMILY: "1,2,6"`. Fall back to "Scaled to Match iPad" if the layout
  fixes cost more than a few days.
- **Location needs no change.** "Include Location" in `TrackActivityView` is already off
  by default and opt-in per activity. Just confirm the permission prompt works on Mac.
- **Window.** Set a minimum window size that keeps the sidebar and detail usable.
- **CI.** Add a build-only job with
  `-destination 'platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO`.
  - Give it its own scheme that builds only the iOS target. The `CareKeeper` scheme
    builds the watch app as an explicit target.
  - The job must run `./scripts/ensure-config.sh` first. The prebuild step that creates
    `Config.plist` is attached to the watch target, which a Mac build skips.
- **Xcode Cloud.** TestFlight builds come from Xcode Cloud. The workflow needs a macOS
  archive action, and the app record in App Store Connect needs the macOS platform added.
  The Mac version can then be released on its own schedule. Both steps need a person.

### Not yet verified (needs a Mac; none was available when this spec was written)

Each of these is believed true but must be confirmed in the first Catalyst build:

- `UICloudSharingController` presents and saves a share correctly under Catalyst (see
  "Expected trouble" above).
- `SceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` fires when a share link
  is opened on Mac.
- EventKit reminder access works inside the sandbox with the calendars entitlement.
- `UIApplication.openSettingsURLString` does something useful on Mac. If not, replace the
  call sites' Mac behaviour with a message naming System Settings
  (`UserNotificationService.swift:88`, `ReminderPermissionError.swift:51`).
- MetricKit and the mach calls in `MemoryMonitor` compile and behave under Catalyst.
- Whether "Designed for iPad" availability on Apple Silicon Macs is currently on in App
  Store Connect. If so, it must be switched off when the Catalyst version goes live.
- Mixing a path-based caree list with destination-based links deeper in the stack pops
  cleanly when the path is replaced (Phase 0).
  - **Answered (iPhone 16 Pro simulator, seeded cache):** yes. With Alpha > View All
    (Activities, a destination-based push) open, a notification tap for Charlie replaced
    the stack: Charlie's detail with the Meds sheet, Alpha and Activities gone, and Back
    from Charlie returned to the Carees list.

### Existing reorder bugs (iPhone today)

**Confirmed: a cancelled save is reported as a failure.** The owner hit this on iPhone
(2026-12-21): after reordering carees, an alert read "Failed to save changes: Failed to
update caree order. Operation … was cancelled". What they did to trigger it was not
recorded. The cause below is read from the code and matches the message; it has not been
reproduced under a debugger.

- `moveCarees` cancels the in-flight save on every new drag (`CareeListView.swift:484`),
  and the list cancels it when it disappears (`:161`), which includes pushing into a
  caree.
- `persistReorderedCarees` (`:565`) checks `Task.isCancelled` only *between* saves. A
  cancel that lands *during* `cloudKitService.updateCaree` makes the CloudKit call throw
  a cancellation error, which falls into the `catch` and is shown to the user.
- `CloudKitDataService.updateCaree` (`:238`) also sets `syncStatus = .failed` on any
  error, so the sync indicator goes red for a deliberate cancel.

It is more than a wrong alert:

- **Updates can be lost.** `moveCarees` writes the new `listOrder` into the local models
  straight away, then sends only the carees whose order differs from the local value. A
  second drag therefore computes its changes against values the cancelled first drag
  already wrote locally, and a caree changed only by the first drag is never sent.
- **Leaving the list abandons the save.** Tapping into a caree right after a drag cancels
  it, with some carees saved and others not.

Direction for the fix:

- **Carees:** the personal order below removes this save path. Reordering carees no
  longer writes one record per caree, so there is nothing to cancel half-way. Delete
  `persistReorderedCarees` and the caree `reorderTask` once the personal order is in.
- **Activity types** keep their per-record saves and have the same false alert
  (`CareeDetailView.swift:398`, `:445`, and the cancel on disappear at `:325`). They
  already resend every type on each save, so no change is lost. Fix the rest there:
  - Do not surface cancellation as an error, in the view or in `syncStatus`. Cover both
    `CancellationError` and CloudKit's operation-cancelled error.
  - Let a save that is in flight finish when the view disappears; cancel only when a
    newer drag replaces it.

**Confirmed: dragging a shared caree row misbehaves.** The owner's alert above came from
dragging a **shared** caree. The intent in the code is that only owned carees reorder
(shared ones keep their owner's order), but nothing enforces it:

- `moveCarees` (`:457`) takes drag offsets that index the combined list (owned, then
  shared) and applies them to `cacheService.myCarees` alone. A shared row's offset is
  past the end of the owned array, and so is the drop position when an owned row is
  dropped below a shared one.
- It did not crash for the owner. For the alert to appear a save must have started, which
  means the out-of-range move changed the owned order. Exactly how the owned carees were
  rearranged was not recorded. The row then snaps back, because shared carees are always
  re-appended after owned ones, which invites a second drag, and a second drag is what
  cancels the first save.

The fix is not to block the drag. The owner's requirement is that order is personal: a
user can reorder **any** caree, owned or shared, and nobody else is affected. See
"Personal caree order" below.

### Personal caree order (iPhone, Phase 0)

**Requirement.** Each user orders the whole caree list, owned and shared together, as
they like. The order follows them across their own devices. It is never visible to, and
never changes anything for, another user.

**Why today's design cannot do this.** Order lives in `CD_listOrder` on the caree record
itself. For a shared caree that record belongs to its owner and is seen by every
participant, so it can only ever hold the owner's order. That is why the code tried to
limit reordering to owned carees, and why the list is always owned-then-shared.

**Storage: no schema change.** A per-user settings record already exists:
`CaregiverDisplayNameService` keeps the display name in the user's **private** database
as record `CD_UserSettings/displayName`, with the value in the string field `CD_value`.
Store the order the same way, as record `CD_UserSettings/careeOrder`, with `CD_value`
holding a JSON array of caree UUID strings. Same record type, same field, a different
record name. Private database records are not shared, so other users cannot see it.

- Add a `CareeOrderService` in `CareKeeper/Shared/Services/`, next to
  `CaregiverDisplayNameService` and modelled on it: a local copy in `UserDefaults` for
  instant launch, and the CloudKit record for the user's other devices. It sits in
  `Shared/` because the watch reads it too.
- Read the record at launch and on every caree refresh, so a reorder made on another
  device shows up. Write on change. Last writer wins; a personal order needs nothing
  more elaborate. Do not let a stale local copy overwrite CloudKit at launch
  (`CaregiverDisplayNameService` guards against exactly this with `isSuppressingSync`).
- Writing replaces per-caree saves with one small record, so there is no multi-step save
  for a later drag to cancel half-way.
- **Stop writing `CD_listOrder` when carees are reordered.** With the watch reading the
  personal order, nothing needs it, and writing it is exactly how one user's reorder
  reaches others. `moveCarees` no longer touches `caree.listOrder`. The field stays on
  the record as the default order for carees a user has not placed.

**Ordering rule.** Put this in pure functions with unit tests; none of it needs a view.

- Displayed order = the IDs in the personal order that are currently loaded, in that
  order, followed by any loaded caree **not** in the personal order, in today's default
  order (owned by `listOrder`, then shared by `listOrder`).
- A user who has never reordered therefore sees exactly today's list.
- A new caree appears at the end until the user moves it.
- **Never drop an ID just because its caree is not loaded.** Shared carees load after
  owned ones at launch. If a move saved only the visible IDs, a reorder made during that
  window would erase every shared caree's position. On a move, keep each unloaded ID
  anchored after the loaded ID that preceded it. Remove an ID only when the user deletes
  that caree or leaves that share.
- `moveCarees` then works on the displayed `allCarees` array directly. Its offsets finally
  index the array they are applied to, which removes the out-of-range bug. Update
  `updateAllCarees` (`:363`), which rebuilds the list as owned-then-shared, to apply the
  same rule.
- Deleting by offset (`deleteCarees`, `:402`) already resolves offsets against
  `allCarees`, so it keeps working.

**The watch.** The watch reads the personal order and never writes it; it has no reorder
UI and gains none.

- One place changes: `WatchDataProvider.loadCarees` (`WatchDataProvider.swift:103`).
  After the fetched carees are merged and before `carees = mergedCarees` (`:166`), apply
  the same ordering function the phone uses. Order them before `cacheService.saveCarees`
  as well, so a cold start from the cache already shows the personal order.
- `SelectiveCloudKitService.fetchAllCarees` returns owned carees sorted by `CD_listOrder`
  followed by shared ones. That is the default order the function falls back to, so the
  service itself does not change.
- Fetch the order record where the display name is already fetched, at the end of the
  same method (`:177`). Use the local copy first; if the fetch fails or the watch is
  offline, keep the last known order.
- The ordering function must return every caree it is given. A caree missing from the
  personal order is placed after the ordered ones, never dropped. Test this directly: a
  bug here would hide carees on the watch.
- `WatchDataProvider` takes its collaborators through its initialiser (`:54`). Inject
  the order source the same way, with a default, so `WatchDataProviderTests` can supply a
  fixed order without CloudKit.
- No other watch file changes. The watch views already render `dataProvider.carees` in
  the order given.

**Known limits, accepted.**

- A device still running an older version of the app keeps sorting by `CD_listOrder`,
  which no longer changes.
- Export files carry `listOrder`, not the personal order, so a restored backup comes
  back in default order.

**Checks that need a person.** Two devices on one iCloud account (a reorder on one
appears on the other), a paired watch (it shows the same order after a refresh), and a
second account sharing a caree (its list does not change).
Also confirm in the CloudKit Dashboard that `CD_UserSettings` with a string `CD_value` is
deployed to Production; it should be, since display names shipped with it.

### Regression safety

- The Phase 0 work (notification taps, reorder saving, personal caree order) is the only
  intended iPhone behaviour change. It lands before the baseline so that the baseline
  includes it.
- Phase 1 lands before any layout work: baseline screenshots, an iPad CI run, and a UI
  test that pins the iPhone root (tab bar with Carees and Shared).
- Every task that touches a file iPhone uses must leave the iPhone code path identical, by
  default argument or default environment value.
- The watch change is confined to one method and reuses the ordering function the phone
  uses, which is unit tested. The watch cannot be exercised in CI, so a paired-watch
  check is a **(person)** task before Phase 0 is called done.
- After the `project.yml` change, confirm the iPhone archive still contains
  `Watch/CareKeeper Watch App.app` and the widget in `PlugIns/`.
- CloudKit sharing, push and reminders cannot be tested in a simulator. Phase 3 ends with a
  device checklist on a real Mac and a second iCloud account.

## Tasks

Tasks marked **(person)** need a human: a real device, a signed-in iCloud account, or
App Store Connect. An agent prepares what it can, then stops and asks. It never ticks
these on its own.

### Phase 0: iPhone fixes

- [x] Add `DeepLinkRouter` in `Shared/Services` with a held target and an atomic `take()`,
      with unit tests; have `AppDelegate` set it and remove the `OpenActivityDetail` post
  - branch: `impl/deep-link-router`
  - status: `complete`
  - result: Added DeepLinkRouter (Shared/Services) and DeepLinkTarget; AppDelegate owns
    the router and opens the target on the main actor; OpenActivityDetail post removed. 7
    new DeepLinkRouterTests (hold, take once, newer tap replaces, publish behavior). Built
    the CareKeeper scheme (router compiles into iOS, watch and test targets); 137/137
    CareKeeperTests pass on iPhone 16 Pro simulator; swiftformat and swiftlint --strict
    clean. Nothing navigates yet; that is the next two tasks.
- [x] Convert the caree list to a path-based stack with no behaviour change
  - branch: `impl/path-based-caree-list`
  - status: `complete`
  - result: NavigationStack(path:) with NavigationLink(value: caree.id) and one
    navigationDestination(for: UUID.self) on mainContent; Watch Diagnostics and
    CareeDetailView links stay destination-based. 137/137 CareKeeperTests pass; lint
    clean. On an iPhone 16 Pro simulator with a seeded cache (2 owned carees, 1 shared), a
    scripted walk (push and pop two carees, View All to Activities and back,
    swipe-to-delete reveal without deleting, Watch Diagnostics from the menu) gave
    identical results and pixel-identical screens before and after the change. Existing UI
    tests: same 2 pass / 24 fail before and after (see Follow-up Findings). Reordering was
    not exercised here; it is rebuilt in the personal-order tasks.
- [x] Navigate on a tap: Carees tab, caree detail, then the activity sheet once the
      activity is confirmed in the cache; handle a missing activity and an open sheet
  - branch: `impl/deep-link-navigation`
  - status: `complete`
  - result: ContentView selects the Carees tab; CareeListView takes the target once the
    cache exists, dismisses anything presented (new PresentedSheetDismisser), sets the
    path to the caree, and presents ActivityDetailView only once the new
    DeepLinkActivityResolver confirms the activity is cached (one shared/owned refresh,
    then stay on the caree). 8 new unit tests (6 resolver, 2 router); 145/145
    CareKeeperTests pass; lint clean. On an iPhone 16 Pro simulator with a seeded cache,
    xcrun simctl push and a scripted banner tap passed all five cases: foreground;
    background with Track Activity open on the same caree; background with Add Caree open;
    not running (cold launch); activity missing (stays on caree detail). Sheets dismissed
    this way re-open normally afterwards, so no stale isPresented state was found. The
    task 2 navigation walk still matches. Not checked: real CloudKit data, a real
    shared-activity push, or a device.
- [ ] **(person)** Verify with `xcrun simctl push` on an iCloud-signed-in simulator (app
      in the foreground, in the background, not running) and on a device with a real
      shared-activity notification; record results here
  - prepared: payload template `technical/specs/desktop-ipad-release-push-payload.json`.
    Fill in a real `activityID` and `careeID` (both are in the activity's CloudKit record,
    `CD_id` and the parent caree's `CD_id`), then with the app on a signed-in simulator,
    notifications allowed (bell button on a caree's detail), run
    `xcrun simctl push <device-id> com.kareemf.CareKeeper desktop-ipad-release-push-payload.json`
    in each state: foreground (on the Carees list), background (press Home; also once
    with Track Activity open), and not running (swipe the app away). Tap the banner each
    time. Expected: Carees tab, the caree's detail, then the activity sheet. With an
    unknown `activityID`: the caree's detail, no sheet. On a device, have a second
    account log an activity on a shared caree and tap the real notification.
  - owner report, 2026-12-21 (TestFlight build 6): not yet tested.
- [x] Fix activity type reorder saving: a cancelled save is not an error, and leaving
      the screen does not abandon a save
  - branch: `impl/activity-type-reorder-save`
  - status: `complete`
  - result: New CancellationErrors.isCancellation (CancellationError,
    CKError.operationCancelled, URLError.cancelled, wrapped underlying) with 8 unit tests.
    CloudKitDataService.updateActivityType rethrows a cancellation without setting
    syncStatus to failed; CareeDetailView.persistActivityTypeOrder returns quietly on
    cancellation; the cancel on disappear is removed, so only a newer drag replaces a
    save. 153/153 CareKeeperTests pass; lint clean. Not exercised in a simulator: reaching
    the cancellation needs a working CloudKit account (without one every save fails at
    once with an account error). Owner check: on a signed-in device, drag activity types
    several times quickly, then tap Back at once; expect no alert, the sync indicator not
    red, and the final order present after a pull to refresh.
- [x] Add `CareeOrderService` in `Shared/Services`: the personal order as a list of caree
      IDs, cached locally and synced to `CD_UserSettings/careeOrder`, with the ordering
      and move rules as unit-tested pure functions
  - branch: `impl/caree-order-service`
  - status: `complete`
  - result: Added Shared/Services/CareeOrderService.swift: CareeOrdering (pure
    displayed-order, offset-move, personal-order-after-drag with unloaded IDs anchored,
    removal), a CareeOrderStore protocol with CloudKitCareeOrderStore (private database,
    CD_UserSettings/careeOrder, CD_value JSON array of UUID strings, overwrite with
    savePolicy .allKeys), and CareeOrderService (app group UserDefaults copy; launch only
    reads; 1 s coalesced, serialized saves; refresh ignores a fetch overtaken by a local
    change; failures keep the last known order). Foundation, Combine and CloudKit only;
    compiles into the iOS app, the watch app and the tests. 33 new unit tests (20
    ordering, 13 service), stable over 3 repeat runs; 186/186 CareKeeperTests pass; lint
    clean. CloudKit store not exercised against a real container (no signed-in simulator);
    covered by the person task below.
- [x] Order the iPhone caree list by the personal order and let any row be moved, owned
      or shared; stop writing `CD_listOrder` on reorder and remove the per-caree save
  - branch: `impl/personal-order-iphone`
  - status: `complete`
  - result: CareeListView orders allCarees with CareeOrdering.ordered(myCarees +
    sharedCarees, by: personal order) and observes CareeOrderService; moveCarees computes
    the new personal order from the displayed list and calls setOrder, never touching
    listOrder; persistReorderedCarees, reorderTask and the cancel on disappear are gone;
    refreshAllCarees also refreshes the order; delete and leave-share remove the ID.
    186/186 CareKeeperTests pass; lint clean. On an iPhone 16 Pro simulator with a fresh
    install and seeded cache: dragged the shared caree to the top (Charlie, Alpha, Bravo),
    dragged an owned caree below another and immediately opened a caree (Charlie, Bravo,
    Alpha), relaunched (order kept); no reorder alert; every cached listOrder unchanged;
    the order stored in app group defaults. With no personal order the task 2 navigation
    walk is pixel-identical to before. CloudKit write and cross-device sync not exercised
    (no signed-in simulator): see the person task.
- [x] Apply the personal order on the watch in `WatchDataProvider.loadCarees`, with an
      injectable order source and tests
  - branch: `impl/personal-order-watch`
  - status: `complete`
  - result: WatchDataProvider takes an optional careeOrder (default
    CareeOrderService.shared); loadCarees orders the merged carees with
    CareeOrdering.ordered before publishing and saving them to the watch cache, and after
    the display-name fetch refreshes the order and re-applies it if it changed. No other
    watch file changed. 6 new WatchDataProviderCareeOrderTests drive loadCarees through
    MockSelectiveCloudKitService (now able to return carees): order applied, none set,
    unknown IDs never drop a caree, fetched order applied, fetch failure keeps last order,
    cache saved in order; with the ordering removed, 4 of them fail. 192/192
    CareKeeperTests pass; the watch app target builds; lint clean. Not run on a watch
    simulator: without iCloud, loadCarees fails before ordering and the watch shows its
    cache as stored, so a simulator could not exercise this path. Paired-watch check is
    the person task below.
- [ ] **(person)** Verify personal order: two devices on one account, a paired watch, a
      second account sharing a caree, and the `CD_UserSettings` schema in Production
  - prepared: checklist. Install this build on two devices signed in to the same iCloud
    account (A1, A2), with the watch paired to A1, and a third device on a second
    account (B) that shares a caree with A.
    1. On A1, drag a shared caree above an owned one, and drag two owned carees. No alert
       appears and the sync indicator does not turn red.
    2. On A2, pull to refresh the Carees list: it shows A1's order.
    3. On the watch, pull to refresh the caree list: same order. Force-quit and reopen the
       watch app: the order is still there before the network load finishes.
    4. On B, the shared caree's position and B's whole list are unchanged.
    5. On A1, reorder, then open a caree immediately; relaunch: the order held.
    6. Delete a caree on A1 (or leave a share): the remaining order is unchanged.
    7. CloudKit Dashboard, Production, schema: record type `CD_UserSettings` has a String
       field `CD_value`. In the private database (A's account), the zone
       `CloudKitConfig.zoneName` holds a record `CD_UserSettings/careeOrder` whose
       `CD_value` is a JSON array of caree UUIDs.
    8. Activity types (task above): on A1, drag activity types several times quickly and
       tap Back at once: no "Failed to update activity type order" alert, sync indicator
       not red, final order present after a refresh.
  - owner report, 2026-12-21 (TestFlight build 6, iPhone): carees reorder; activity types
    reorder; activities create, edit and delete, with and without custom times and
    reminders. Steps 2–7 (second device, watch, second account, Dashboard) not yet
    reported. Removing a reminder while editing failed (fixed in the reminder task below).
- [x] Fix removing a reminder while editing an activity: confirming "Remove" leaves the
      toggle on, so Save keeps the reminder (owner report, build 6; already in the App
      Store build, from 8115771)
  - branch: `impl/reminder-removal`
  - status: `complete`
  - result: Cause: the toggle's onChange treated the dialog's own "Remove" as a new user
    switch, turned the toggle back on and asked again. The toggle now uses a binding whose
    setter decides via the new ReminderToggleAction (4 unit tests); "Remove" sets the value
    directly. Reproduced and verified on the iPhone 16 Pro simulator (iOS 18.6) with a
    seeded activity carrying a reminder: before, the toggle read on after Remove and the
    dialog re-appeared; after, it reads off, the date row hides, and Cancel still keeps it
    on. 196/196 CareKeeperTests pass; lint clean. Not exercised in a simulator: Save
    (needs iCloud) and EventKit deletion. Owner check, build 7: create an activity with a
    reminder, Edit, switch Set Reminder off, Remove, Save; the reminder is gone from the
    Reminders app and the activity shows no bell.
- [x] Fix reordering activity types on a shared caree: the save calls the owned-only
      `CloudKitDataService.updateActivityType(…isShared:)`, which refuses shared records
      (Follow-up Findings; found while fixing reorder saving)
  - branch: `impl/shared-activity-type-reorder`
  - status: `complete`
  - result: Confirmed on the iPhone 16 Pro simulator (iOS 18.6, seeded shared caree with
    two types): dragging logged "updateActivityType for shared records is not supported
    here", so a participant's order was never saved. New ActivityTypeOrderSaver (5 unit
    tests) sends owned carees through the owned save (list order only, unchanged) and
    shared carees through CloudKitSharedDataService.updateActivityType. After the fix the
    shared drag reaches the shared-zone lookup (which fails on the simulator only for
    lack of an account); the owned drag and its alert are unchanged. 201/201
    CareKeeperTests pass; lint clean. Not exercised: a successful shared save (needs a
    signed-in participant). Owner check, build 7: on a device whose account was invited
    to a caree, drag that caree's activity types, pull to refresh: the order holds, and
    the owner's device shows it after a refresh. Separately, a failed shared reorder
    shows no alert (see Follow-up Findings).
  - superseded (2026-12-21): the owner chose a personal order for participants instead of
    letting them change the shared order. The shared save routing is replaced by the
    personal activity type order tasks below; its owner check no longer applies.
- [x] Add `ActivityTypeOrderService` in `Shared/Services`: a participant's personal order
      of a shared caree's activity types, cached locally and synced to
      `CD_UserSettings/activityTypeOrder/<careeID>` in the private database (one record
      per caree, last writer wins), with unit tests
  - branch: `impl/activity-type-order-service`
  - status: `complete`
  - result: New `ActivityTypeOrderService` (orders per caree, `order(for:)`,
    `setOrder(_:for:)`, `refresh(careeID:)`) and `CloudKitActivityTypeOrderStore`
    (private database, custom zone, record `CD_UserSettings/activityTypeOrder/<careeID>`,
    `CD_value` JSON array, `.allKeys` save; missing record or zone reads as none). 15 unit
    tests with a fake store, including per-caree save independence; tests were written
    first and failed before the service existed. 216/216 CareKeeperTests pass, stable over
    three runs; the watch app builds; lint clean. `CareeOrderService.swift` unchanged.
    Not exercised: the CloudKit store itself (needs iCloud; owner checklist).
  - plan (reviewed by Fable, 2026-12-21): reuse `CareeOrdering.ordered` (types missing
    from the personal order go after it, in the owner's order, like the caree list) and
    `CareeOrderService.encode/decode`; `CareeOrderService.swift` itself is not changed.
    One app-group defaults key holds every caree's order; saves are debounced and
    serialized per caree; a refresh is skipped while that caree's save is pending and
    ignored if a local change happened meanwhile. No CloudKit schema change.
- [x] iPhone: on a shared caree, show the personal order on the caree screen, the Track
      Activity picker and the activity list filter, and save a drag as the personal
      order; owned carees unchanged
  - branch: `impl/activity-type-order-iphone`
  - status: `complete`
  - result: `ActivityTypeOrderSaver` is now the drag decision (shared: `savePersonal`, no
    `listOrder` change, nothing for CloudKit; owned: today's owned save) and
    `ActivityTypeDisplayOrder` the display rule (owned carees return
    `sortedActivityTypes` as is); 12 unit tests, written first. `CareeDetailView` (list
    and drag on the same list), `TrackActivityView` and `ActivityListView` (filter) show
    the personal order; it refreshes when a shared caree opens and on pull to refresh.
    223/223 CareKeeperTests pass; lint clean. Simulator (iPhone 16 Pro, iOS 18.6, seeded
    shared caree Charlie with Meds, Bath): dragging Bath up gave no alert, held through
    pull to refresh and a relaunch, and the Track Activity picker and filter menu showed
    Bath, Meds; the shared types' `listOrder` in the cache store stayed Meds 0, Bath 1;
    the personal order was in the app group defaults and its CloudKit save was attempted
    (failed only for lack of an account). Owned caree: a drag still saves to the owned
    records (same "Failed to update activity type order" alert without an account), and
    all nine baseline screens are pixel-identical before and after. Not exercised: the
    CloudKit round trip (owner checklist).
  - plan: display goes through a helper gated on `caree.isShared` (owned carees return
    `sortedActivityTypes` untouched); `ActivityTypeOrderSaver` becomes the drag decision
    (shared: personal order, no CloudKit write, no `listOrder` change; owned: today's
    owned save), unit tested; the drag indexes the same list the screen shows; the
    personal order refreshes when the caree opens and on pull to refresh.
- [x] Watch: apply the personal activity type order for shared carees in
      `WatchDataProvider` (launch preload, cache load, network load), read only
  - branch: `impl/activity-type-order-watch`
  - status: `complete`
  - result: `WatchDataProvider` takes `activityTypeOrder` (default `.shared`) and orders a
    shared caree's types at the launch preload, the cache load and the network load; the
    cache keeps the owner's order. After a network load it refreshes the personal order
    and reapplies unless the load was cancelled or the caree's types were cleared. 9 unit
    tests (5 failed before the change: the ones expecting the order applied), including
    owned carees never reading the store, the throttled reload, a refresh finishing after
    `clearUnusedCache`, the cache staying in owner order and the launch preload; the
    store fails any save. 232/232 CareKeeperTests pass, stable over three runs; the watch
    app builds; lint clean. Not exercised on a watch (no paired simulator with iCloud).
  - plan: service injected like `careeOrder`; the cache keeps the owner's order; after a
    network load, refresh the personal order and reapply unless the load was cancelled
    or the caree's types were cleared; owned carees never touch the store.
- [ ] **(person)** Verify the personal activity type order: two accounts sharing a caree,
      the participant's second device and watch
  - prepared: checklist. Owner account A on one device; participant account B on two
    devices (B1, B2) with the watch paired to B1; a caree of A's shared with B, with at
    least three activity types.
    1. On B1, open the shared caree and drag its activity types into a new order. No alert
       appears and the sync indicator does not turn red.
    2. On B1, pull to refresh, then force-quit and reopen: the order held. Track Activity
       and the activity list filter (View All, filter menu) show the same order.
    3. On A, pull to refresh the caree: A's order is unchanged.
    4. On B2, open the caree (or pull to refresh): it shows B1's order.
    5. On the watch, open the caree: same order as B1 (pull to refresh the caree list
       first if it was open).
    6. On A, add an activity type: on B1 after a refresh it appears after B's arranged
       types; B's order is otherwise unchanged.
    7. On B1, edit one of the shared caree's activity types (rename it), then on A refresh:
       A's order is still unchanged.
    8. On A, drag A's own activity types on that caree: A's order changes as before; B1
       keeps B's personal order.
    9. CloudKit Dashboard, Production, B's private database: zone
       `CloudKitConfig.zoneName` holds `CD_UserSettings/activityTypeOrder/<careeID>` with a
       `CD_value` JSON array of activity type UUIDs (schema check is step 7 of the
       personal caree order checklist).

### Phase 1: Safety net

- [ ] **(person)** Capture baseline iPhone screenshots, and record how the current build
      behaves on iPad, including the Shared tab's `NavigationView`
- [ ] Add an iPad simulator run of `CareKeeperTests` to CI
- [ ] Add a UI test scheme and a UI test pinning the iPhone root: tab bar with Carees and
      Shared

### Phase 2: Adaptive layout (iPad)

- [ ] Split `CareeListView` into a `NavigationStack` wrapper and a content view with an
      optional selection binding (no behaviour change)
- [ ] Add `RootView` and `SplitRootView`: flat caree sidebar, `CareeDetailView` in the
      detail column with `.id`; iPhone keeps `ContentView`
- [ ] Bring the sidebar to parity with the Carees tab: add, delete with progress, reorder,
      export, import, help; clear the selection when its caree disappears
- [ ] Add the "Sharing" sidebar entry showing `SharingView` content in the detail column
- [ ] Show activity detail in an inspector on wide screens via an environment value and a
      close callback; sheet and `dismiss()` remain the defaults
- [ ] Size form sheets for wide screens (`TrackActivityView`, `CareeEditView`,
      `ActivityTypeEditView`)
- [ ] Add context menus mirroring the existing swipe actions
- [ ] Add an optional initial activity type to `TrackActivityView` (default `nil`)
- [ ] Add keyboard shortcuts in `SplitRootView`: ⌘N, ⌘1–9 quick-log, ⌘R, ⌘⌫
- [ ] Take the `DeepLinkRouter` target in `SplitRootView` by selecting the caree and
      activity
- [ ] Add iPad UI tests: sidebar layout appears, selecting a caree shows its detail,
      narrow window collapses to a stack
- [ ] **(person)** Compare iPhone screenshots against the Phase 1 baseline

### Phase 3: Mac Catalyst

- [ ] Enable Mac Catalyst in `project.yml`: platform filters on the watch app and widget,
      underived bundle ID, app category; confirm the iPhone archive still embeds both
- [ ] Add the Mac entitlements file, selected only for Mac builds
- [ ] Skip the app group for the SwiftData stores on Mac
- [ ] Fix Mac compile and runtime issues behind `#if targetEnvironment(macCatalyst)`
      (export, sharing presentation, Settings links, any unavailable API)
- [ ] Add a Mac scheme and the Mac Catalyst build job to CI
- [ ] Add menu bar commands: New Caree, Log Activity (replacing New Window), Import,
      Export, Refresh, Help
- [ ] Set the Mac idiom and minimum window size
- [ ] **(person)** Work through the "Not yet verified" list on a real Mac and record the
      results here
- [ ] **(person)** Device checklist on Mac with a second iCloud account: share, accept
      share, push, reminders, import, export
- [ ] **(person)** Add the macOS archive to Xcode Cloud and the macOS platform in App
      Store Connect; ship to TestFlight
- [ ] Update README, the docs site, and `CLAUDE.md`; add an ADR for the Catalyst decision

### Phase 4: Desktop extras (after the first Mac release)

- [ ] Sortable activity table on wide screens: date, type, quantity, notes, logged by,
      with multi-select delete
- [ ] Open a caree in its own window (the app already declares
      `UIApplicationSupportsMultipleScenes`), and restore File > New Window
- [ ] Drag and drop a photo onto the caree edit screen
- [ ] Move "Your Display Name" into a Settings window on Mac

## Deferred: watch notification taps

Deferred by decision, not forgotten. The watch needs more than the iPhone did:

- The watch app has no notification handling at all: `CareKeeperWatchApp.swift` has no
  app delegate and nothing is assigned as the notification center delegate.
- Its notifications come from two places: shared-activity notifications mirrored from the
  phone, and reminders the watch schedules itself. The watch branch of `ReminderScheduler`
  builds reminders with a title and body only, so they carry no IDs to link from.
- Watch views take snapshots, not IDs, and activities load on demand (24-hour window, 100
  per caree). A tap must first resolve the IDs through `WatchDataProvider`, and stop at
  the caree when the activity is outside the window.
- Whether watchOS hands a tap on a phone-originated notification to the watch app with
  its `userInfo` intact is unverified, and needs a paired phone and watch to test.

`DeepLinkRouter` sits in `Shared/Services` so that this work can reuse it. Estimated at
2–4 days when it is picked up, in its own spec.

## Out of Scope

- A native macOS (AppKit) target, and a menu bar quick-log, which needs one.
- Charts, summaries and other analytics. `CLAUDE.md` lists advanced analytics as out of
  scope for the project; a larger screen does not change that.
- Changing any other iPhone behaviour, or any watch behaviour beyond the caree order.
- Widgets on Mac. The iOS widget is excluded from the Mac build in the first release.
- CloudKit schema changes, and anything that needs one. The personal order reuses an
  existing record type and field.
- Reordering carees from the watch. The watch shows the personal order; it does not
  edit it.
- Replacing the share-acceptance flow, or how sharing is presented on iPhone.
- Migrating views from `NavigationView` to `NavigationStack` beyond what a task requires.
- Raising the deployment target, the Swift language mode, or adopting Swift 6.

## Follow-up Findings

Found while implementing; outside the task in hand, so recorded here rather than fixed.

- **Lint had drifted before this work started (fixed as a baseline commit).** With
  Homebrew's swiftformat 0.64.8 and swiftlint 0.65.1, 45 files failed `swiftformat --lint`
  and `swiftlint --strict` reported 14 errors, and the GitHub Actions CI workflow shows no
  recorded runs, so nothing was catching it. With the owner's approval, commit
  "Bring lint and generated project to a clean baseline" reformatted the repo (watch,
  widget and `Shared/` included; whitespace and syntax only, verified by build and tests)
  before Phase 0. One swiftformat rule (`conditionalAssignment`) breaks `#Predicate`
  macros; it is disabled for that one block in `ActivityListPaginationTests`. Worth
  checking why CI has not run, and pinning tool versions so new rules do not land unseen.
- **Existing UI tests need an iCloud account.** On a simulator with no iCloud account, 24
  of the 26 tests in `CareKeeperUITests` fail (only `testAddCareeWithEmptyName` and
  `testCancelAddCaree` pass), on the code before and after Phase 0 alike: they create
  carees, which goes straight to CloudKit. "Existing UI tests pass unmodified" (Success
  Criterion 7) can therefore only be checked on a signed-in simulator, or once the tests
  get seeded data. The Phase 1 UI-test task should account for this.
- **Simulator checks used a seeded cache.** Because CloudKit is unavailable on an
  unsigned simulator, the Phase 0 simulator checks seed `LocalCacheService`'s
  `Cache.store` in the app group with fixed fixture data (a throwaway test writes it; not
  committed). With no account the app shows a "This request requires an authenticated
  account" alert at launch, which the checks dismiss.
- **Fixed in Phase 0: activity types on a shared caree could not be reordered.** See the
  Phase 0 personal activity type order tasks (participants now reorder a personal copy).
- **A participant editing an activity type writes their local `listOrder` to the shared
  record** (`CloudKitSharedDataService.updateActivityType` sets `CD_listOrder`). With the
  personal order a participant's local `listOrder` is never changed, but a stale local
  value can still overwrite an owner's concurrent reorder. Pre-existing; not changed.
- **A failed reorder on a shared caree shows no alert (moot for reorders since the
  personal order: a shared drag no longer saves to CloudKit from the view).**
  `persistActivityTypeOrder` reaches
  its error branch (the log shows the refresh that follows) and sets `error`, but no
  alert appears for a shared caree; the same failure on an owned caree shows "Failed to
  update activity type order". Setting the alert after the refresh instead (the refresh
  swaps in a loading view for shared carees) did not help and replaced the owned
  message with the refresh's error, so it was reverted. Only seen when a save fails;
  cause not found. Reproducible on a simulator without iCloud with a seeded shared caree.
