# Handover

**Written:** 2026-12-06, after the repository split (SESSION-025 and its post-split addendum) and the GitHub publication.

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/BLOB-RESCUE-PROTOTYPE.md, SESSION-023, SESSION-024 and SESSION-025. Check git status, then give me a context summary. Don't implement anything until I approve.

## Git state
- `main`: `38c51d5` (post-split validation record) on top of the split commit `2b324ab` (tag `split`); its parent is `3609629` from `soft-body-exp` (tag `split-base`). History and hashes are unchanged.
- **Remote:** `origin` = `git@github.com:aniketsagar/blob-rescue.git` (https://github.com/aniketsagar/blob-rescue), a private repository. `main` and the tags `split` and `split-base` were published on 2026-12-06; `git ls-remote origin` confirmed that GitHub's `main` and tags match the local hashes [V, 2026-12-06].
- The original soft-body-exp repository at commit 3609629 is the historical source for reports and documents not included here. Its working tree keeps the owner's uncommitted files (including `SESSION-024-data/blob_audio_mix.wav`, 3.4 MB, regenerable with `run_blob_audio_check.gd`); do not develop there.
- soft-body-exp on GitHub is untouched and **not archived**: the owner keeps it on purpose for now. Archiving it needs a new owner decision.
- Sister repositories: `E:\dev\projects\jelly-physics-sandbox` (canonical physics) and `E:\dev\projects\jelly-pop` (the merge game).

## Migration status
- Stage 1 extraction approved. Post-split gates PASS with the Stage 0 counts [V, 2026-12-05]: Rust build; `cargo test` 58; import and editor load clean; `run_blob_tests.gd` 74/74 on Rust and GDScript; native 57/57. Not re-run: the windowed audio check (33/33 [R, SESSION-024]).
- Physics: frozen snapshot, hashes in `PHYSICS_VERSION.md`, identical to `3609629` and the other two repositories. Do not edit it here. The JellyPop game base is a frozen copy too.
- GitHub publication done (see Git state). Waiting for separate approval: any Android export or install.

## Where we are
- **Blob Rescue** (`scenes/main/blob_rescue.tscn`, the main scene), playable prototype:
  - gameplay (SESSION-023): a static material-grid blob with 3 babies inside; bombs carve permanent openings, and babies fall into the safe zone; a bomb touching a baby, or a blast within 14 px of its edge, fails the level; rescuing every baby wins;
  - audio (SESSION-024, `BlobSfx extends GameSfx`): the music loops through win, failure and Restart (jumps back at 101.9 s); five effects synthesised in code (launch, explosion, rescue, death, win); independent Music and SFX toggles, on at start, not saved; a `BlobRescue` limiter bus (ceiling −1 dBFS) only while the scene runs; every level is an export on the `Sfx` node;
  - on the M52: release APK from `c0032c8` installed as `com.jellypop.blobrescue.release`; it starts on Rust with no errors, the HUD renders, Android reports its audio player started [R, SESSION-024 §13].

## Next steps
1. **Owner, listening:** the WAVs in `docs/session-log/reports/SESSION-024-data/` (launch, explosion, rescue, death, win), then the game on desktop and on the phone's speaker. Approve the sounds or ask for changes; to tune levels, use the `Sfx` node's `*_volume_db` exports.
2. **Owner, playing on the M52:** is the dig-and-rescue loop fun? Tunables are on the scene root: `explosion_radius`, `explosion_damage`, `baby_kill_distance`, `baby_count` and the blob size.
3. **Owner decisions** (SESSION-023 §9): should blasts push babies, and should side openings free them? Should bombs be smaller than babies? Is the static blob's look good enough? Should the music dip under the win jingle? Should the game area fill the phone's tall screen better?

## Known issues (to decide, not fixed)
- The blob never moves; the fluid look comes only from the shader, and the outline is wavy at the 16 px cell size.
- Side openings don't free babies, blasts don't push them, and bombs are the same size as babies.
- Firing while a baby falls can kill it.
- The music is a song with a fade-out ending, not a seamless loop; the wrap goes from the fade to the intro.
- On the phone's tall screen the game area sits low, with a wide empty band under the top bar.
- None of the sounds has been approved by ear yet.
- **Exit warning:** intermittent "ObjectDB instances leaked at exit" on windowed exits.

## Gotchas
- **Build the native library first:** `pwsh rust/build.ps1` (add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone). Not in git: `rust/target`, `bin/windows`, `bin/android`. This repository has **no Android libraries yet** (only the Windows DLLs were built at the split); `export_apk.ps1` stops until they are built.
- **Rust library load:** with several Godot processes running, an import can log "Failed to open `~jelly_physics.debug.dll`" (Windows file-copy collision). Rerun; check for `SoftBodyWorld: physics backend = rust`.
- **Tests:** `run_blob_tests.gd` takes `-- physics=rust|gdscript`. Headless runs count sound events but play nothing; real audio needs the windowed `run_blob_audio_check.gd -- <out_dir>` (needs an audio device). Windowed scripts can hang; run them under `timeout`.
- **Audio analysis:** `ffmpeg` (in `C:\work\ffmpeg\bin`) with `ebur128` and `volumedetect` measures loudness and peaks; `silencedetect` finds gaps.
- **Test input:** pointer events at world y ≥ 770 (under the HUD's bottom bar) never reach the game.
- **Scratch scripts:** keep them out of `res://` or rename them to `.gd.txt` (copies live in `SESSION-0xx-data/`). `docs/` has a `.gdignore`, so files there aren't imported.
- **APKs:** `pwsh tests/android/export_apk.ps1 -OutDir <absolute empty folder> [-WorkingTree]`; package `com.jellypop.blobrescue` (installs next to JellyPop, over the existing Blob Rescue app).
- **adb:** not on PATH. Use `E:\Android\Sdk\platform-tools\adb.exe`.
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; use the `..._console.exe` inside it.
- **Tools:** GitHub CLI (`gh` 2.106.1) is installed for all users in `C:\Program Files\GitHub CLI\` but not logged in yet (`gh auth login`); until then, open pull requests in the browser. `git push` over SSH works.
- **Docs:** LF line endings. Session reports are append-only (addenda go at the end).

## Machine and phone state
- **Toolchain:** Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865`, Rust target `aarch64-linux-android`.
- **Phone (M52):** `com.jellypop.blobrescue.release` (from `c0032c8`; APKs in `soft-body-exp\build\blob-rescue-c0032c8\apk\`). Nothing was installed or changed by the split.
- **Godot user data:** `%APPDATA%\Godot\app_userdata\Blob Rescue\` (new with the split; before it, Blob Rescue used the `JellyPop` folder).
