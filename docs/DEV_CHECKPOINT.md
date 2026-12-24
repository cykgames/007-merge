# 007-merge dev checkpoint (2026-11-15)

Status: prototype (playable core verified on device; audit + release pending)

## Author credit + handoff README (2026-11-15 ~22:00, user instruction)

- User: "把自己做的遊戲裡面加上作者(botxx), 然後再寫上 readme 說明遊戲內容及
  設計來源等必要知訊，以便其它 agent 接手除錯". Scope = this game (cykbot6's
  solo production); 001-parkour belongs to another bot, untouched.
- scenes/main.tscn: added UI/Hud/AuthorLabel (bottom strip y1266-1280, font 12,
  alpha 0.4, "cykgames 007 · 作者 cykbot6") and UI/GameOver/Box/VBox/CreditLabel
  (font 16, "作者 cykbot6 · 改編自 jlake/merge-fruits（MIT）").
- README.md rewritten as handoff doc: mechanics+numbers, controls, sources &
  licenses, architecture/file map, build/test commands, gotchas, open polish,
  evidence locations, publish discipline.
- NOTICE.md: modifier named cykbot6 explicitly + new modification bullets.
- App identity unchanged (no config/name edit) → installed APKs unaffected;
  credit ships with next APK build.
- Verified: headless smoke PASS (score=234, gameover_visible=true, best=238);
  shot.tscn regenerated tests/shot{,_over}.png — both credits visible, no
  overlap/clipping/tofu (native vision check). Evidence copies: cykbot6
  workspace artifacts/007_author_shot{,_over}.png.

## Renumber 003 → 007 (2026-11-15 ~21:15, user instruction)

- Serial 003 collided: catalog 003 = 003-shmup (Space Shooter); local dirs
  003-outpost / 003-shooter also claimed 003. User picked 007.
- Verified free: GitHub org repos = 001..006 + .github (API list),
  cykgames/007-merge = 404; no local 007-* dir before rename.
- Local dir renamed 003-merge → 007-merge. NO remote repo existed yet
  (repo creation still awaits user consent) → nothing to rename on GitHub.
- Early commit messages keep "003-merge:" prefix (history preserved; hashes
  1ae3ca1/b3ba441 stable so lessons/plan evidence refs remain valid).
- Workspace evidence screenshots keep pre-rename names:
  artifacts/003_device{,2,3}.png, artifacts/003_a57_install.png.
- App identity unchanged: config/name "Fruit Merge", Android package
  com.cykgames.fruitmerge → A54/A57 keep the installed APK, no reinstall.

## What this is

Suika-like fruit merge puzzle, solo-produced by cykbot6 per user direction
("one agent, one independent production; pick one yourself"). Base:
jlake/merge-fruits (MIT), fresh git history, attribution in NOTICE.md.
Design ref studied: Checkroth/yokai-suika (MIT, no code copied).

## Verified (evidence)

- Headless smoke (Godot 4.7.2): autoloads, shake/rainbow/hammer costs,
  merge scoring, codex unlock, death-line 2.2s game-over, best score persist.
- Desktop screenshots: docs/screenshots/{gameplay,game_over}.png — zh-Hant
  fully renders (ZCOOL KuaiLe; its zero glyph is a rounded box, NOT tofu).
- Android: build/007-merge.apk (29.7MB, arm64-v8a only, debug-signed per 001
  precedent), installed A54 (<DEVICE_SERIAL>, USB). Portrait full-screen after
  `display/window/handheld/orientation=1`. Two adb taps dropped two fruits;
  preview + aim guide follow touch. Screenshots: cykbot6 workspace
  artifacts/003_device{,2,3}.png (pre-rename names).
- A57 (SM_A576B, WiFi <LAN_IP>:5555) installed + launched 2026-11-15:
  zh-Hant renders, gameplay live; 16:9 letterbox bars on 19.5:9 screen =
  known polish item. Screenshot: cykbot6 artifacts/003_a57_install.png.

## Build / test commands

```
set GODOT=%USERPROFILE%\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe
%GODOT% --headless --path . --import          # first time / after asset changes
%GODOT% --headless --path . res://tests/smoke.tscn
%GODOT% --path . res://tests/shot.tscn --resolution 720x1280
%GODOT% --headless --path . --export-debug "Android" build/007-merge.apk
```

## Gotchas (also in cykagent6 docs/lessons.md)

- Godot 4.7 ignores preset `screen/orientation`; use project setting
  `display/window/handheld/orientation` (1=portrait).
- Fresh project copy needs `--headless --import` before headless tests.
- Android export requires `import_etc2_astc=true`.
- Release export needs a keystore; use `--export-debug` (001 precedent).

## Open / next

1. Subagent audits (correctness + edge), 2 consecutive passes.
2. Catalog row in cykgames-org profile/README.md as 007 (genre: puzzle).
3. Repo creation (new_game.py now computes serial 007) + push: AWAIT USER CONSENT.
4. Polish candidates: drag-release drop UX, fill letterbox bars with backdrop,
   Web export font fallback (SystemFont names are desktop-only; embedded
   ZCOOL covers common hanzi, rare zh-Hant glyphs may tofu on Web).
5. Privacy scrub before first push (own commits only; upstream not imported).

## Audio replacement pass (2026-12-19, games_audio)

Procedural sine-wave synth replaced with real CC0 assets (commit `f68ce19`, not pushed):
- **BGM**: 1 chill loop (lost-in-the-meadows, OGG 45s mono 32k) added via sfx.gd BGM player.
- **SFX**: 6 Kenney CC0 (drop/merge/combo/pop/unlock/game_over); merge/combo use pitch_scale to keep the "bigger = lower / combo = higher" feel.
- **API preserved**: prewarm()/play_*/stop_all/muted unchanged -> game.gd untouched; w6_polish_test cache threshold adapted 16 -> 6 (streaming design), invariants kept.
- **Credits**: CREDITS.md 1 BGM + 6 SFX with URL + license + download date.
- **APK**: 28.35 -> 28.54 MB (+0.20 MB, within +3 MB budget).

## Tap-to-drop gesture (2026-12-23, user report)

User: "改成手壓住後有滑動，就不要掉水果，點擊一下（手要有離開）才掉水果".
Before: `_unhandled_input` dropped on mouse-button PRESS, so every touch that
aimed by sliding also dropped.

- scripts/game.gd: pointer state (`_pointer_down/_pointer_drag/_pointer_press_pos`)
  + `TAP_SLOP = 20.0` (viewport px). Press arms; MouseMotion past slop latches
  `_pointer_drag`; release drops only if not dragged AND release is within
  slop of press. Drag releases never drop (lift, then tap). `_do_tap()` keeps
  the armed-hammer path (tap swings, slide keeps it armed). `_game_over()`
  clears the pointer state. Keyboard (Space/1/2/3/Esc/R) unchanged.
- tests/test_tap_drop.gd/.tscn (new, headless): 16/16 PASS — slide no-drop,
  slide-back-to-start no-drop, release-far no-drop, clean tap drops 1,
  sub-slop jitter drops, slide-then-tap drops, right button ignored,
  hammer slide keeps armed / tap swings.
- Regression: smoke PASS (score=73, gameover_visible=true, best>0),
  tools/w6_polish_test PASS 109 checks, no script errors.
- APK re-exported to build/007-merge.apk (same package com.cykgames.fruitmerge).

## VFX pass 2 — characters & scenes (2026-12-24)

Visual-only pass: fruits read as glossy 3D spheres, backdrop gains depth.
No gameplay/collision/HUD/audio/save changes; zero new nodes (draw calls +
cached textures only), so pool/alloc budgets are untouched.

- scripts/fruit_art.gd: `grad_texture(base)` — per-colour cached 128x128
  glossy-sphere texture (radial gradient highlight top-left -> dark
  bottom-right, specular blob, rim-light arc, edge falloff + bottom-right
  occlusion). New part flag `grad` (`_cg`) renders body fills through it;
  flat "lightened inner disc" parts removed from all 12 tiers + wild.
- scripts/fruit_skin.gd: rim pass upgraded — thin dark outline ring,
  brighter upper-left rim-light arc, cool bounce arc lower-right, soft
  inner contact-shadow arc at the bottom. Faces untouched/readable.
- scripts/fruit.gd: `_draw()` contact shadow — shared kit `fx/shadow.png`
  blob under each fruit, counter-rotated to stay world-down. No extra node.
- scripts/backdrop.gd: seeded star field (46 stars, twinkle + 4-point
  sparkle on 6), 3 drifting fog/glow bands, breathing parallax halo, jar
  glass sheen (edge highlight columns, top rim + floor catch-light, two
  diagonal reflection strokes). All pure draw calls.
- fx/glow_fx.gd: fixed `DEPTH_DRAW_NEVER` -> `DEPTH_DRAW_DISABLED`
  (invalid enum in Godot 4.7.2; kit did not compile before this pass).
- tools/shot_vfx.gd: optional user arg overrides output filename
  (`-- vfx2_shot.png`); default unchanged.

Verification (all RC=0): test_core MERGE_TEST_PASS (12), test_tap_drop
TEST_TAP_DROP PASS (16), w6_polish_test W6_PASS checks=109 FAILS=0,
audio_assets_test AUDIO_PASS, smoke score=277 gameover_visible=true,
headless boot of scenes/main.tscn with zero ERROR lines.
Screenshot build/vfx2_shot.png inspected vs build/vfx_shot.png: fruits now
glossy spheres with specular + rim + contact shadow, faces still readable,
backdrop has stars/fog/jar sheen.
