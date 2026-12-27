# Branches to delete

State of 27 December 2026, judged against `dev`. Nothing here was deleted. The local session of the maintainer deletes these
branches: see [TODO-local.md](TODO-local.md), which first keeps a copy of all of them in one file.

The program `finished-branches.yml` cannot do it: it proves that a commit is on `dev` only when nothing was adapted on the way.

## Delete them all at once

From a checkout of the repository. Each branch goes only if it is still at the commit judged here:

```bash
git fetch origin --prune && grep -E '^- \[ \] delete ' TODO-branches.md | sed -E 's/^- \[ \] delete `([^`]+)` at `([^`]+)`.*/\1 \2/' | while read -r branch tip; do case "$(git rev-parse "origin/$branch" 2>/dev/null)" in "$tip"*) git push origin --delete "$branch" ;; *) echo "kept: $branch" ;; esac; done
```

## 1. Judged by hand: replayed on `dev` under other commits (111)

- [ ] delete `capsword-any-touch` at `23bac8f8a6`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `caret-tooltip` at `d52c5e8a0d`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `caret-tooltip-live` at `2a72641710`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `circut-editor` at `67db8b4fa0`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `circut-palette` at `0b3d612f47`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `circut-polish` at `9dc8f1fd18`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `circut-polish-2` at `662a4b1489`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `claude/sleepy-brahmagupta-ol6w55` at `48f593b5d0`: every commit was replayed on dev, some adapted
- [ ] delete `competitors-literals` at `6e4a01c1d0`: every commit was replayed on dev, some adapted
- [ ] delete `competitors-per-package` at `939dc432bd`: every commit was replayed on dev, some adapted
- [ ] delete `competitors-site-catalogue` at `70ec82e4f6`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `deterministic-tests` at `b64643ff41`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `deterministic-tests-windows` at `9cbef49f2d`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `docs-cleanup` at `851479f718`: every commit was replayed on dev, some adapted
- [ ] delete `docs-cleanup-2` at `ce76f9f88b`: every commit was replayed on dev, some adapted
- [ ] delete `english-misspellings` at `aa1a75489e`: every commit was replayed on dev, some adapted
- [ ] delete `feat-typing-trainer` at `8ea680b7b9`: every commit was replayed on dev, some adapted
- [ ] delete `fix-download-resume` at `849f710509`: every commit was replayed on dev, some adapted
- [ ] delete `fix-linux-prediction-identity` at `0333cc41ae`: every commit was replayed on dev, some adapted
- [ ] delete `fix-linux-system-command-resolver` at `0da16067da`: every commit was replayed on dev, some adapted
- [ ] delete `french-hotstrings` at `b6353dad7b`: every commit was replayed on dev, some adapted
- [ ] delete `french-typography` at `ddbfbec4e0`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `hotstring-last-word` at `1bc637c59f`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `hotstring-reminder` at `76cf73a2c7`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `hotstring-variables` at `cfb8dc41d7`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `installer-size` at `5fdf4bbcac`: every commit was replayed on dev, some adapted
- [ ] delete `keyboard-map` at `52df074461`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `longest-wins` at `23c1aa419d`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `macos-engine-rename` at `0c7871cd4e`: every commit was replayed on dev, some adapted
- [ ] delete `matcher-edges` at `6d4a5b0f3e`: every commit was replayed on dev, some adapted
- [ ] delete `metrics-vault-3` at `622a540186`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `migration-importers` at `e4e9b27595`: every commit was replayed on dev, some adapted
- [ ] delete `migration-onboarding` at `dfe1eac6e7`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `optimot-emulation` at `496f095eb4`: every commit was replayed on dev, some adapted
- [ ] delete `order-culprit` at `af3f8fd42e`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `packages-and-french-context` at `d6dc3ab9b9`: every commit was replayed on dev, some adapted
- [ ] delete `packages-first-release` at `12ecf8c4d2`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `packages-public-api` at `cf342d0a96`: every commit was replayed on dev, some adapted
- [ ] delete `packages-publish` at `ae6463f46d`: every commit was replayed on dev, some adapted
- [ ] delete `perf-linux` at `ba61ed04f0`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `perf-macos` at `a89c51efa4`: every commit was replayed on dev, some adapted
- [ ] delete `perf-web` at `810f1d5389`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `perf-web-2` at `f18dc00da4`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `perf-windows` at `b5da7409c4`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `quality-bar-2` at `5352dfa3be`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `quality-bar-gates` at `c1e0472988`: every commit was replayed on dev, some adapted
- [ ] delete `research-layouts` at `96b5954874`: every commit was replayed on dev, some adapted
- [ ] delete `restructure-features` at `da79a6abad`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `script-deadlines` at `04c3ff7271`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `sequences-train` at `8441a53fed`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `shortcut-sequences` at `68cdfcbd95`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `shortcut-sequences-2` at `8ceef570ee`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `site-build` at `a1ff4ce599`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `site-content-data` at `2b2119a150`: every commit was replayed on dev, some adapted
- [ ] delete `site-learn-2` at `c18a474ef2`: every commit was replayed on dev, some adapted
- [ ] delete `site-learn-posts` at `32e67001da`: every commit was replayed on dev, some adapted
- [ ] delete `site-seo` at `eb8419e803`: every commit was replayed on dev, some adapted
- [ ] delete `site-web-emulation` at `12812a3a20`: every commit was replayed on dev, some adapted
- [ ] delete `skills-audit` at `f94ab9de7c`: every commit was replayed on dev, some adapted
- [ ] delete `studio-shown-tab` at `eece6908db`: every commit was replayed on dev, some adapted
- [ ] delete `tap-dance` at `76cebfaedd`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `tap-dance-2` at `235e3d60ad`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `todo-wp2-macos-polish` at `d179e87a98`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `todo-wp3-windows-menus` at `5ba3b762fc`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `todo-wp4-windows-engine` at `6360731082`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `todo-wp6-site-keyviz-lab` at `30be20183b`: every commit was replayed on dev, some adapted
- [ ] delete `todo-wp9-metrics-vault` at `b0ddafe268`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `todo-wp9b-metrics-vault` at `fff0a99b12`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `turkish-shell` at `559ef9c131`: every commit was replayed on dev, some adapted
- [ ] delete `typing-edge-cases` at `1ea5df2afc`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `ui-clarity` at `762b917f62`: every commit was replayed on dev, some adapted
- [ ] delete `ui-clarity-compare` at `94c753892d`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `ui-clarity-geo2` at `4b801793fc`: every commit was replayed on dev, some adapted
- [ ] delete `ui-clarity-heat` at `87acaee256`: every commit was replayed on dev, some adapted
- [ ] delete `ui-clarity-reading` at `c903919a13`: every commit was replayed on dev, some adapted
- [ ] delete `v2-actions` at `daf46db7db`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-drawn-keyboards` at `61a55418f5`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-formats` at `d1e95671ad`: every commit was replayed on dev, some adapted
- [ ] delete `v2-gate-ahk-names` at `4698f90de4`: every commit was replayed on dev, some adapted
- [ ] delete `v2-gate-changed-tree` at `7cf2d811a3`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-gnome-paste` at `83e08c8cb5`: every commit was replayed on dev, some adapted
- [ ] delete `v2-instant-rename` at `448a95264c`: every commit was replayed on dev, some adapted
- [ ] delete `v2-lab-saved-layouts` at `aee97bcbb5`: every commit was replayed on dev, some adapted
- [ ] delete `v2-linux` at `f761fef890`: every commit was replayed on dev, some adapted
- [ ] delete `v2-linux-e2e` at `6d688de871`: every commit was replayed on dev, some adapted
- [ ] delete `v2-macos-encryptor-script` at `71823a6845`: every commit was replayed on dev, some adapted
- [ ] delete `v2-macos-engine-rename` at `233683d7c4`: every commit was replayed on dev, some adapted
- [ ] delete `v2-macos-engine-rename-final` at `954feba52e`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-macos-no-accessibility` at `cdb246a61a`: every commit was replayed on dev, some adapted
- [ ] delete `v2-metrics-journal` at `1e15af237c`: every commit was replayed on dev, some adapted
- [ ] delete `v2-metrics-safety` at `3554573b7f`: every commit was replayed on dev, some adapted
- [ ] delete `v2-offline-updates` at `0d856541bd`: every commit was replayed on dev, some adapted
- [ ] delete `v2-per-device` at `3808ea2cfe`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-remap-runtime-mac26` at `2d988f0c42`: every commit was replayed on dev, some adapted
- [ ] delete `v2-reorg-tools-1` at `9f0f43f725`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-reorg-tools-2` at `40893cb86e`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-reorg-tools-3` at `49b74524ce`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-reorg-tools-4` at `5cfa182c65`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-reorg-tools-5` at `cf6cfd94e9`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-reorg-tools-6` at `b678069fd3`: an earlier state of v2-reorg-tools-7
- [ ] delete `v2-shortcut-layout` at `b7a67d9e33`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-site-french` at `7065053928`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-site-redirects` at `c7037a797b`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-toml-cache-data` at `8d6e5b6fcf`: every commit was replayed on dev, some adapted
- [ ] delete `v2-vault-always` at `8ff62adb32`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-visual-gate` at `16a174b1ae`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-windows-behavior-tests` at `4d6e6be084`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-windows-stuck-keys` at `6d7c6b4a28`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `v2-windows-typed-word` at `df18012c19`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten
- [ ] delete `windows-exe-size` at `3f6ccf2713`: every commit was replayed on dev, some adapted
- [ ] delete `windows-suite-order` at `92fecc06df`: replayed on dev; what differs is recorded counts, seals or tests dev has since rewritten

## 2. Keep

- `main`, `dev`, `gh-pages`, `sparkle-appcasts`, `coordination`
- being written now by the cloud sessions: `android-real-systems`, `ci-green-8`, `corrector-2`, `ios-keyboard`, `keyboard-boards`,
  `keyboard-more`, `keyboard-reviews`, `magic-key-space`, and any branch this page does not name
- the other `android-*` branches: the first version for testers, and three audit pages that are not on `dev`
- `dependabot/*`: close the pull request, GitHub removes the branch
- `fix-ci-reds-b24`: three small corrections are not on `dev`: the clone restart on Linux (2ef1a05351), the icon of a menu row
  (bb4a502064), the pause of a prepared reload (dbf96ce8f3)
- `keyboard-metrics-words`: the words of the metrics in the completion of the computers wait there
- `site-redesign`: the research and the five mockup directions of the site are only there; the maintainer decides
- `v2-macos-shared-mode-deletion`: the removal of the shared Karabiner mode is not on `dev` (`TODO.md` plans it)
- `v2-reorg-tools-7`: its folders for `tools/build` and `tools/diagnostics` are being replayed on `dev`

## 3. Mutation branches (64 to delete)

To delete:

- [ ] delete `mutation/actions-macos-shortcuts` at `4ac5d6a39c`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/ai-common-servers` at `75a44203f2`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-linux` at `712ea58f1f`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-macos-engine` at `70a3671b97`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-macos-engine-row-fix` at `698d793dbc`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-macos-menu` at `d9f6e8850a`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-macos-models` at `dccf14730c`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-windows-engine` at `648578bfbe`: its lot is on `dev` as one commit
- [ ] delete `mutation/ai-windows-ui` at `8d52f1fa31`: its lot is on `dev` as one commit
- [ ] delete `mutation/analyzer-comparer` at `55ddf0baab`: its lot is on `dev` as one commit
- [ ] delete `mutation/analyzer-formats` at `5655028e85`: its lot is on `dev` as one commit
- [ ] delete `mutation/analyzer-scores` at `f47aa5a3ff`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-linux` at `f097749fe3`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-macos` at `1df87c4b99`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-shared` at `96a3290044`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-text-a` at `ff3eb2b409`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-text-b` at `39ddc69b79`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-windows` at `bb70f15661`: its lot is on `dev` as one commit
- [ ] delete `mutation/core-windows-b` at `a2b6c76338`: its lot is on `dev` as one commit
- [ ] delete `mutation/dev-red-fixes` at `ad7ac1ae2c`: its lot is on `dev` as one commit
- [ ] delete `mutation/diagnostics` at `b72307d455`: its lot is on `dev` as one commit
- [ ] delete `mutation/diagnostics-drafts` at `944a56180e`: its lot is on `dev` as one commit
- [ ] delete `mutation/diagnostics-windows` at `0b64c4a81d`: its lot is on `dev` as one commit
- [ ] delete `mutation/editor` at `dcb83eee2d`: its lot is on `dev` as one commit
- [ ] delete `mutation/ergotype-engine` at `708e2b8d98`: its lot is on `dev` as one commit
- [ ] delete `mutation/generator` at `645a231591`: its lot is on `dev` as one commit
- [ ] delete `mutation/go` at `74ea9bad93`: its lot is on `dev` as one commit
- [ ] delete `mutation/hotstrings-common` at `cc4e41a945`: its lot is on `dev` as one commit
- [ ] delete `mutation/hotstrings-linux` at `ac41936fd1`: its lot is on `dev`
- [ ] delete `mutation/hotstrings-macos` at `c685e1d2e6`: its lot is on `dev` as one commit
- [ ] delete `mutation/keyboard-linux` at `22b50b9aeb`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/keyboard-lua` at `865f33ad56`: its lot is on `dev` as one commit
- [ ] delete `mutation/keyboard-macos-adapters` at `d4f2e5e48f`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/keyboard-macos-engine` at `79d1a490da`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/keyboard-macos-runtime` at `707bb021df`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/keyboard-windows` at `e9023d41dc`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/keyviz` at `9d087652a3`: its lot is on `dev` as one commit
- [ ] delete `mutation/layouts` at `47a81508d9`: its lot is on `dev` as one commit
- [ ] delete `mutation/layouts-windows` at `8ccda7871c`: its lot is on `dev` as one commit
- [ ] delete `mutation/linux-manifests` at `77c7552534`: its lot is on `dev` as one commit
- [ ] delete `mutation/lua-success-errors` at `452df735cb`: its lot is on `dev` as one commit
- [ ] delete `mutation/measure-python` at `f606ab1d13`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/measure-tools` at `edd4973b8a`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/measure-web` at `57c6b77812`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/menu` at `1d3aca7e34`: its lot is on `dev` as one commit
- [ ] delete `mutation/menu-windows` at `f1c34ca23c`: its lot is on `dev` as one commit
- [ ] delete `mutation/metrics-common` at `0ea28a77d5`: its lot is on `dev` as one commit
- [ ] delete `mutation/metrics-linux` at `35deb55b59`: its lot is on `dev` as one commit
- [ ] delete `mutation/plan` at `57da0b6562`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/platform-lua` at `8dfcd7b7db`: its lot is on `dev` as one commit
- [ ] delete `mutation/python-drivers` at `452175b3cf`: its lot is on `dev` as one commit
- [ ] delete `mutation/settings` at `ba92be4e9c`: its lot is on `dev` as one commit
- [ ] delete `mutation/settings-windows` at `7af0ba3a1c`: its lot is on `dev` as one commit
- [ ] delete `mutation/tap-hold` at `a2e147066d`: its lot is on `dev` as one commit
- [ ] delete `mutation/tap-hold-windows` at `1335edd039`: its pages, lists and settings are in `docs/plans/mutation-lots` and `tools/mutation/modules`
- [ ] delete `mutation/tool-ahk` at `a8859199ca`: its lot is on `dev` as one commit
- [ ] delete `mutation/tool-lanes` at `0af5cc9678`: its lot is on `dev` as one commit
- [ ] delete `mutation/tool-node` at `8e3874e230`: its lot is on `dev` as one commit
- [ ] delete `mutation/tools-ci` at `d43309f61a`: its lot is on `dev` as one commit
- [ ] delete `mutation/tools-lib` at `0e54592534`: its lot is on `dev` as one commit
- [ ] delete `mutation/tools-lint` at `731dd83cab`: its lot is on `dev` as one commit
- [ ] delete `mutation/ui-pages` at `d7156b91a3`: its lot is on `dev` as one commit
- [ ] delete `mutation/updater-lua` at `5a97c15446`: its lot is on `dev` as one commit
- [ ] delete `mutation/updater-windows` at `b877df1709`: its lot is on `dev` as one commit

To keep, with every other `mutation/*` branch this page does not name:

- `mutation/ai-common-policy`: one contract test of the AI profiles is not on `dev`
- `mutation/hotstrings-windows`: holds work `dev` does not have; its lot is still to finish
- `mutation/metrics-common-b`: to be compared with `dev` by the metrics lot
- `mutation/metrics-macos`: the macOS side of « Purge » is only there
- `mutation/metrics-windows`: the Windows side of « Purge » is only there
- `mutation/swift`: waits for the test on a real Mac
- `mutation/swift-lane`: goes with `swift`

## 4. Landed on 26 and 27 December (37)

Every commit has its own on `dev`, under the same title, some adapted on the way; what differs is recorded counts.

- [ ] delete `android-037` at `0702201f72`: every commit was replayed on dev
- [ ] delete `android-audit-fixes` at `ea3bbd1101`: every commit was replayed on dev
- [ ] delete `android-comfort` at `2b72c67adb`: every commit was replayed on dev
- [ ] delete `android-performance` at `3988023f43`: every commit was replayed on dev
- [ ] delete `android-tests` at `68b364dd09`: every commit was replayed on dev
- [ ] delete `batch-keyboard-044` at `2583413b8f`: every commit was replayed on dev
- [ ] delete `ci-green-3` at `339b555307`: every commit was replayed on dev
- [ ] delete `ci-green-3-apt` at `2dade422d0`: every commit was replayed on dev
- [ ] delete `ci-green-3-fetch` at `b407d2fb20`: every commit was replayed on dev
- [ ] delete `ci-green-3-final` at `a8492b5ee3`: every commit was replayed on dev
- [ ] delete `ci-green-3-quiet-grep` at `7f8137f917`: every commit was replayed on dev
- [ ] delete `ci-green-3-third` at `09b926aa64`: every commit was replayed on dev
- [ ] delete `ci-green-3-windows-build` at `e1c3f5c465`: every commit was replayed on dev
- [ ] delete `ci-green-4` at `75e518c991`: every commit was replayed on dev
- [ ] delete `ci-green-5` at `26bbfe5622`: every commit was replayed on dev
- [ ] delete `ci-green-6` at `887120b478`: every commit was replayed on dev
- [ ] delete `ci-green-7` at `5fffa8845c`: every commit was replayed on dev
- [ ] delete `ci-unstable` at `af5efc2c5d`: every commit was replayed on dev
- [ ] delete `deps-security` at `a911fb03fe`: every commit was replayed on dev
- [ ] delete `dictionary-npm` at `d2f31feb54`: every commit was replayed on dev
- [ ] delete `fix-site-reds` at `44f901a4f7`: every commit was replayed on dev
- [ ] delete `fix-site-reds-2` at `792d2aa465`: every commit was replayed on dev
- [ ] delete `keyboard-intelligence` at `3982b00fc8`: every commit was replayed on dev
- [ ] delete `keyboard-languages` at `e6eaf9813d`: every commit was replayed on dev
- [ ] delete `keyboard-learning` at `66ba32985c`: every commit was replayed on dev
- [ ] delete `keyboard-word-downloads` at `41797068fd`: every commit was replayed on dev
- [ ] delete `keyboard-word-downloads-2` at `ab53fc9498`: every commit was replayed on dev
- [ ] delete `mutation/core-shared-end` at `ff096b65e4`: every commit was replayed on dev
- [ ] delete `mutation/hotstrings-linux-end` at `0e16aa8071`: every commit was replayed on dev
- [ ] delete `mutation/integration-2` at `a76dccfa5a`: every commit was replayed on dev
- [ ] delete `packages-wave-2` at `c37ca8ba76`: every commit was replayed on dev
- [ ] delete `site-phone-043` at `1e10708686`: every commit was replayed on dev
- [ ] delete `site-phone-044` at `4e3678c8ae`: every commit was replayed on dev
- [ ] delete `site-phone-046` at `ad3aacfb46`: every commit was replayed on dev
- [ ] delete `site-phone-2` at `03ce61b627`: every commit was replayed on dev
- [ ] delete `site-phone-keyboard` at `e843a51eb1`: every commit was replayed on dev
- [ ] delete `site-phone-languages` at `e832ce15b1`: every commit was replayed on dev
