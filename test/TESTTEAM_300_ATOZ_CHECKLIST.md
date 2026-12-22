# Byte 3.0 A-to-Z TEST checklist (test team, 22 Dec 2026 raat, v3.0.0+300)

Rule: fix nahi, sirf pass/fail saboot ke saath. lib/ chhua nahi, sirf test/ mein
2 nayi file: yeh checklist + `testteam_300_atoz_test.dart` (loud/EQ/glass/brand).
Apu ki shart jodi gayi: har feature kaam kare, loud sound parity, equalizer,
glass effect.

## Result (saboot)

- **Full suite run 1** (`flutter test -j 2`, 100 test files, TMPDIR alag):
  **968 pass, 0 fail, "All tests passed!", EXIT=0, 12:47.**
  ⚠️ FLAKY/TREE NOTE: run ke beech dusri teams ne 14 lib files edit ki
  (glass, style, shell, theme, browse_screen, widgets, lyrics_view,
  art_background, cloud_sync, services, downloads, web_stream_fallback,
  streams, byte_handler). Kuch test purane code par, kuch naye par chale —
  isliye run 1 akela saboot nahi hai.
- **Confirmation run 2** (current tree, 17 files: naya 300 test + glass/EQ/
  volume/search/player/queue/sync/connect/download-all/quality/lyrics/liked):
  **149 pass, 2 FAIL.**
- **Run 3 + run 4** (wahi 2 file akele, `-j 1`): **9 pass, wahi 2 FAIL,
  teeno baar same.** Flaky nahi — asal regression, run 1 ke beech hue
  cloud_sync/downloads edits ke baad aaya lagta hai.

## ❌ FAIL (delivery se pehle fix zaroori)

1. **Byte Connect takeover** — `audit_227_test.dart:122`
   "active device offline: presence stale, takeover claim kaam karta hai"
   Expected: `activeOnline == false` (heartbeat 120s band), Actual: `true`.
   Matlab: active device gayab ho jaye toh bhi dusra device use online
   samajhta hai, takeover claim nahi hoga.
2. **Download All queue restore** — `audit_228_test.dart:144`
   "persisted queue app restart par restore hoke download hoti hai"
   `timed out waiting for restored done` — app restart ke baad bachi hui
   download queue restore hoke complete nahi hoti (ataki rehti hai).

## ✅ PASS (automated, run 1 + run 2)

- [x] Search + suggestion tap fill/search (search_suggestion, parse)
- [x] Play/pause, seek, speed, lock media (player, v13_playback, v143_lock_media)
- [x] Next/prev, queue, up-next, shuffle (queue, v141/v145_up_next)
- [x] Autoplay/auto-advance, no repeat-same, no skip-all (audit_221-226, player gapless)
- [x] Repeat one/all, song gap (v145_song_gap, audit_222)
- [x] Liked + like button (v144_like_button, library, cloud_sync)
- [~] Download All: enqueue/retry/rate-cap/background PASS, **queue-restore FAIL (upar #2)**
- [x] Playlist/library/history/import (library, import, v142_imports, link_import)
- [x] Lyrics sync/dual/translate (lrc, lyrics_service, v141_lyrics_sync, v143_dual)
- [x] Highest quality: iOS MP4 high, fallback order, hang recovery (audit_229, testteam_229)
- [x] Service fallback: pehli dead -> dusri baje (testteam_231 ab 4/4 PASS, pehle 1 fail tha)
- [~] Byte Connect: controller silent/transfer PASS, **offline takeover FAIL (upar #1)**
- [x] Account sync: likes/playlists/delete/conflict/offline queue (cloud_sync, v13_sync_ui)
- [x] Crossfade/automix/DJ/party/listen-together (crossfade, automix_*, dj_*, party_*)
- [x] Screens/UI render 360/390/820 light+dark (screens, widget, v121)
- [x] Web: no zoom, lite, refresh, lock icon (audit_226, v14_spotify_web)
- [x] Brand 3.0.0, credit Apurba Laskar (testteam_300_atoz, naya)

## ✅ Loud sound parity (Apu ki nayi shart) — naya test 15/15 PASS

- [x] Loud modes gentle/punchy/night/max = +2/+4/+5/+8 dB boost, comp 0..1
- [x] Loudness on: input gain +8 dB (max), limiter ON (clip nahi), threshold neeche
- [x] Volume bar: phone steps only, no saw-tooth, no snap-back (v14_volume)
- [x] Per-song normalize default ON (`normalizeVolume` default true, settings.dart:112)
- ⚠️ **PARITY GAP (code se pakda, test mein assert kiya):**
  `SoundCaps` — loudness Android ✅ desktop/Windows ✅ **iPhone ❌**;
  **web (iPhone browser) par EQ bhi ❌ loudness bhi ❌** (sound_backend.dart:44-50).
  Matlab iPhone web par Audio Lab ka loud/EQ kaam hi nahi karega — Apu ko
  "har platform same loud" chahiye toh yeh fix/build team ka kaam hai.

## ✅ Equalizer — naya test PASS

- [x] Graph EQ math: Flat = 0 dB har freq, peak node apni freq par pura boost
- [x] Bass Booster neeche >3 dB, upar ~flat; har preset 10 band, processor ko 32 band
- [x] Auto-preamp boost par negative (clip rok), classic EQ preset stretch kisi band count par
- [x] AudioLab preset -> nativeConfig gains; EQ off = saare gain 0
- [x] EQ caps: Android ✅ iPhone ✅ desktop ✅ **web ❌ (upar wala gap)**

## ✅ Glass effect — naya test PASS

- [x] LiquidGlass render: BackdropFilter blur + glass-edge bright border
- [x] Glass off (sigma 0): blur tree se gayab, solid bar (perf)
- [x] Mini-player tint par safed text 7:1 contrast har cover colour par
- [x] Light/dark tint sahi disha, glass-off = pura solid alpha 1
- [x] Default ON: glassEffects + liquidGlass dono default true (settings.dart:195-198)
- [x] Low-RAM/slow-frame par halka blur (v13_round3, run 2 mein PASS)

## Device-only (VM mein proof nahi, Apu ke device par hi hoga)

- iPhone web lock/background autoplay, lock back/next/play-pause
- Asli loudness kaan se: Android vs iPhone web vs Windows same gaana same volume
- EQ asal speaker/headphone par sunai de (Android/iPhone/Windows)
- Glass effect asal iPhone screen par smooth (scroll jank na ho)
- Do-device Byte Connect asal mein, 50+ liked background download
- Wired headphone + lyrics + Download All chalte hue stutter
- Player bitrate label asal network par, Windows installer

## Verdict

Automated A-to-Z: **968/968 run 1, lekin current tree par 2 asal FAIL**
(Connect takeover + Download queue restore) — **delivery in 2 ke saath mat karo.**
Loud/EQ/glass automated PASS, lekin **iPhone/web loud+EQ parity gap** hai.
Tree abhi bhi dusri teams edit kar rahi hain — final delivery se pehle
stable tree par full suite ek baar phir chalana zaroori hai.
