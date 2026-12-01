# Poca progress and next steps

Updated: 2026-12-01

## Current state

Stages 1 and 2 of the plan are in place (see `README.md` for what they do):

- Stage 1: the CEF Views (Alloy style) window with tabs, url field, bookmarks, reload and box; the keys; `poca://home`,
  `poca://box`, `poca://blocked`. The localhost guard (OnBeforeBrowse, OnBeforeResourceLoad, popups as tabs, downloads
  refused) with a proxy `127.0.0.1:1` and a `<-loopback>` bypass as a second wall, because WebSocket bypasses the resource
  handler. No history: in-memory request contexts, the cache directory under `$XDG_RUNTIME_DIR` removed on exit (and a
  killed run's leftovers removed on the next start), logging off, `RLIMIT_CORE=0` and `PR_SET_DUMPABLE=0`.
- Stage 2: box starts and stops the programs in `~/.config/poca/box.json` (grey when a port is in use by something else,
  setsid, TERM then KILL after 10 s, closing the window stops what Poca started).
- Stage 3 on the tezcatl side: `nix/t` starts tezcatl alone (pages `:4001`, relay `:4100`) in the foreground and opens no
  browser; emacs-vent and Xipe Totec are separate rows of box. tezcatl keeps its saved skins, blocks, pane sizes, matrix
  colours, bookmarks and kill ring in files (`~/.local/state/tezcatl/work/store/`, its D-store) instead of localStorage,
  which Poca would lose on every close. Both are committed in tezcatl (`4949ca2`).
- Stage 4, first step: the authentication test pattern. Poca makes a secret per run, hands it to `"auth"`
  rows in `POCA_SECRET` and adds `X-Poca-Secret` to requests from the person or from a page of the same row (README,
  "Authentication"). CEF gives navigations no initiator (`null`), so the window records who opens each tab and when the
  person uses the url field; a navigation otherwise comes from the page it leaves; CEF makes a new handler for each
  redirect hop, and a hop keeps the secret only when the previous one carried it. `test/auth-app/server.py` says OK / NG;
  `test/e2e_auth.mjs` checks 25 cases (all ok, run twice). Committed as `cef99ea`.
- Stage 4, second step: WebSockets through a one-shot ticket. auth-test has `/ticket` (only with the
  secret) and `/ws?ticket=` (one handshake, `--ticket-ttl` seconds, default 10; its page shows WS OK / WS NG). Poca is
  unchanged. The E2E now checks 39 cases (used, expired, made-up and missing tickets; control and anything outside
  Poca cannot get one; no ticket in the logs), all ok, run twice.

- Windows (2026-10-22, for tezcatl's tabs and windows): one Poca has several windows sharing one Client and one request
  context. `window.open` with features and a shift-click open a window, everything else a tab; a window keeps who opened
  it for the secret, as a tab does; `Ctrl+N` opens one with `poca://home`; Poca ends with its last window.
  CEF makes the popup and Poca places its view (so `window.open` returns the window, and Chromium's pop-up blocker refuses
  one with no user gesture). `test/e2e_window.mjs` checks 22 cases (all ok, run twice), and `test/e2e_auth.mjs` is still
  all ok. tezcatl's `test/e2e/poca_gate.mjs` checks a window its frame opens (`open input window`) reaching the relay.

- Split view (2026-10-24, crux's idea for tezcatl's frames side by side): two tabs shown 1:1 (`Ctrl+Shift+S` picks the
  one beside the active tab; `Ctrl+Shift+X` puts another in the active side's place, or swaps the sides; picking in the strip
  with ← → Enter / Escape or a click), and moving a tab in the strip (`Ctrl+Shift+PageUp` / `PageDown`). The content panel
  is a horizontal box layout whose hidden views take no room. `test/e2e_split.mjs` checks 8 cases on Xvfb (all ok), and
  `test/e2e_auth.mjs` is still all ok with this build (on Xvfb, with `--no-first-run`). Built in `build-dev/` (not tracked,
  in `.git/info/exclude`) so that the running Poca's `build/Release/poca` stayed as it was. Not committed yet.
  On tezcatl's side the frames come together through the dock (D-bridge): a frame's dock sends to another frame with
  `;i f`.

This machine's `~/.config/poca/box.json` has four rows: tezcatl (4001, 4100), emacs (4000), xipe (4200), all through Nix,
and auth-test (4300, `"auth": true`); `bookmarks.json` has tezcatl and auth-test. The files before auth-test was added
are kept beside them as `*.bak-2026-10-19-auth`.

## Verified

- By the agent, over CDP and XTest: the window, tabs and keys; the guard (outside URLs, subresources, WebSocket, popups,
  downloads); nothing left in the cache directory after exit.
- By crux (2026-10-19): Poca started from the application list → box starts tezcatl, emacs and xipe → the bookmark opens
  tezcatl → closing Poca stops all three; the rows turn back and the pages become unreachable.
- An earlier failure to stop was not Poca's: an old `t -d` had left a relay, Emacs and Xipe Totec running, so box saw their
  ports in use and treated the rows as not started by Poca.

Two core dumps from crashes before the fixes remain in `/var/lib/systemd/coredump` (removing them needs root).

## Next work

0. crux to check in the real Poca: `Ctrl+N`, closing one window of several, and a window tezcatl opens (`M-w` in the
   launcher) working against the relay.

1. Done (crux, 2026-10-19): the checks the E2E cannot reach (the window's own views): in Poca, the url field to
   `127.0.0.1:4300` (OK, also while another page is shown), the reload button and Ctrl+R on it (OK); in Brave,
   `http://127.0.0.1:4300/` (NG).
2. Done (crux, 2026-10-19): auth-test opened from Poca shows WS OK; in Brave it shows WS NG.
3. Stage 4 with tezcatl (done, tezcatl `9274d1e`, its D-poca-secret; crux checked it in Poca and Brave): the relay's middleware `SecretGate`
   (HTTP needs `X-Poca-Secret`, a browser's WebSocket a ticket from `/ticket`, a WebSocket without `Origin` — Xipe
   Totec's `/lsp` — passes), `lib/core/ticket.js` before the four WebSockets. Without `POCA_SECRET` the relay does not
   start unless `t --no-auth`. Xipe Totec unchanged. Found in Poca: the header is added before Chromium's CORS check, so a fetch to
   another port of the row (`:4001` → `:4100`) is preflighted for `X-Poca-Secret`; the relay now answers preflights itself.
   Poca's own E2E (same-origin auth-test) does not cover that; tezcatl's `test/e2e/poca_gate.mjs` drives a test Poca. This machine's tezcatl row of `box.json` has `"auth": true` (the file
   before: `box.json.bak-2026-10-19-tezcatl-auth`).
4. Poca does not stop what it started when it is killed by a signal (TERM, logout); only closing the window does.
5. The Nix-free versions of tezcatl, xipe_totec, emacs-vent and embody come last; box's rows then call them instead of
   `nix develop`.

6. **Poca builds with Nix (2026-12-01).** This repository (`poca`) is Poca with Nix; the build without Nix is the repository
   `poca_without_nix` (on this machine `~/my_app_no_nix/poca/`; here `~/my_app/poca_pre/`). `flake.nix` builds Poca against nixpkgs'
   `cef-binary` with its source swapped for the distribution `CMakeLists.txt` names (`POCA_CEF_DIST`, now 152.0.14): the
   flake reads that line, so a build with Nix and one without are against the same CEF. The pinned nixpkgs (`6201e203`,
   the same as tezcatl's) carries 142.0.10 only, so the override is needed.
   - The **minimal** archive is used: it has `cmake/`, `include/`, `libcef_dll/`, `Release/`, `Resources/` (all Poca
     needs); the standard one adds `Debug/` and `tests/` (about 2 GB). nixpkgs' installPhase patches `libEGL.so` /
     `libGLESv2.so`, which CEF 152 no longer ships; the flake skips a file that is not there.
   - The package copies `poca` and `poca_resources/` only; CEF's files are symlinks into `cef-binary` (one 1.4 GB
     `libcef.so`, not two). Together about 1.9 GB in the store.
   - Checked: `nix build`, then `test/e2e_auth.mjs` with `POCA=result/bin/poca` on a display of its own (Xvfb): all ok.
   - **The GPU outside NixOS (2026-12-02).** The first package drew on the CPU on Arch: libglvnd (in `libcef.so`'s
     RUNPATH) looks for a driver only in `/run/opengl-driver`, ANGLE failed (`glXQueryExtensionsString returned NULL`),
     the GPU process ran with `--use-gl=disabled` and the renderers with `--disable-gpu-compositing`, and typing in
     Tezcatl lagged. Now `bin/poca` is a launcher that, when `/run/opengl-driver/lib` is missing, adds nixpkgs' Mesa to
     `LD_LIBRARY_PATH` (only that is needed) and keeps the given value in `POCA_ORIG_LD_LIBRARY_PATH` (`=value`, or empty
     when unset); `src/programs.cc` gives box's programs the old value and drops `POCA_ORIG_*`. Checked on this machine
     (Intel UHD 770): `SystemInfo.getInfo` over CDP says gpu_compositing / rasterization / webgl enabled, ANGLE on Mesa
     26.0.3 — the same as the build without Nix (on Arch's Mesa); `test/e2e_auth.mjs` (now also checking
     `LD_LIBRARY_PATH` in box's programs) all ok. NVIDIA's own driver is not covered (stays on the CPU).
   - **The input method (2026-12-02).** With the GPU fixed, typing Japanese in Tezcatl still went wrong: nothing shown
     while composing, the caret not moving, the text appearing only on commit, stray Latin letters. `libcef.so` loads
     nixpkgs' GTK 3 (its RUNPATH), whose IM modules have no fcitx5 (Arch's `im-fcitx5.so` is for Arch's GTK, which it
     does not see), so with `GTK_IM_MODULE=fcitx` GTK fell back to XIM. Now the flake builds a module list
     (`imModules`: GTK's own modules + nixpkgs' fcitx5-gtk without its GTK 4 module, which alone would bring ~500 MB) and
     the launcher sets `GTK_IM_MODULE_FILE` to it, always (the list must be of the GTK `libcef.so` loads), with the given
     value in `POCA_ORIG_GTK_IM_MODULE_FILE` for box's programs. About 1 MB more in the store. IBus not covered (~750 MB
     more). Checked on Xvfb with a private D-Bus session: with `LD_DEBUG=files`, the old package loads `im-xim.so` once
     a text field has focus and the new one `im-fcitx5.so` + `libFcitx5GClient`; `test/e2e_auth.mjs` (now also checking
     that box's programs get no `GTK_IM_MODULE_FILE` when Poca was given none) 42 ok. Typing with the real fcitx5 + Mozc
     is crux's check after `nix profile upgrade poca` and a restart.
   - Changing `POCA_CEF_DIST` makes the hash in `flake.nix` fail: give it anew (`nix store prefetch-file <url>`).
   - Still open: box's rows calling Nix builds instead of `nix develop` (Possibility B: one flake pulling the sibling
     repos together), and whether `tezcatlipoca` gets a Nix variant again (Possibility A).
   - **Possibility C — drop `~/my_app_no_nix/` on this machine (crux's idea, 2026-12-01; important).** Idea only — do
     not delete yet. Preconditions: (1) the Nix path works end to end (box rows switched over); (2) everything here is
     safely in its git remotes, since deleting is only recoverable by re-clone — this includes `poca` and `zoozve`, and
     this `PROGRESS.md` (keep it committed/pushed or moved first). Removal is per-machine.

## Known limitations

- **Memory pressure when another browser runs alongside Poca.** Poca is CEF (a full Chromium), so running it together with a
  second browser (a dev's Brave/Chrome) means two Chromium instances resident at once. On 2026-11-29, during Xipe Totec threat
  testing (another conversation), a tool session died at the exact second a Xipe Totec evaluation REPL booted, while an ordinary
  browser was also open; memory pressure from CEF + the browser together is the most likely cause (not confirmed; no kernel OOM
  record survived). Not fixed: lowering Poca's own footprint would be a Poca redesign, outside the thin-and-light scope. Recorded
  so the trade-off is explicit — using a separate browser beside Poca costs memory, and a heavy moment (a REPL boot, a big page)
  can tip a loaded machine. Workarounds: close the other browser during heavy runs, or give the machine more RAM.
