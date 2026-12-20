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

1. **Fix notification taps on iPhone** first. It is a small, self-contained fix for
   today's users, and it puts in place the routing that the iPad and Mac layout reuses.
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
| 0. iPhone notification taps | 1–2 days | Tapping a notification opens the activity |
| 1. Safety net | 1–2 days | Baseline and CI coverage before any layout change |
| 2. Adaptive layout | 1–2 weeks | A real iPad app; the base for the Mac app |
| 3. Mac Catalyst | 1–2 weeks | Mac app in TestFlight, then the Mac App Store |
| 4. Desktop extras | optional | Activity table, multiple windows, drag and drop |

## Success Criteria

1. On iPhone, tapping a shared-activity notification opens that activity, whether the app
   was running, in the background, or not running. This ships on its own, ahead of the
   rest.
2. A Mac app ships from the existing iOS target with the same bundle ID, and reads and
   writes the same owned and shared carees as the phone.
3. On iPad and Mac the app opens in a sidebar layout: carees on the left, the selected
   caree's detail on the right, activity detail in a side panel.
4. Logging an activity on Mac needs no mouse: a shortcut opens tracking, and ⌘1–9 logs the
   matching activity type for the selected caree.
5. Sharing a caree, accepting a share, push notifications, reminders, import and export
   all work on Mac.
6. **iPhone:** apart from the notification-tap fix, the view hierarchy and behaviour are
   unchanged. Existing unit and UI tests pass unmodified, and before/after screenshots
   match.
7. **Watch:** no source file under `CareKeeper Watch App/`, `CareKeeper/watchOS/` or
   `CareKeeper Widget/` changes, and the iPhone archive still embeds the watch app and
   the iOS widget.
8. No CloudKit schema change.
9. CI builds and tests on an iPad simulator and builds the Mac Catalyst variant.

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
  `#if targetEnvironment(macCatalyst)`, or in a new `CareKeeper/iOS/Mac/` folder.
- **No CloudKit schema changes.** The watch depends on fields such as `CD_id` and
  `CD_creatorUserRecordID` exactly as they are. No new record types or fields.
- **Keep Mac build settings out of the iOS build.** Mac entitlements go in their own file,
  selected with `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`. `CareKeeper/CareKeeper.entitlements`
  is not edited.
- `project.yml` is the source of truth. Regenerate the Xcode project with XcodeGen in the
  same commit as any `project.yml` change.
- One commit per task below, per the repo's Git workflow.

## Technical Considerations

### Notification taps (iPhone, Phase 0)

Today `AppDelegate.userNotificationCenter(_:didReceive:)` extracts the activity and caree
IDs and posts `OpenActivityDetail` to `NotificationCenter`. Two things are wrong: nothing
listens, and a post is lost when the tap launches the app, because no view exists yet.

- Add a `DeepLinkRouter` in `CareKeeper/iOS/App/`: a `@MainActor ObservableObject` with a
  published pending target (caree ID and activity ID). It **holds** the target until a
  view consumes it, which covers the cold-launch case. A newer tap replaces an unconsumed
  one. `AppDelegate` sets the target on the router in place of the unobserved post.
- `ContentView` observes the router and switches to the Carees tab.
- `CareeListView` pushes `CareeDetailView(careeID:)` with `.navigationDestination(item:)`
  and then presents `ActivityDetailView(activityID:)` in a sheet, the same presentation a
  tap on an activity row uses. It consumes the target once the caree is in the cache.
- **Caree not in the cache** (cold launch before the first load, or a share that was
  removed): wait for the cache to populate; if the caree never appears, drop the target
  without navigating.
- **Activity not in the cache yet:** refresh that caree, then present. If it is still
  missing (deleted since), stay on the caree detail. `ActivityDetailView` renders nothing
  useful for an unknown ID, so do not present it blind.
- **User is elsewhere in the app:** if another caree's detail is already pushed, the new
  detail pushes on top. The existing links are `NavigationLink(destination:)`, so
  replacing the stack would mean converting the list to a path-based stack, which is a
  larger change than this fix warrants. If a sheet is open, dismiss it before presenting.
- **Verification without a second iCloud account:** `xcrun simctl push` can deliver a
  notification whose `userInfo` carries `activityID` and `careeID` to the simulator, and
  tapping it exercises the same delegate path.
- Nothing under `CareKeeper/Shared/` changes: `UserNotificationService.handleNotificationTap`
  already returns the IDs. Notification taps on the watch are not part of this.

### Adaptive root

- Add a `RootView` that `CareKeeperApp` shows instead of `ContentView`. It picks
  `ContentView` when `UIDevice.current.userInterfaceIdiom == .phone`, otherwise
  `SplitRootView`. The environment objects, `.task`, alerts and `.modelContainer` wiring in
  `CareKeeperApp.swift` stay where they are and apply to both.
- `SplitRootView` is a two-column `NavigationSplitView`:
  - **Sidebar:** carees in two sections, "My Carees" and "Shared with Me", from
    `LocalCacheService.myCarees` and `sharedCarees`, reusing `CareeListRowView`. Plus a
    "Sharing" entry.
  - **Detail:** a `NavigationStack` holding `CareeDetailView(careeID:)` for the selection,
    so its existing pushes ("View All" to `ActivityListView`) keep working.
- `CareeListView` (722 lines) owns add, delete with progress, reorder, export, import and
  help. It wraps itself in a `NavigationStack`, so it cannot be dropped into a sidebar as
  is. Make a mechanical split: keep `CareeListView` as the `NavigationStack` wrapper and
  move its body into a content view that takes an optional selection binding. With no
  binding it renders `NavigationLink`s exactly as today.
- The Shared tab (`SharingView`) holds more than a list: the "Your Display Name" field and
  per-share details. The sidebar's "Sharing" entry shows that content in the detail
  column. `SharingView` uses the deprecated `NavigationView`; give its content the same
  wrapper/content split.
- **Activity detail as a side panel.** `ActivityRowView` opens `ActivityDetailView` in a
  sheet. Add an environment value (an optional "select activity" action, default `nil`).
  When it is `nil` the row presents the sheet as today. `SplitRootView` sets it and shows
  the selected activity with `.inspector`.
- **Sheets on wide screens.** `TrackActivityView`, `CareeEditView` and
  `ActivityTypeEditView` are forms presented as sheets. Check them at iPad and Mac sizes
  and apply `.presentationSizing(.form)` where they stretch.
- **Notification taps.** `SplitRootView` consumes the same `DeepLinkRouter` target as the
  iPhone path (Phase 0) and selects the caree and the activity. Selection is state there,
  so this is a few lines.

### Input

- **Context menus** mirror the four existing `swipeActions`, added alongside them.
- **Keyboard shortcuts:** ⌘N log an activity for the selected caree, ⌘1–9 quick-log the
  activity type at that position, ⌘R refresh, Delete removes the selection (with the
  existing confirmation). Quick-log only applies to types that need no quantity; types
  that do open `TrackActivityView` with the type preselected.
- **Menu bar** (`.commands`, Mac only): File > New Caree, Log Activity, Import, Export;
  View > Refresh; Help opens the existing `HelpView`.

### Mac Catalyst

- `project.yml`: set `SUPPORTS_MACCATALYST: YES` on the iOS target, and add
  `platformFilter: iOS` to its watch app and iOS widget dependencies so the Mac build
  skips them. `LSRequiresIPhoneOS` can stay.
- **Mac entitlements** (new file): app sandbox, outgoing network, location, calendars
  (for EventKit reminders), user-selected file read/write (for import and export), the
  iCloud container, the app group, and `com.apple.developer.aps-environment` (the Mac key
  for push).
- **Mac idiom.** Start with "Optimize Interface for Mac" (native control sizes, sharp
  text). Fall back to "Scaled to Match iPad" if the layout fixes cost more than a few
  days.
- **Location.** Macs rarely have an accurate position. On Mac, default location capture
  off in `TrackActivityView`; keep the map on activities that already have a location.
- **Window.** Set a minimum window size that keeps the sidebar and detail usable.
- **CI.** Add a build-only job:
  `-destination 'platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO`.
- **Xcode Cloud.** TestFlight builds come from Xcode Cloud. The workflow needs a macOS
  archive action, and the app record in App Store Connect needs the macOS platform added.
  The Mac version can then be released on its own schedule.

### Not yet verified (needs a Mac; none was available when this spec was written)

Each of these is believed true but must be confirmed in the first Catalyst build:

- The app group `group.com.kareemf.CareKeeper` resolves on macOS 15 without a Team ID
  prefix. If it does not, `resolvedGroupContainer()` in `CareKeeperApp.swift` already
  falls back to the app's own container, which is acceptable on Mac (no watch to share
  with).
- `UICloudSharingController` presents and saves a share correctly under Catalyst.
- `SceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` fires when a share link
  is opened on Mac.
- EventKit reminder access works inside the sandbox with the calendars entitlement.
- `UIApplication.openSettingsURLString` does something useful on Mac. If not, replace the
  three call sites' Mac behaviour with a message naming System Settings.
- Whether "Designed for iPad" availability on Apple Silicon Macs is currently on in App
  Store Connect. If so, it must be switched off when the Catalyst version goes live.

### Regression safety

- The notification-tap fix (Phase 0) is the one intended iPhone behaviour change. It lands
  before the baseline so that the baseline includes it.
- Phase 1 lands before any layout work: baseline screenshots, an iPad CI run, and a UI
  test that pins the iPhone root (tab bar with Carees and Shared).
- Every task that touches a file iPhone uses must leave the iPhone code path identical, by
  default argument or default environment value.
- After the `project.yml` change, confirm the iPhone archive still contains
  `Watch/CareKeeper Watch App.app` and the widget in `PlugIns/`.
- CloudKit sharing, push and reminders cannot be tested in a simulator. Phase 3 ends with a
  device checklist on a real Mac and a second iCloud account.

## Tasks

### Phase 0: Notification taps on iPhone

- [ ] Add `DeepLinkRouter` with a held pending target, with unit tests (set, consume,
      replaced by a newer tap); have `AppDelegate` set it in place of the unobserved
      `OpenActivityDetail` post
- [ ] Navigate on iPhone: switch to the Carees tab, push the caree detail, present the
      activity detail; cover caree-missing and activity-missing cases
- [ ] Verify on a simulator with `xcrun simctl push` (app running, backgrounded, and not
      running) and on a device with a real shared-activity notification; record results
      here

### Phase 1: Safety net

- [ ] Capture baseline iPhone screenshots with `scripts/capture-screenshots.sh` and record
      how the current build behaves on iPad
- [ ] Add an iPad simulator run of `CareKeeperTests` to CI
- [ ] Add a UI test pinning the iPhone root: tab bar with Carees and Shared

### Phase 2: Adaptive layout (iPad)

- [ ] Split `CareeListView` into a `NavigationStack` wrapper and a content view with an
      optional selection binding (no behaviour change)
- [ ] Add `RootView` and `SplitRootView`: sidebar of carees, `CareeDetailView` in the
      detail column; iPhone keeps `ContentView`
- [ ] Bring the sidebar to parity with the Carees tab: add, delete with progress, reorder,
      export, import, help
- [ ] Add the "Sharing" sidebar entry showing `SharingView` content in the detail column
- [ ] Show activity detail in an inspector on wide screens via an environment value;
      sheet remains the default
- [ ] Size form sheets for wide screens (`TrackActivityView`, `CareeEditView`,
      `ActivityTypeEditView`)
- [ ] Add context menus mirroring the existing swipe actions
- [ ] Add keyboard shortcuts: ⌘N, ⌘1–9 quick-log, ⌘R, Delete
- [ ] Consume the `DeepLinkRouter` target in `SplitRootView` by selecting the caree and
      activity
- [ ] Add iPad UI tests: sidebar layout appears, selecting a caree shows its detail,
      narrow window collapses to a stack
- [ ] Compare iPhone screenshots against the Phase 1 baseline

### Phase 3: Mac Catalyst

- [ ] Enable Mac Catalyst in `project.yml` with `platformFilter: iOS` on the watch app and
      widget dependencies; confirm the iPhone archive still embeds both
- [ ] Add the Mac entitlements file, selected only for Mac builds
- [ ] Fix Mac compile and runtime issues behind `#if targetEnvironment(macCatalyst)`
      (Settings links, any unavailable API)
- [ ] Add the Mac Catalyst build job to CI
- [ ] Add menu bar commands: New Caree, Log Activity, Import, Export, Refresh, Help
- [ ] Set the Mac idiom, minimum window size, and location capture default
- [ ] Work through the "Not yet verified" list on a real Mac and record the results here
- [ ] Device checklist on Mac with a second iCloud account: share, accept share, push,
      reminders, import, export
- [ ] Add the macOS archive to Xcode Cloud and the macOS platform in App Store Connect;
      ship to TestFlight
- [ ] Update README, the docs site, and `CLAUDE.md`; add an ADR for the Catalyst decision

### Phase 4: Desktop extras (after the first Mac release)

- [ ] Sortable activity table on wide screens: date, type, quantity, notes, logged by,
      with multi-select delete
- [ ] Open a caree in its own window (the app already declares
      `UIApplicationSupportsMultipleScenes`)
- [ ] Drag and drop a photo onto the caree edit screen
- [ ] Move "Your Display Name" into a Settings window on Mac

## Out of Scope

- A native macOS (AppKit) target, and a menu bar quick-log, which needs one.
- Charts, summaries and other analytics. `CLAUDE.md` lists advanced analytics as out of
  scope for the project; a larger screen does not change that.
- Changing any other iPhone behaviour, or any watch behaviour. Notification taps on the
  watch are not addressed here.
- Converting the iPhone caree list to a path-based navigation stack.
- Widgets on Mac. The iOS widget is excluded from the Mac build in the first release.
- CloudKit schema changes, and anything that needs one.
- Replacing `UICloudSharingController` or the share-acceptance flow.
- Raising the deployment target, the Swift language mode, or adopting Swift 6.
