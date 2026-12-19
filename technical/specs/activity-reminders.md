# Activity Reminders – Phase 1/3

## Context & Goals
CareKeeper currently records historical data. We want to prototype personal, on-device reminders tied to specific carees/activities, then optionally gate the UX per ActivityType.

**Phase 1 objectives**
1. Allow users on both iOS and watchOS to enable a reminder while creating or editing an activity.
2. When enabled, collect a future date (iOS) or minutes-from-now (watch) to schedule a local notification via EventKit Reminders.
3. Persist the reminder metadata locally (per user) so edits/deletes can update/cancel the reminder.
4. Add iconography in list/detail views to surface pending reminder state.

**Phase 2 objectives**
1. Add a boolean `hasReminders` to `ActivityType`, configure it from the create/update flows, and hide the reminder toggle for activities whose type disables reminders.

**Phase 3 objectives**
1. Update README “Features” list, docs/index.md “Features” section, and user-facing docs (FAQ, how-to) to mention reminders and how they work per device.

Reminders remain *personal* (local EventKit/UNNotification stores only). CloudKit stores the metadata so each caregiver’s devices stay in sync, but reminders themselves never leave the user’s devices or iCloud account.

---

## Requirements

### Reminder behavior
- Uses EventKit Reminders API (EKReminder) on iOS and local `UNUserNotificationCenter` notifications on watchOS (watchOS omits EventKit until Apple reintroduces support).
  - Apple’s watchOS SDK currently marks `EKEventStore` reminder operations (`save(_:commit:)`, `remove(_:commit:)`, etc.) as **unavailable** for third-party apps, even though the system Reminders app ships on watchOS 10+. Attempts to compile those calls (e.g., commit `cf54ff5`) fail with “unavailable in watchOS” errors at the SDK level, so CareKeeper schedules `UNUserNotificationCenter` notifications on watch until Apple allows EventKit reminder access again.
- Permissions requested lazily the first time the toggle is enabled (same as location flow).
- Reminders include:
  - Title `"<CareeName>: <ActivityTypeName>"`
  - Notes body `"<ActivityTypeName> | <TimeAgo>"` or similar short description.
  - Due date as chosen by user (explicit date/time on iOS, `now + minutes` on watch).
  - Optional: include quantity/notes if trivial.
- Reminders auto-cancel when:
  - Activity is deleted.
  - Reminder toggle is turned off in edit view (confirm dialog).
- Cross-device edits:
  - Metadata now stores per-device identifiers (`ekReminderIdentifier`, `unNotificationIdentifier`).
  - A shared `ReminderSyncCoordinator` watches for metadata changes and automatically schedules/updates the missing device’s reminder/notification, so users can toggle or edit a reminder on either device and the other platform mirrors the change without manual intervention.
  - Whichever device the user interacted with last still drives `reminderSource` for UI glyphs.
- Editing an existing activity:
  - Shows the reminder toggle in the “on” state when metadata exists.
  - Allows users to adjust the due date or disable it.
  - Does **not** change the activity’s timestamp (reminder is standalone).
- Pending reminder indicator appears in activity list/detail rows via bell icon plus device glyph (`📱` or `⌚️`) derived from the reminder source.

### UX/flows
#### iOS – Create/Edit Activity
- Add a “Set Reminder” toggle near the custom time controls.
- When enabled:
  - Display UIDatePicker (calendar + time). Use `.dateAndTime`, allow future selections (min = now, max = now + 7 days – EventKit limit).
  - Default date = now rounded to next 5 minutes.
  - If permission not determined, present EventKit permission dialog; revert toggle if denied.
- When edited, existing reminder time populates the picker.
- When toggle disabled and reminder existed, prompt: “Disable reminder? This will delete the pending reminder.” -> Confirm/Cancel.

#### watchOS – Track/Edit Activity
- Add “Remind me” toggle (watch style).
- When enabled:
  - Show `minutes from now` crown-controlled picker (0–240 min). Default 5 min.
  - _Superseded by `watch-crown-input-rework.md`: a "Remind me" row opens `CrownValueEditor` with presets and stepped crown detents; no upper limit (crown travel ends at 365 days)._
  - For editing, convert existing due date to minutes-from-now (if due date already passed, display 0 and a note).
- Same permission/confirmation flow as iOS; request EventKit access when first toggled.

### Data model / persistence
- Reminder metadata stored locally per activity and synchronized between phone/watch caches so edits on either device know the reminder state:
  - `reminderIdentifier` (String) – Device-specific identifier injected into UI models (resolved from metadata per device).
  - `reminderDueDate` (Date, optional) – used for UI display and conversions.
  - `reminderSource` (enum: `.phone` / `.watch`) – indicates which device scheduled the reminder so UI can label it.
- Metadata is **per-user**, not shared:
  - Add a new CloudKit record type `CD_ActivityReminderMetadata` in the **private database** (same custom zone as owned carees) keyed by `activityID`.
  - Record fields mirror the local metadata (`CD_activityID`, `CD_reminderDueDate`, `CD_reminderSourceRawValue`, `CD_ekReminderIdentifier`, `CD_unNotificationIdentifier`). Older `CD_reminderIdentifier` values are ignored so stale identifiers don’t resurrect deleted reminders.
  - iOS/watch clients fetch/save/delete these records via a shared `ActivityReminderMetadataStore` so the same Apple ID sees consistent reminders across devices.
- Storage integrations:
  - Extend `LocalCacheService` and `WatchCacheService` snapshots with reminder metadata (similar to streaming logs).
  - When metadata changes locally, update the cache and upsert/delete the per-user CloudKit record.
  - When fetching activities from CloudKit (owned or shared), overlay the per-user metadata records onto the fetched activities before caching.
  - The overlay now produces per-device reminder identifiers and hands them to `ReminderSyncCoordinator`, which handles auto-creating the matching reminder/notification on whichever device is missing one.

### Phase 2 flag (`ActivityType.hasReminders`)
- New boolean on `ActivityType` (default true).
- ActivityType create/edit screens gain a toggle (“This activity can schedule reminders”).
- Activity create/edit view checks the type’s flag at runtime:
  - If false, hide reminder UI.
  - If true, show reminder toggle with previous state (if any).
- Existing activities follow whatever the ActivityType currently states (no data migration). If a type disables reminders later, the toggle stops appearing; existing reminder data stays untouched but is effectively inaccessible unless the flag is re-enabled.

---

## Open Questions / Decisions
1. **Reminder limits** – cap future reminders at 7 days (EventKit constraint).
2. **Local persistence mechanism** – extend shared cache models and CloudKit snapshots so reminder metadata (identifier/due date) syncs between phone and watch; EventKit reminders themselves stay local.
3. **Notification payload** – use `"<Caree>: <ActivityType> | <TimeAgo> ago"` (with notes/quantity if trivial).

---

## Implementation Plan

### Phase 1 – Reminder Toggle + EventKit plumbing
1. **EventKit Utilities**
   - ✅ `ReminderScheduler` implemented (shared) handling permission requests plus create/update/delete by identifier; logs permission state so we can troubleshoot failures.
   - ✅ Reminder metadata (`identifier`, `dueDate`, `source`) now lives in shared models (`Activity`, `ActivitySnapshot`), cache DB entities, and user-specific `CD_ActivityReminderMetadata` records via `ActivityReminderMetadataStore`.
   - ✅ Added a dependency-injection friendly initializer plus unit coverage for `ensureAuthorization` so permission branches are verified without launching UI alerts.
   - ✅ iOS reminders now attach explicit `EKAlarm` entries so Reminders.app delivers notifications (previously due dates existed without alarms, so no alert fired even though records appeared).
   - ✅ Reminder payloads now append the activity’s note (if provided) so the user sees their context directly in the Reminders app / notification.
   - ✅ Editing a reminder that has already been resolved/checked off now discards the completed EKReminder and schedules a fresh one so users can “restart” reminders without manual cleanup.
2. **iOS UI**
   - ✅ Activity create/edit forms expose the reminder toggle + date picker; reminder indicators render in list/detail rows with bell + device glyph.
   - ✅ Editing flows now initialize the reminder picker with the existing due date (even if it’s already in the past) so users don’t see a random future timestamp when adjusting a previously scheduled reminder.
   - ✅ Reminder badges in list/detail views now use SF Symbols (`bell.fill`, `iphone`, `applewatch`) with neutral colors instead of emojis/orange text for consistency with the rest of the UI.
3. **watchOS UI**
   - ✅ Toggle + minutes-from-now picker UI in `TrackActivityView` with Digital Crown.
   - ✅ Reminder scheduling/canceling uses `UNUserNotificationCenter` so the alert fires locally on the watch (no EventKit dependency). Metadata still records the shared due date + ownership so iOS knows when the watch has a pending notification.
   - ✅ Reminder chips in list/detail screens also use `bell.fill` + device SF Symbols with the same neutral styling as iOS.
   - ✅ Watch edit/delete flows warn users that the reminder they adjust only affects the watch notification; the iOS Reminders entry remains unchanged unless they edit it from the phone.
4. **Data plumbing**
   - ✅ `ActivityReminderMetadataStore` persists records in the private database + custom zone.
   - ✅ Metadata now stores per-device identifiers (`ekReminderIdentifier`, `unNotificationIdentifier`) plus the shared due date/source so each platform can manage its own reminder/notification without clobbering the other.
   - ✅ Owned + shared refresh flows now fetch reminder metadata before caching, the watch data provider overlays the same payload when syncing snapshots, the `CKFetchRecordsOperation` fetch awaits completion, and `LocalCacheService.replaceCaree` copies reminder fields when rebuilding the cache so list/detail views retain the bell state after pull-to-refresh.
5. **Lifecycle hooks**
   - ✅ Saving/deleting activities schedules/cancels reminders (Reminders.app on iOS, notifications on watch) and upserts/deletes metadata records.
   - ⏳ Run a regression/soak pass after the overlay fetch to ensure edits/deletes triggered on one device don’t leave orphaned reminders on the other (especially when offline then reconnecting).
   - Optional future enhancement: automatically create a matching watch notification whenever an iOS reminder is created (and vice versa) so users don’t have to manage them per device.

### Phase 2 – Deferred (future) ActivityType flag
- Currently tracked as a follow-up, not in active scope. Captured in Potential Improvements below.

### Phase 3 – Documentation & Marketing
1. Update README “Features” section and docs/index.md to list reminders.
2. Update docs/reference/faq.md and relevant how-to guides with reminder setup steps, permissions, and platform behavior.
3. Screenshots to capture:
   - `[SCREENSHOT: iOS Activity detail view showing reminder toggle and date picker]`
   - `[SCREENSHOT: watchOS Track Activity view showing reminder toggle with minutes-from-now crown control]`

---

## Tracking
### Current Progress
- Branch `feat/reminders-phase1` contains the implemented EventKit scheduler, reminder metadata models, iOS UI, and metadata store.
- Metadata records successfully save to the private custom zone when reminders are scheduled; logs confirm creation.
- Reminder indicators render correctly immediately after scheduling.

### Known Issues
1. **watchOS reminder QA** – Need an end-to-end pass on hardware to ensure Track/Edit/Delete flows schedule/cancel the local notification, persist metadata, and keep indicators in sync after cache refreshes.
2. **watch permission guidance** – When `UNUserNotificationCenter` reports `.denied`, surface the same Settings hand-off we added on iOS so the toggle reverts gracefully.
3. **Docs & screenshots** – README/docs still need new copy + imagery before releasing reminders publicly.

### Next Actions
1. **Watch wiring + QA**
   - iOS overlay + reminder QA complete; replicate those validation steps on watch hardware (owned + shared carees) to confirm metadata sync back to iPhone, including bell/device glyphs in list/detail views.
   - Harden denial flows by guiding users to watch Settings when authorization fails (mirroring the new logging in `ReminderScheduler`).
   - Capture logs from `ReminderScheduler`’s new authorization instrumentation to verify status transitions.
2. **Docs & screenshots prep**
   - ✅ `docs/how-to/set-reminders.md` now covers iOS + watch reminder creation with populated screenshots.
   - ✅ README.md, docs/index.md, and docs/reference/faq.md now call out reminders explicitly (with links to the how-to).
   - Once watch QA wraps, capture any remaining screenshots (e.g., bell indicators, Settings prompts) and update README/docs feature blurbs if we need additional visuals.

Testing:
- ✅ Unit tests for `ReminderScheduler` permission branching now live (`CareKeeperTests/ReminderSchedulerTests.swift`) using the injectable initializer to avoid UI prompts.
- ⏳ Manual verification on device + watch once the overlay QA pass is scheduled; capture test cases covering edit/delete paths and denied-permission flows.

Once the outstanding items above are complete, Phase 1 can be considered feature-complete and we can move on to Phase 3 documentation/screenshots.

## Potential Improvements (Future Work)
1. **ActivityType `hasReminders` flag** – gate the reminder UI by activity type to reduce watch UI clutter. Requires CloudKit schema update + snapshot/service changes. Capture as a future enhancement rather than current scope.
2. _(reserved for future enhancements)_

## Design Decision – Pause Cross-Device Reminder Sync
**Commit reference**: `#ecfed6d`

- **Issue**: Automatically mirroring watch reminders to iOS (and vice versa) proved fragile. Users reported reminders being recreated on every refresh, completed reminders reappearing, and duplicate scheduling loops that were difficult to reason about or test.  
- **Root cause**: The sync coordinator blindly replayed every metadata record each time CloudKit data refreshed. Because metadata doesn’t track local completion states, the coordinator could not tell when a reminder was intentionally resolved or deleted on-device, so it kept creating new EKReminders/UNNotifications.  
- **Decision / migration**:
  - Remove the `ReminderSyncCoordinator` pipeline entirely. Metadata is still fetched for display, but no automatic scheduling happens during refresh.  
  - Phone remains the authoritative device for EKReminders: iOS can always create, edit, or delete reminders (including those originally created on watch). Editing a watch reminder on iOS now schedules a fresh EKReminder; the watch-originated UNNotification may still fire once, which we’ll call out in UI copy and user docs.  
  - Watch reverts to view-only behavior for phone reminders. When metadata indicates the reminder was created on iOS, the watch shows explanatory text and disables its reminder controls so users edit from the phone. Watch can still create or edit its own reminders (UNNotifications).  
  - Change tokens (`CKRecord.changeTag`) are now captured on `ActivityReminderMetadata` models so future sync attempts have the data needed to differentiate real metadata edits from repeated refreshes.  
- **User-facing note**: Because editing a watch reminder on iOS now creates a separate EKReminder instead of mutating the original watch notification, users might receive both the original watch alert and the new iPhone reminder once. This is acceptable for now and will be documented in-app and in the reminder how-to guide.  
- **Next steps**: Update UI strings, FAQ/how-to docs, and this spec whenever the watch regains the ability to edit phone reminders automatically.
