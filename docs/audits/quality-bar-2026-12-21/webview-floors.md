<!-- docs/audits/quality-bar-2026-12-21/webview-floors.md -->

# Raising the app windows' engine floors (2026-12-22)

The maintainer decided on 2026-12-22: option 1, WebView2 99, macOS 12.3 and
WebKitGTK 2.36, in the release after v1.3 ([decision](../../memory/maintainer-decisions.md)).
The plan is at the end. The app windows run in the operating system's WebView, whose declared floors predate `@layer`
([inventory](inventory.md), « Oldest WebView engines »).

## What each floor would have to become

| Driver  | Today            | For `@layer`       | For `color-mix()` and `oklch()` too |
| ------- | ---------------- | ------------------ | ----------------------------------- |
| Windows | WebView2 87      | 99 (March 2022)    | 111 (March 2023)                    |
| macOS   | 11.0 (Safari 14) | 12.3 (Safari 15.4) | 13.1 (Safari 16.2)                  |
| Linux   | WebKitGTK 2.32   | 2.36 (March 2022)  | 2.40 (March 2023)                   |

`@layer` came with Chromium 99 and Safari 15.4 ([caniuse][1]). The
WebKitGTK rows are derived from its WebKit revision (2.36 carries 614.1.6,
Safari 15.4 is 613.1.17) and its release dates, not from a release note.

## Who would be lost

- **Windows: practically nobody.** The runtime updates itself; it stays old only
  when an administrator turns updates off or the machine is offline
  ([Microsoft, 2 October 2026][2]). Even Windows 7 and 8.1 stopped at 109
  ([Microsoft, December 2022][3]), above 99 but below 111. The window already
  refuses an old runtime with a message that says how to update.
- **macOS: the Macs on 11, and on 12.0 to 12.2.** Homebrew counted, from
  22 November to 22 December 2026, 0.15 % of its installs on macOS 11 and
  0.93 % on macOS 12 ([Homebrew][4]); 1.06 % ran macOS 13. Its users are
  developers, who update more than most, so the real share is higher; nothing we
  hold measures it, since the app sends no telemetry. An app keeps the WebKit
  of the system: macOS 11 stops at Safari 14.1's and 12.3 brings 15.4's
  ([Tauri, 6 December 2026][5]). A newer Safari does not help, as a
  Monterey user with Safari 17.6 showed ([one developer's account, 24 September
  2026][6]). A Mac on 12.0 to 12.2 can install a later 12; one held at 11 by its
  hardware is lost, unless the last release that supports it stays available.
- **Linux: nobody on a supported distribution.** The windows need the 4.1 API.
  Debian 12 ships 2.50.6 and Debian 13 at least 2.52.6 ([Debian][7]); Ubuntu
  22.04 started at 2.36 ([Tauri][5]).

## What it would bring

- An explicit order of layers in the 1,487 rules of the app windows that sit
  outside one, so the reader's preferences win without the 20 `!important` of
  `theme.css`, and most of the 29 others.
- `:where()`, `:is()`, `dialog` and `:has()` (Chromium 105, still above 99) no
  longer fall back in silence: the 44 px targets and the Studio's reading
  settings hold on every engine we accept.
- With the higher step only: `color-mix()` in the Studio, and a scale the
  browser could derive itself. The generated hex values work today, so that
  step brings little.

## What the floors still break

Fixed in this pass: see the inventory. Left, because only a floor or a rewrite
answers it: on macOS 11 the Studio's « Paste a layout… » cannot open, since
`dialog.showModal()` came with Safari 15.4.

## The options it was chosen from

1. **WebView2 99, macOS 12.3, WebKitGTK 2.36.** The measured cost is about
   0.15 % of Homebrew's Macs, plus those on an unpatched macOS 12. Recommended
   if one more release for macOS 11 can be left available.
2. **Windows and Linux only.** Costs nobody, but the sheets are shared, so
   `@layer` stays unusable: it only makes the two floors honest.
3. **Keep the floors.** The windows stay unlayered and the 49 `!important`
   mostly stay. The new gate keeps the scripts running on them.

## The plan

### In v1.3: keep a macOS 11 Mac on v1.3

Today nothing would. Read from the code on 2026-12-22, on a Mac below 12.3:

- The automatic check, the About row and the update window take the channel's
  newest release from GitHub and never compare its floor with the system
  (`updater/engine/auto_check.lua`): they would offer the next release for ever.
- The Versions window downloads and installs any release it lists
  (`updater/engine/release_installer.lua`) without reading the new app's
  `LSMinimumSystemVersion`: macOS would refuse to open what it installed.
- The appcast holds one item, names no minimum system, and each release
  overwrites it (`tools/build/macos-release-publication.cjs`).

The first two run in the installed version, so they can only be fixed in v1.3:

1. The installer refuses, before replacing anything, an app whose
   `LSMinimumSystemVersion` is above the running macOS, and says so.
2. Each release publishes its minimum macOS where the check already reads, and
   the check, the About row and both windows offer the newest release this Mac can
   run. A release that names none counts as macOS 11.
3. The appcast item carries `sparkle:minimumSystemVersion`, taken from the same
   single constant. Sparkle 2 filters such an item out before it picks one
   ([SUAppcastDriver.m][8]).

Regression tests: a macOS 11 host offered nothing above v1.3, a macOS 12.3 host
offered the newest, and an app above the host's system refused with the installed
one untouched. If v1.3 ships without this, a macOS 11 user has to refuse each
offer by hand.

### In the next release: raise the floors, one commit each

1. **macOS 12.3.** `LSMinimumSystemVersion` and the compile target
   (`tools/build/build_macos_app.sh`), `Package.swift`, the cask's
   `:big_sur`, the curl floor (`core/network/adapters/system_curl.lua`) and the
   generated README and site texts. The cask can only name a macOS release, so
   it says Monterey and the app itself refuses 12.0 to 12.2. The channel's
   appcast keeps the v1.3 item beside the new one, for a Mac that skipped v1.3.
2. **WebView2 99.** `WEBVIEW_MIN_RUNTIME_VERSION` (`availability.ahk`) and its
   test; the refusal message already names the version.
3. **WebKitGTK 2.36.** Linux only asks for the 4.1 API today
   (`core/ui/engine/gui_stack.lua`), so an older library is not refused: add the
   version check with a reason that names the package to update.
4. **The scanner.** Delete from `tools/lib/quality/engine-floor.cjs` the entries
   the three floors now cover, by its « first engines » column.
5. **`@layer`.** Order the app windows' sheets, then remove the `!important` it
   makes useless; the CSS ratchet counts both. Compare each window before and
   after in light, dark and high contrast.
6. **The release note** names v1.3 as the last version for macOS 11 and 12.0 to
   12.2, with its download link.

## Not verified

No page was opened in a WebView2 87, a macOS 11 or a WebKitGTK 2.32: the
breakages were read from the code, and reproduced in a current Chromium with the
missing functions removed. The Ubuntu package page did not answer. The update path
of a macOS 11 Mac was read, not run.

[1]: https://caniuse.com/css-cascade-layers
[2]: https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/distribution
[3]: https://blogs.windows.com/msedgedev/2022/12/09/microsoft-edge-and-webview2-ending-support-for-windows-7-and-windows-8-8-1
[4]: https://formulae.brew.sh/api/analytics/os-version/30d.json
[5]: https://v2.tauri.app/reference/webview-versions/
[6]: https://github.com/urbanisierung/epaper-studio/pull/7
[7]: https://packages.debian.org/search?keywords=libwebkit2gtk-4.1-0
[8]: https://raw.githubusercontent.com/sparkle-project/Sparkle/2.x/Sparkle/SUAppcastDriver.m
