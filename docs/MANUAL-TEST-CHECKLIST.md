# Manual test checklists

Two checklists: the **JellyPop MVP** (added in SESSION-017) and the **Rust physics backend** in the Jelly Lab (below it).

**Since SESSION-017 the main scene is the game**, so `export_apk.ps1 -Kind game` and `export_windows.ps1` build the JellyPop MVP. Run the lab checks on the desktop with `--path . res://scenes/main/jelly_lab.tscn` (or open the scene in the editor and press F6); for the lab on a phone, export from a copy whose main scene is `jelly_lab.tscn`.

# JellyPop MVP

**Status on 2026-12-03: none of these has been run by a person.** Set up as in "Set up" below (`-WorkingTree` until the change is committed). Delete `%APPDATA%\Godot\app_userdata\JellyPop\jellypop_save.cfg` on the desktop for a fresh best score.

| # | Action | Expected | Phone | Desktop |
|---|---|---|---|---|
| G1 | Start the app | Level with shelves, launcher at the bottom, hint "Drag to aim, release to shoot", score 0, a loaded jelly and a NEXT jelly | | |
| G2 | Press, drag and release in the play area, 10 times at different angles | A dotted guide follows the finger or mouse; each release shoots; the next jelly moves into the launcher | | |
| G3 | Land two equal jellies together | They merge into one bigger jelly of the next colour with a ring, "+points" and a sound; score rises | | |
| G4 | Two different jellies touching | No merge | | |
| G5 | Make two merges within 2 s (or a chain) | "COMBO x2" appears and fades; higher score | | |
| G6 | Fill the GRIP meter and tap GRIP | Button shows time and drags left; jellies get a yellow ring; shooting does nothing | | |
| G7 | During Grip, drag a jelly onto an equal one | It follows the finger, collides with others, cannot pass through a shelf; equal jellies merge | | |
| G8 | Use 3 drags, or wait 8 s | Grip ends; shooting works again | | |
| G9 | Tap II, then Resume; tap II, then Restart | Everything freezes while paused; Restart clears all jellies and resets score, combo and grip | | |
| G10 | Let a jelly sit above the red dashed line, or bury the launcher | "DANGER!" or "LAUNCHER BLOCKED!" flashes; after 3 s (4 s) Game Over with the score and best | | |
| G11 | A single high bounce through the line | No game over | | |
| G12 | Play again; quit and restart the app | Best score kept | | |
| G13 | Tap the top and bottom bars and the buttons | They never shoot or aim | | |
| G14 | Android back key; home button and return; lock the screen and unlock | Back pauses (again resumes); leaving the app pauses it; returning shows the paused game drawn correctly | | n/a |
| G15 | Rotate or resize (desktop: resize the window tall and wide) | The whole level stays visible; HUD at the screen edges | | |
| G17 | Listen from the start; pause and resume; let the game end; Play again | Music starts with the run and loops; it pauses and continues with the game; at Game Over the music stops and a falling tone plays; Play again starts the music from the beginning; shots, merges, bumps and Grip have short tones; rapid merges do not stack into a loud burst | | |
| G18 | Pause, tap "Sound: On" so it reads "Sound: Off", resume and play; quit and restart the app | Silence, including the music; the setting is kept after a restart; turning it on again brings the music back | | |
| G19 | Home button during music; return | No music while the app is in the background; it continues after Resume | | n/a |
| G16 | Play 10 minutes | Feels fun? Note anything unfair, unclear, too easy or too hard; no slow-down or crash | | |

# Rust physics backend (Jelly Lab)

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
