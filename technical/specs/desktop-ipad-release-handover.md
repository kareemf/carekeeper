# Handover: implement the desktop and iPad release spec

This is a prompt for an agent working in a local clone of this repository, on a Mac with
Xcode. Read all of it, then read the spec, before changing anything.

## What you are doing

You are implementing `technical/specs/desktop-ipad-release.md`. CareKeeper is an iPhone
and Apple Watch app for caregivers. The spec adds an iPad layout and a Mac app (through
Mac Catalyst). Before that it fixes iPhone: tapping a notification does not open the
activity, reordering can fail to save, and caree order becomes personal to each user.

iPhone and Watch are the products people use today. The owner's main worry is breaking
them. When a choice trades speed for safety on those two, choose safety.

The spec was written by reading the code on a machine that could not build it. Nothing in
it has been compiled or run. Where the spec and the compiler disagree, the compiler is
right: stop, write down what you found, and ask.

## Before you start

1. The spec lives on the branch `claude/stoic-heisenberg-g6qtky`, which is not merged to
   the default branch. Fetch it and work from it.
2. Read `CLAUDE.md`, then the whole spec. The section "Build, lint and process" explains
   several traps in this repository that will cost you hours if you meet them cold.
3. Install the tools the hooks need (`brew install git-secrets xcodegen swiftformat
   swiftlint`) and enable the hooks (`git config core.hooksPath .githooks`).
4. Make sure `CareKeeper/Shared/Config.plist` exists. It is gitignored. If it is missing,
   ask the owner for the values; do not invent a CloudKit container ID.
5. Build and run the unit tests once, before any change, so you know the starting state:
   scheme `CareKeeper`, an iPhone simulator, `-only-testing CareKeeperTests`. Use
   `xcrun simctl list devices available` to pick a simulator that exists on this Mac.
   Record the test count. If the baseline is not green, stop and say so.

## Order of work

Work through the phases in order, and the tasks within a phase in order. Each task is one
commit.

- **Phase 0** (iPhone fixes: notification taps, reorder saving, personal caree order), then
  stop and report.
- **Phase 1** (safety net), then stop and report.
- **Phase 2** (iPad layout), then stop and report.
- **Phase 3** (Mac Catalyst), then stop and report.
- **Phase 4** is not part of this handover. Do not start it.

Stopping between phases is deliberate: the owner reviews each one on real devices before
the next builds on it.

Tasks marked **(person)** need a real device, a signed-in iCloud account, or App Store
Connect. Prepare everything you can for them (a payload file, a checklist, exact
commands), then hand them to the owner. Never tick one yourself.

## Rules, and why

- **Do not change files under `CareKeeper Watch App/`, `CareKeeper/watchOS/` or
  `CareKeeper Widget/`**, with one exception the spec names: applying the personal caree
  order in `WatchDataProvider.loadCarees`. Keep that change as small as the spec
  describes. The watch is in daily use and cannot be tested in CI.
- **Do not change existing code under `CareKeeper/Shared/`.** It compiles into the watch
  app. The exceptions are two new files, `DeepLinkRouter` and `CareeOrderService`.
- **Do not change the CloudKit schema**: no new record types or fields. (The personal
  caree order is a new record of an existing type, which is allowed.) The watch and the
  phone depend on the existing fields exactly as they are, and a deployed schema cannot
  be changed back.
- **iPhone must behave as it does today**, apart from the Phase 0 fixes. When a
  view iPhone uses needs new behaviour for wide screens, add it through a default
  argument or a default environment value so the iPhone path runs the same code as
  before.
- **Edit `project.yml`, never `CareKeeper/Info.plist` or
  `CareKeeper/CareKeeper.entitlements`.** XcodeGen overwrites those two files.
- **Run `xcodegen generate` and commit the project whenever you add, move or delete a
  source file.** CI builds the committed project and does not regenerate it.
- **Keep the working tree clean between tasks.** The pre-commit hook stages every
  modified tracked file.
- **Do not skip, disable or weaken a test or a lint rule to get a green build.** If a test
  fails, find out why.
- **Do not raise the deployment target or the Swift language mode.**
- **Stay inside the task.** If you find something else worth fixing, add it to a
  "Follow-up Findings" section at the end of the spec and carry on.

## Verifying your work

A task is done when it has been built and exercised, not when the code looks right.

- After every task: build the `CareKeeper` scheme (this compiles the watch app too), run
  `CareKeeperTests`, and run `swiftformat --lint .` and `swiftlint --strict`.
- For anything visible, run it in a simulator and look. Use an iPhone simulator to confirm
  nothing changed there, and an iPad simulator for the new layout. From Phase 3, also
  build and run the Mac Catalyst variant.
- The spec has a section "Not yet verified" and one called "Suspected existing bug". Treat
  both as questions to answer by running the app, and record the answers in the spec.
- Some things cannot be checked without real devices: CloudKit sharing, push
  notifications, reminders. Say plainly which checks you could not run. Do not describe
  something as working because it compiled.

## Bookkeeping

Follow the convention the other specs in `technical/specs/` use, described at the end of
the spec's "Build, lint and process" section: claim a task in the spec, work on an
`impl/<slug>` branch, merge it back into the working branch, then mark it complete with a
`result:` line stating what you built and ran.

Do not push, merge to the default branch, or open a pull request unless the owner asks.

## When to stop and ask

- The baseline build or tests are not green.
- The spec contradicts what the compiler or the running app shows.
- A task cannot be done without touching the watch beyond the one named exception,
  existing `Shared/` code, or the CloudKit schema.
- A fix for one of the "Expected trouble" items would change how something is presented
  on iPhone.
- You have reached the end of a phase.

## What to report at the end of each phase

Lead with whether the phase is complete. Then, in plain sentences: what now works and how
you checked it; what you could not check and why; anything in the spec that turned out to
be wrong; and the tasks waiting on the owner, with what you prepared for each.
