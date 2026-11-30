# Manual test checklist: Rust physics backend

For the checks that need a person. **Status on 2026-12-01: none of these has been run.** Automated tests, synthetic input events and screenshots are not a substitute.

## Set up

```powershell
pwsh rust/build.ps1 -Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865
# Phone: a release test build. It installs beside any other JellyPop app.
pwsh tests/android/export_apk.ps1 -Kind game -OutDir C:\temp\jp-game
E:\Android\Sdk\platform-tools\adb.exe install -r C:\temp\jp-game\apk\jellypop-game-release.apk
# Desktop:
pwsh tests/export_windows.ps1 -OutDir C:\temp\jp-win ; C:\temp\jp-win\build\jellypop.exe
```

The line at the bottom of the screen must end its physics time with **(rust)**. To compare feel on the desktop, start with `-- physics=gdscript`; on the phone there is no switch in the APK.

## Checks

| # | Action | Expected | Phone | Desktop |
|---|---|---|---|---|
| 1 | Start the app | Opens without crash; HUD shows (rust) | | |
| 2 | Normal play for 2 minutes: spawn, drag, fling | Feels as before; no jelly passes through another or a wall | | |
| 3 | Fast dragging: whip one jelly around hard | No explosion, no jelly lost | | |
| 4 | Repeated collisions: throw jellies at each other 20 times | Nothing stays tangled | | |
| 5 | Dense pile: spawn until refused (16) | Pile settles; extra spawns refused | | |
| 6 | Drag the bottom jelly out of the dense pile | Others separate cleanly afterwards | | |
| 7 | Reset during a drag | One jelly at the start position | | |
| 8 | Pause, wait, resume | State unchanged while paused; continues smoothly | | |
| 9 | Home button, wait 30 s, return | Same scene, still responsive, drawn correctly | | n/a |
| 10 | Lock the screen, wait 30 s, unlock | Same as 9; no blank or stale jellies | | n/a |
| 11 | Touch: drag with one finger; lift mid-motion | Follows the finger; keeps its speed | | n/a |
| 12 | Touch the buttons (Spawn, Reset, Debug, Pause) | Each works once per tap | | |
| 13 | Notification shade or incoming call during a drag | No stuck grab afterwards | | n/a |
| 14 | Debug overlay on while dragging | Overlay follows the jellies | | |
| 15 | Play for 15 minutes | No slow-down beyond the phone warming up; no crash | | |

Record for each: PASS, FAIL (what happened) or NOT RUN, the date, the build's commit (printed by the export script) and the device.
