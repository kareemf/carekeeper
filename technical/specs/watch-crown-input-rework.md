# Spec: watchOS Digital Crown Input Rework

## Purpose & User Problem

On a smaller Apple Watch, the Track Activity screen's **Quantity**, **Custom Time** and
**Reminder** inputs cannot be selected. Every touch on them scrolls the form instead of
handing the Digital Crown to the field. Custom Time and Reminder work exactly once, right
after their toggle is switched on; once they lose the crown there is no way to get it back.
The Activity Detail edit mode has the same three inputs and the same problem.

### Root cause

Both `CareKeeper Watch App/Views/TrackActivityView.swift` and
`CareKeeper Watch App/Views/ActivityDetailView.swift` build each input the same way: a grey
box with `.focusable(true)` and `.digitalCrownRotation(...)`, inside a vertical
`ScrollView`.

1. **Nothing gives the box focus on tap.** On watchOS, tapping a plain focusable view (not
   a `Button`, `Picker` or other control) does not reliably give it the crown. Inside a
   `ScrollView` it is worse: on a small screen almost any touch moves a little and is read
   as a scroll. The quantity box has no `@FocusState` binding at all, so there is no code
   path that can focus it.
2. **Focus is granted once.** Time and Reminder set their `@FocusState` only in the
   toggle's `onChange`. After the user scrolls or taps elsewhere, nothing re-grants focus,
   and the `ScrollView` owns the crown again.
3. **No focus indication.** The box looks identical focused or not, so the user cannot tell
   whether the crown will scroll the form or change the value.
4. **Slow ranges.** Custom time is 0–1,440 minutes in 1-minute detents. Reminder is
   1–10,080 minutes in 1-minute detents. Reaching "3 hours from now" takes 180 detents.
5. **Accessibility gaps.** VoiceOver cannot adjust these values (no adjustable action, no
   spoken value), and there is no way to change them without the crown (AssistiveTouch
   users, motor impairments, or a crown that is simply hard to reach).

## Decision

Replace each inline crown box with a **summary row that opens a full-screen editor**
(option C of the options discussed):

```
[ Save ]
Quantity    4.5 oz   ›
Time        Now      ›
Location    [toggle]
Reminder    [toggle]
  Remind me 3:45 PM  ›
Notes       …
```

Tapping a row pushes `CrownValueEditor`, a screen with a single crown target and no
vertical `ScrollView`, so the crown always adjusts the value. This follows Apple's own
pattern for setting a value on the watch (Workout goals, a custom Timer, Alarms) and
removes the scroll-versus-adjust conflict instead of working around it.

Alternatives considered:

- **A: keep the layout, fix focus.** Smallest diff, but the crown still has two jobs on one
  screen, and on a small watch a focused field fills most of the screen.
- **B: inline native controls** (wheel `Picker`, `DatePicker`). Free focus handling, but
  wheels are tall inside a scrolling form, and a clock-time picker needs a "that means
  yesterday" rule near midnight.

## Success Criteria

1. Quantity, Time and Reminder can be adjusted with the crown **every** time, on the
   smallest current watch size, not just once after a toggle.
2. When the crown is adjusting a value, that is visible without relying on colour alone.
3. Every value can be changed **without** the crown: − / + buttons and quick-pick presets.
4. VoiceOver reads each value ("4.5 oz", "2:14 PM, 15 minutes ago") and adjusts it with a
   swipe up or down.
5. The reminder has no 1-week cap.
6. Track and Activity Detail (edit mode) behave the same way, using one shared editor.
7. Saving behaves exactly as before: same `ActivitySnapshot` fields, same reminder
   scheduling, same optimistic UI.

## Design

### `CrownValueScale` (`CareKeeper/Shared/Utilities/CrownValueScale.swift`)

Pure Foundation value type that maps crown detents ("ticks") to values on a
piecewise-linear scale, so a long range can be crossed quickly without losing fine control
near the start. It lives in Shared so `CareKeeperTests` can test it through
`@testable import CareKeeper`. It is also compiled into the watch app.

| Scale | Range | Steps | Detents |
|---|---|---|---|
| `quantity` | 0–100 | 0.5 | 200 |
| `minutesAgo` | 0–24 h | 1 min to 1 h, then 5 min | 336 |
| `reminderMinutesAhead` | 1 min–365 days | 1 min to 1 h, 5 min to 4 h, 15 min to 1 day, 1 h to 1 week, then 1 day | 677 |

The reminder scale's 365-day end is only where crown travel stops, not a policy limit.
`digitalCrownRotation` needs a finite range, and nothing in `ReminderScheduler` caps the due
date on the watch.

Operations: `value(forTick:)`, `nearestTick(forValue:)`, `incremented(_:)`,
`decremented(_:)`, `canIncrement(_:)`, `canDecrement(_:)` and `clamp(_:)`.

Values that are off the grid (a recorded activity 123.7 minutes ago, or an existing
reminder 37.4 minutes out) are kept as they are until the user changes them. Stepping from
an off-grid value moves to the next detent in that direction.

`DurationText` in the same file formats minutes as a short label ("2h 5m") and a spoken
phrase ("2 hours, 5 minutes") with `DateComponentsFormatter`.

### `CrownValueEditor` (`CareKeeper Watch App/Views/CrownValueEditor.swift`)

```
 ‹ Time               ✓
 ┌───┐ ┌──────────┐ ┌───┐
 │ − │ │    ◎     │ │ + │   ◎ = Digital Crown glyph when focused,
 └───┘ │ 2:14 PM  │ └───┘       hand-tap glyph when not
       │ 15m ago  │
       └──────────┘           green 3 pt border when focused,
 ( Now )( 5m )( 15m )( 30m )… grey 1 pt hairline when not
```

- **Focus:** the value box takes focus when the screen appears, again on any tap on it,
  and again after any − / + / preset tap, so focus cannot be lost for long.
- **Crown:** `digitalCrownRotation` is bound to a tick index (`0...scale.maxTick`, stride
  1), with detent haptics. A tick change writes the scale value, but only if it differs from
  the tick the current value already sits on, so opening the editor never changes a value.
- **Focus indicator:**
  - **Colour:** system green, which matches the outline watchOS draws around its own
    crown-driven controls (wheel pickers, date-picker columns). On a black background it
    contrasts strongly.
  - **Not colour alone:** focus also changes the border width (3 pt versus a 1 pt
    hairline) and swaps the glyph above the value (Digital Crown versus hand-tap). This
    covers Differentiate Without Color and colour-blind users.
  - **Motion and haptics:** a selection haptic plays when focus is gained. The border
    change animates in 0.15 s, and not at all when Reduce Motion is on.
- **No-crown input:** circular − / + buttons (40 pt) flank the value and are disabled at
  the ends of the scale. Presets sit in a horizontal strip, which the vertical crown does
  not scroll. The selected preset is highlighted and carries the `.isSelected` trait.
- **VoiceOver:** the value box is one element with the editor title as its label, a
  spoken value, the hint "Turn the Digital Crown, or swipe up or down to adjust", and an
  `accessibilityAdjustableAction`. The − / + buttons are labelled "Decrease" and
  "Increase", and each preset has a spoken label ("15 minutes ago").
- **Dynamic Type:** texts use text styles with `minimumScaleFactor`, so large sizes shrink
  instead of clipping.
- **Done:** a checkmark confirmation button pops back. Values apply live, as the previous
  inline boxes did. Cancelling the whole form still discards everything.
- `onUserAdjust` callback: fired only for user-initiated changes, so Activity Detail can
  tell "user changed the time" apart from "editor opened".

`ValueSummaryRow` (same file) is the row label: caption title with SF Symbol, value in
headline, an optional caption detail, and a trailing chevron. Its accessibility elements
are combined, with the hint "Opens an editor".

### Presets

| Editor | Presets |
|---|---|
| Time (minutes ago) | Now, 5m, 15m, 30m, 1h, 2h |
| Reminder (minutes ahead) | 5m, 15m, 30m, 1h, 2h, 4h, 1d |
| Quantity | none (units vary per activity type) |

### Track Activity (`TrackActivityView.swift`)

- `ScrollView` + `VStack` + grey boxes become a watch `List`. The rows get native
  platters, full-width hit targets and native toggle rows.
- Save stays first (fast entry), as a green `.borderedProminent` button.
- The **Time** row replaces the "Now / Custom" toggle. 0 minutes ago reads "Now", and the
  saved `dateTime` is `Date() - minutesAgo`, which is identical to the old "Now" path when
  0.
- **Reminder** keeps its toggle. When on, a "Remind me" row appears with the due time.
  It defaults to 5 minutes, as before.
- **Location** stays inline and unchanged.
- **Notes** is a `NotesRow` (in `CrownValueEditor.swift`, shared with Activity Detail): a
  "Notes" caption with the `note.text` symbol, like `ValueSummaryRow`'s title, above a
  plain-style text field with the placeholder "Optional". The caption keeps the row
  identifiable once text replaces the placeholder. The whole row, caption included, opens
  text input.
- All `@FocusState` properties and the one-shot focus in `onChange` are removed.

### Activity Detail edit mode (`ActivityDetailView.swift`)

- The edit-mode Time box and its "Recorded / Custom" toggle become a Time row. Until the
  user changes the value, the row shows the recorded time and date, and saving keeps the
  recorded `dateTime`. The editor's `onUserAdjust` sets `useCustomTime = true`. Opening
  the editor refreshes `minutesAgo` from the recorded time, so the starting value does not
  drift while the form is open.
- The Reminder toggle (with its "Remove reminder?" confirmation) stays. The crown box
  becomes a "Remind me" row. `onUserAdjust` clears the anchor due date, which replaces the
  `onChange` and `isSettingReminderMinutes` guard.
- The Quantity box becomes a Quantity row.
- Edit mode is a watch `List`, like Track, so rows get native platters instead of the
  capsule button style a `NavigationLink` gets inside a `ScrollView` (which clipped
  multi-line rows). Row order matches Track: Quantity, Time, Update Location, Reminder,
  Remind me, Notes (the shared `NotesRow`). Save and Cancel stay in the toolbar.
- Edit mode drops the large icon and name header. The sync badge stays as a compact pill;
  the failure message and Retry button show only in read-only mode.
- In edit mode, location is an "Update Location" toggle with a status line. The map
  preview shows only in read-only mode.
- An iPhone-created reminder shows as a single read-only row in edit mode.
- Read-only mode, delete and the save path are unchanged.

## Scope & Constraints

- watchOS only. The iOS reminder date picker keeps its own 7-day window. Aligning it is
  a separate decision.
- The quantity range stays 0–100 in 0.5 steps, as before.
- No schema, snapshot, CloudKit or `ReminderScheduler` changes.
- Xcode Cloud builds from the checked-in `CareKeeper.xcodeproj`. New files must be added
  to `project.pbxproj` (and are picked up by `project.yml` automatically through the
  existing source paths).
- APIs used are all available on watchOS 10, the deployment target: `onChange(of:)` with
  two parameters, `sensoryFeedback(trigger:_:)`, `digitalCrownRotation`, `FocusState`,
  `accessibilityAdjustableAction`.

## Testing

- **Unit:** `CareKeeperTests/CrownValueScaleTests.swift` covers tick↔value round-trips
  across segment boundaries, clamping, off-grid stepping, end-of-range behaviour, and the
  detent counts of the three built-in scales.
- **Manual, on the smallest watch size (simulator and device):**
  1. Track: open Quantity, Time and Reminder repeatedly. The crown adjusts every time
     without first tapping.
  2. In an editor, tap a preset and then turn the crown. The crown still adjusts.
  3. Tap − / +, hold the crown still, and confirm the hand-tap glyph never shows while the
     green border is visible.
  4. VoiceOver: swipe up or down on the value. The value changes and is announced.
  5. Settings › Accessibility › Larger Text at maximum: the editor stays usable.
  6. Differentiate Without Color / Reduce Motion: focus is still obvious.
  7. Detail: Edit, then open Time without changing it, then Save. The recorded time is
     unchanged. Change it and Save: the time is updated.
  8. Detail: an existing watch reminder shows its due time. Editing it reschedules the
     notification. Turning it off asks for confirmation.
  9. A reminder set more than 7 days out (for example with the 1d preset plus the crown)
     schedules and shows the right date.

## Status

- [x] Spec
- [x] `CrownValueScale` + tests
- [x] `CrownValueEditor` + `ValueSummaryRow`
- [x] Track Activity rework
- [x] Activity Detail edit-mode rework
- [x] User docs (`docs/how-to/use-watch-app.md`, `set-reminders.md`, `track-activity.md`)
- [x] Build number bump for TestFlight (5)
- [x] Compile and unit tests in Xcode (see Handover)
- [x] Manual verification in the 40 mm simulator (see Local session results)
- [x] Manual verification on device: create and edit flows (2026-12-20). VoiceOver,
  Differentiate Without Color and Reduce Motion are not recorded as checked.
- [ ] Re-capture watch screenshots in `docs/screenshots/`

## Handover for a local session

The implementation was written in a cloud session **without a Swift toolchain**. Nothing
here has been compiled or run. A local session with Xcode should do the following, in order.

**Branch:** `claude/inspiring-albattani-49cn43`

**Files touched**

| File | Change |
|---|---|
| `CareKeeper/Shared/Utilities/CrownValueScale.swift` | New: scale + `DurationText` (iOS and watch targets) |
| `CareKeeperTests/CrownValueScaleTests.swift` | New: unit tests |
| `CareKeeper Watch App/Views/CrownValueEditor.swift` | New: editor, presets, `CrownValueText`, `ValueSummaryRow` |
| `CareKeeper Watch App/Views/TrackActivityView.swift` | Form → `List` of rows |
| `CareKeeper Watch App/Views/ActivityDetailView.swift` | Edit-mode inputs → rows |
| `CareKeeper.xcodeproj/project.pbxproj` | The three new files registered by hand; build number 5 |
| `project.yml` | Build number 5 (new files are covered by existing source paths) |

**1. Build**

```bash
git fetch origin claude/inspiring-albattani-49cn43 && git checkout claude/inspiring-albattani-49cn43
```

```bash
xcodebuild -project CareKeeper.xcodeproj -scheme "CareKeeper Watch App" -destination 'generic/platform=watchOS Simulator' build
```

```bash
xcodebuild -project CareKeeper.xcodeproj -scheme CareKeeper -destination 'generic/platform=iOS Simulator' build
```

If the project fails to open or a new file is "missing", the hand edit of `project.pbxproj`
is the suspect. Regenerate with `xcodegen generate` (the new files sit under existing
source paths) and commit the regenerated project.

APIs most worth checking if the compiler complains (all expected on watchOS 10):
`sensoryFeedback(trigger:_:)` with the closure form, `accessibilityAdjustableAction`,
`digitalCrownRotation(_:from:through:by:sensitivity:isContinuous:isHapticFeedbackEnabled:)`,
the two-parameter `onChange(of:)`, and the SF Symbol names `digitalcrown.arrow.clockwise`
and `hand.tap`. A wrong symbol name doesn't break the build, it just renders nothing, so
check the glyph shows in the simulator.

**2. Unit tests**

```bash
xcodebuild test -project CareKeeper.xcodeproj -scheme CareKeeper -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:CareKeeperTests/CrownValueScaleTests
```

Then run the full `CareKeeperTests` target to confirm nothing else moved. The expected
values in `CrownValueScaleTests` were checked against a Python mirror of the scale logic.

**3. Simulator: smallest watch size**

Walk through the manual checklist under Testing above. The behaviours most likely to need
tuning:

- **Auto-focus on appear.** `.task { isCrownFocused = true }` may need a short delay on
  some watchOS versions. If the green border is not there when an editor opens, try
  `try? await Task.sleep(for: .milliseconds(150))` before setting focus.
- **Tap to refocus.** If `.onTapGesture` on the focusable box doesn't take focus back, wrap
  the box's content in a `Button` with `.buttonStyle(.plain)` whose action sets focus.
- **Layout on the small watch.** The −/value/+ row and the preset strip should fit below
  the title without vertical scrolling. If they don't, lower `minHeight: 64` or the button
  size (keep hit targets ≥ 38 pt).
- **Double focus ring.** If watchOS draws its own focus effect around the box as well as
  ours, add `.focusEffectDisabled()` (watchOS 10+).
- **Save button in the List.** `.borderedProminent` + `.listRowBackground(Color.clear)`.
  Check it looks like one green button, not a button on a platter.

**4. Ship**

Push fixes to the same branch. Xcode Cloud is expected to pick up the branch and send
build 5 to TestFlight. If build 5 is already used, bump `CURRENT_PROJECT_VERSION` in
`project.yml` and both entries in `project.pbxproj` again.

**5. Afterwards**

- Device check on a physical watch (crown feel, haptics, VoiceOver).
- Re-capture the watch screenshots referenced in `docs/how-to/use-watch-app.md`,
  `track-activity.md` and `set-reminders.md`. They still show the old inline crown boxes.
- Tick the remaining Status boxes above.

## Local session results (2026-12-18)

**Build and tests:** both schemes compiled for the simulator without changes and without
warnings in the new files. The hand-edited `project.pbxproj` worked, so `xcodegen generate`
was not needed. `CrownValueScaleTests` passed (11 of 11), as did the full `CareKeeperTests`
target (130 of 130). Both SF Symbols (`digitalcrown.arrow.clockwise`, `hand.tap`) exist.

**Simulator (Apple Watch SE 3, 40 mm):** the simulator has no iCloud account, so the
checklist ran against a temporary harness: a DEBUG launch argument that showed Track and
Detail with preview data. An XCUITest probe drove it with taps and `rotateDigitalCrown`.
Neither the harness nor the probe was committed.

- 1 ✅ Quantity, Time and Reminder adjusted by the crown on every reopen, without a tap.
- 2 ✅ Crown still adjusted after a preset tap, after a + tap, and after tapping the box.
- 3 ✅ Green border and crown glyph were visible on open and after −/+/preset taps. Focus
  was never lost, so the hand-tap glyph and tap-to-refocus after a real focus loss were
  not exercised.
- 5 ✅ Usable at accessibility XXXL (after the fix below).
- 7 ✅ Detail: opening Time without a change and saving kept the recorded time. Picking
  "15m" and saving updated it.
- 9 ✅ (UI only) The 1d preset plus the crown reached about 2.5 days out, with the right
  date. Notification scheduling was not observed.
- Layout: no vertical scrolling in any editor at 40 mm. No double focus ring. Save renders
  as a single green button. None of the handover fallbacks (focus delay, `Button` wrapper,
  `.focusEffectDisabled()`, smaller sizes) were needed.
- Not verified here: 4 (VoiceOver), 6 (Differentiate Without Color / Reduce Motion
  toggles), 8 (existing watch reminder in Detail). Leave these for the device check.

**Fixes made:**
- Activity Detail discarded every editor change: `onAppear` re-ran
  `initializeEditingValues()` when popping back from the editor. It is now skipped while
  editing.
- Off-day times included the year ("Dec 20, 2026 at 11:28 PM") and truncated in the
  editor box and the Remind me row. The year is now dropped unless it differs from the
  current one, and the editor value may wrap to two lines.
- At accessibility text sizes the editor value truncated "11:20 AM" to "11:20…". Its
  minimum scale factor is now 0.3 at those sizes.
- Follow-up: the Detail edit mode was rebuilt as a `List` (see Activity Detail edit mode
  above). Verified in the 40 mm simulator at default and XXXL text: no clipped rows,
  edits survive returning from an editor, an unchanged save keeps the recorded time, an
  existing watch reminder shows its due time, and turning it off asks "Remove
  reminder?" (Cancel keeps it).
