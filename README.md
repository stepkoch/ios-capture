# ios-capture

A reusable GitHub Actions workflow that builds an iOS app for the Simulator and
records scripted footage and screenshots of it. Everything runs on a GitHub macOS
runner, with no Mac, no Apple account and no signing. It works for native Swift/SwiftUI
apps, Expo apps and bare React Native apps.

For each clip, the workflow:

1. installs the app fresh,
2. copies in seed files,
3. launches the app with your launch arguments,
4. records the simulator while a [Maestro](https://maestro.mobile.dev) flow plays,
5. trims the recording to the flow's markers,
6. writes an H.264 MP4 at the size and frame rate you ask for (default 1080×1920, 30 fps).

## Use it

Add a workflow to the app's repository:

```yaml
# .github/workflows/capture.yml
name: capture
on:
  workflow_dispatch:
    inputs:
      clips:
        description: Clip ids (capture/<clip>.yaml), separated by spaces
        required: true
      app-from-run:
        description: Film the app of this earlier run instead of building (optional)
        default: ''
permissions:
  contents: read
  actions: read          # only needed for app-from-run
jobs:
  capture:
    uses: <owner>/ios-capture/.github/workflows/ios-capture.yml@<commit sha>
    with:
      clips: ${{ inputs.clips }}
      app-from-run: ${{ inputs.app-from-run }}
```

Pin a commit SHA or a tag, not `main`. The workflow runs with your repository's
token, so pin what you have read.

## Two copies, kept in sync by hand

This repository is private, and a private reusable workflow can only be called
from repositories with the same owner. So there are two identical copies:

- `fivescalegmbh/ios-capture` for the organisation's apps.
- `stepkoch/ios-capture` for apps in that personal account.

A caller uses the copy of its own owner: `<owner>` above is that owner.

**Change it in `fivescalegmbh/ios-capture` only.** Then push the same commits to
`stepkoch/ios-capture`. Never commit there directly, so both copies keep the
same history and the same commit SHAs, and a pin means the same code in both:

```sh
git clone https://github.com/fivescalegmbh/ios-capture && cd ios-capture
git remote add personal https://github.com/stepkoch/ios-capture
# … commit and push to origin as usual, then:
git push personal main           # and any tags: git push personal --tags
git ls-remote origin main; git ls-remote personal main   # the same SHA twice
```

Each copy needs, once, Settings → Actions → General → Access: "Accessible from
repositories owned by the user/organization".

### An Expo app

```yaml
    with:
      working-directory: apps/mobile
      expo: true                    # npx expo prebuild --platform ios --clean
      min-ios-sdk: '26'             # stop early on an older Xcode
      build-env: |                  # what eas.json's profile would set
        EXPO_PUBLIC_API_BASE=https://example.com
        EXPO_PUBLIC_DEMO=1
      clips: ${{ inputs.clips }}
```

Build in `Release` (the default). A Debug build of an Expo or React Native app
waits for a Metro server that isn't there. A component's `testID` is its
accessibility identifier on iOS, so a flow selects it with `id:`.

### A native app

- **Committed project:** usually nothing to set. The workflow finds the single
  `.xcworkspace` or `.xcodeproj` and runs `pod install` when there's a Podfile.
- **Several projects:** set `workspace` or `project`, and `scheme`.
- **The scheme must be shared** (Xcode: Product → Scheme → Manage Schemes →
  Shared) so it's in the repository. The workflow names the schemes it can see
  when it can't find yours.
- **Generated projects:** `pre-build: brew install xcodegen && xcodegen generate`
  (or `tuist generate`).

Unsigned simulator builds run, but capabilities that need signing (push,
CloudKit, App Groups shared with extensions) don't work at runtime. Film screens
that don't depend on them, or let a launch argument switch in demo data.

## The clips

Each clip id names files in `flows-dir` (default `capture/`, relative to
`working-directory`):

| File | What it does |
| --- | --- |
| `<clip>.yaml` | The Maestro flow. Required. |
| `<clip>.args` | Launch arguments for this clip, one per line. They're added to the `launch-args` input. Optional. |
| `<clip>.seed/` | Copied into the app's data container before launch: `Documents/…`, `Library/…`. Optional. |
| `seed/` | Used for clips that have no `<clip>.seed/`. Optional. |

A flow starts with the app already launched, so leave `launchApp` out unless
you want a relaunch. Write `appId: ${APP_ID}`: the workflow passes the built
app's bundle id, so one flow serves a test build and a store build.

```yaml
appId: ${APP_ID}
---
- assertVisible:
    id: greeting
- takeScreenshot: ios-capture-start   # the clip begins here
- tapOn:
    id: waypoint-3
- waitForAnimationToEnd
- takeScreenshot: ios-capture-end     # and ends here (optional)
```

### Markers

Use them. Maestro starts its iOS driver at the beginning of every flow, which
can take a minute or more on a hosted runner, and the recording is already
running. Without a start marker, that wait is in the clip.

- **`ios-capture-start`:** the steps before it set the scene off camera. The clip
  begins at this marker.
- **`ios-capture-end`:** the clip ends at this marker. Without it, the clip runs
  to the end of the flow.
- **No markers:** the clip starts `settle-seconds` after launch.

The workflow finds the markers by their pictures: it compares every frame of the
recording with each marker's screenshot by structural similarity (SSIM), which
tells a list scrolled by a row from the unscrolled one. Maestro writes the
screenshot files only after the flow is over, so their file times say nothing.
- **Start:** the last frame that still shows the start screenshot, just before
  the next step changes the screen. 0.3 s of that still is kept as a lead-in.
- **End:** when the screen settles on the end screenshot, plus 1 s.

So a marker should come right before a step that changes the screen. A marker
that matches no frame is reported as a warning, and the clip keeps that end
uncut.

### Launch arguments

Use them for demo state. `-key value` pairs land in `UserDefaults`, so an app
can read `UserDefaults.standard.string(forKey: "demoName")`. UIKit's own
arguments work too, such as `-AppleLanguages (de) -AppleLocale de_DE`.

### Other screenshots

Any other `takeScreenshot: <name>` in a flow is a full-resolution PNG in the
clip's folder. Every clip also gets an `end.png`.

## What a run leaves

- **`ios-capture-app` artifact:** `app.zip` (the `.app`) and `xcodebuild.log`.
  Film it again without building by passing the run's id as `app-from-run`.
  That saves the build, which is most of a run.
- **`ios-capture-clips` artifact:**
  - `<clip>.mp4` for each clip
  - `manifest.json`: per clip the file, seconds, trimmed start, size, fps,
    `motion_fps` (see below), device and iOS runtime
  - per clip a folder with screenshots, `maestro.log`, the JUnit `report.xml`,
    and on failure the raw recording and Maestro's `debug/`
- **Outputs:** `bundle-id`, and `app-run-id` (the run that holds the app).

A failed flow doesn't stop the other clips. The run goes red at the end and
names the failed clips.

## Inputs

All inputs are optional.

| Input | Default | |
| --- | --- | --- |
| `runner` | `macos-26` | A label, or a JSON array for a self-hosted Mac: `'["self-hosted","macOS"]'` |
| `timeout-minutes` | `60` | |
| `working-directory` | `.` | The app's folder |
| `xcode` | runner's default | `26.1` or `/Applications/Xcode_26.1.app` |
| `min-ios-sdk` | — | Stop early on an older iOS Simulator SDK |
| `node-version` | `22` | Used when the folder has a JS lockfile (npm, yarn, pnpm, bun) |
| `expo` | `false` | `expo prebuild --platform ios --clean` |
| `lfs` | — | Git LFS paths (`--include` patterns, comma-separated) fetched before the build |
| `pre-build` | — | A command run before the build |
| `build-env` | — | `KEY=value` lines. Not for secrets: this workflow takes none |
| `workspace`, `project`, `scheme` | found | |
| `configuration` | `Release` | |
| `app-from-run`, `app-artifact` | —, `ios-capture-app` | |
| `clips` | — | Separated by spaces or commas. Empty: build, launch and `launch.png` only (a smoke test) |
| `flows-dir` | `capture` | |
| `launch-args` | — | For every launch |
| `settle-seconds` | `5` | Between the launch and the recording |
| `device` | newest `iPhone N Pro` | By name |
| `appearance` | `light` | `light` or `dark` |
| `status-bar-time` | `9:41` | Full battery, Wi-Fi and signal, no carrier |
| `size` | `1080x1920` | |
| `fit` | `crop` | `crop` (fill, centred), `crop-top` (fill, keep the top), `pad` (whole screen, bars) |
| `pad-color` | `black` | |
| `fps` | `30` | |
| `maestro-version` | `2.14.0` | The version the self-test passes with. Empty installs the latest |
| `clips-artifact` | `ios-capture-clips` | |
| `retention-days` | `7` | |

## Smooth motion needs a real Mac

GitHub's hosted macOS runners are virtual machines without the Mac's GPU. The
simulator there can't draw animations in real time: a screen push or a scroll
arrives as a few distinct frames a second, so it looks choppy. Screens that hold
still come out crisp: screenshots, and clips where the point is what's on screen
rather than the motion.

Each clip's `motion_fps` measures this: new frames per second while something
moves. The workflow warns below 15. For smooth motion, run the same workflow on a
real Mac as a self-hosted runner (`runner: '["self-hosted","macOS"]'`).

## Cost

On a private repository, GitHub bills macOS minutes at a multiple of Linux
minutes. The build is most of a run (often 10–25 minutes for an Expo app, less
with the CocoaPods/SPM cache warm). Each clip adds about a minute.

- Build once and film many times with `app-from-run`.
- Or register a Mac you already have as a self-hosted runner and pass its labels
  as `runner`. Only for private repositories: a self-hosted runner on a public
  repository runs code from anyone's pull requests.

## This repository

`example/` is a small SwiftUI app generated by XcodeGen. `self-test.yml` lints the
workflows (actionlint with shellcheck) on every push to `main`, on Linux.

The full test is manual, because macOS minutes are billed here (a run is about
25 macOS minutes): Actions → self-test → Run workflow. It films the example app
twice, built and again from the first pass's app, then checks that the clips
are H.264, 1080×1920, 30 fps. Run it after any change to `ios-capture.yml`,
before pinning the new commit.
