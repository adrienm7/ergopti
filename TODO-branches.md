# Branches to delete

State of 26 December 2026, judged against `dev`. Nothing here was deleted: this page is for the maintainer.

The workflow `finished-branches.yml` removes the branches of part 1 by itself, a day after their last push. Parts 2 and 4 need you:
the program cannot prove that their work is on `dev`, since their commits were adapted on the way.

## Delete them all at once

From a checkout of the repository. Each branch goes only if it is still at the commit judged here:

```bash
git fetch origin --prune && grep -E '^- \[ \] delete ' TODO-branches.md | sed -E 's/^- \[ \] delete `([^`]+)` at `([^`]+)`.*/\1 \2/' | while read -r branch tip; do case "$(git rev-parse "origin/$branch" 2>/dev/null)" in "$tip"*) git push origin --delete "$branch" ;; *) echo "kept: $branch" ;; esac; done
```

## 1. Certain: `dev` holds all their work (73)

- [ ] delete `bash-wait-status` at `03d45c0270`: every patch is on dev
- [ ] delete `ccr-aa99fa58-plqepm` at `62c28b701c`: every commit is on dev
- [ ] delete `circut-editor-2` at `da4b8d9260`: every file ended on dev in this version
- [ ] delete `circut-typing` at `068712321c`: every patch is on dev
- [ ] delete `deploy-plan-name` at `4a7bc9f65f`: every patch is on dev
- [ ] delete `deterministic-tests-lua` at `df2cbfd892`: every file ended on dev in this version
- [ ] delete `docs-site-rules` at `22aab67aa2`: every commit is on dev
- [ ] delete `feat-actions-word-deletion` at `490dfa83ba`: every commit is on dev
- [ ] delete `feat-menu-actions-section` at `c0ca25f413`: every patch is on dev
- [ ] delete `feat-menu-capability-gating` at `7cbdcac7b1`: every commit is on dev
- [ ] delete `feat-menu-command-action` at `a70aa468c7`: every commit is on dev
- [ ] delete `feat-personal-shortcuts-section` at `d52486aefa`: every commit is on dev
- [ ] delete `feat-typing-trainer-menu` at `581ef93bc9`: every commit is on dev
- [ ] delete `feat-typing-trainer-v2` at `25d0f266bb`: every commit is on dev
- [ ] delete `fix-absolute-command-paths` at `f0d59351ad`: every file ended on dev in this version
- [ ] delete `fix-linux-system-command-resolver-ergoptia` at `38538dabe8`: every commit is on dev
- [ ] delete `fix-macos-dock-flicker` at `7863ddd834`: every commit is on dev
- [ ] delete `fix-macos-launcher-identity` at `61f9dd3748`: every commit is on dev
- [ ] delete `fix-one-click-update` at `ff836c775c`: every commit is on dev
- [ ] delete `fix-promo-film-semantics` at `fba0d7b844`: every commit is on dev
- [ ] delete `fix-wpm-widget-dock-placement` at `eccbb0746d`: every commit is on dev
- [ ] delete `fix-wrap-symbol-dialog` at `c2b7df1133`: every commit is on dev
- [ ] delete `hotstring-insertion` at `3503b9cef4`: every file ended on dev in this version
- [ ] delete `idle-wait-proof` at `9231ea1263`: every patch is on dev
- [ ] delete `lua-watchdogs` at `0c4ab0ff36`: every patch is on dev
- [ ] delete `metrics-check-memory` at `dccd81196c`: every patch is on dev
- [ ] delete `mutation/ai-macos-api` at `8705ff10f0`: its work is on dev; pushed today
- [ ] delete `mutation/merge-spelling` at `c183623e4c`: its work is on dev; pushed today
- [ ] delete `mutation/optimizer` at `eb253d6a7c`: every file ended on dev in this version
- [ ] delete `packages-keyviz` at `4826eb56f7`: every patch is on dev
- [ ] delete `perf-gates` at `f0da63c403`: every patch is on dev
- [ ] delete `perf-gates-ci` at `4f26872688`: every patch is on dev
- [ ] delete `reduced-motion-colours` at `18b8a54088`: every patch is on dev
- [ ] delete `reload-evidence` at `f3294eab2e`: every patch is on dev
- [ ] delete `reload-lost-count` at `8148afa0cc`: every patch is on dev
- [ ] delete `remove-metrics-collection-rows` at `a361d341bb`: every commit is on dev
- [ ] delete `research-software` at `3cd9498cd2`: every patch is on dev
- [ ] delete `restructure-analysis` at `5610549d00`: every commit is on dev
- [ ] delete `restructure-app` at `cff929df60`: every commit is on dev
- [ ] delete `restructure-corpus` at `3aa443b1ee`: every commit is on dev
- [ ] delete `restructure-drill` at `430b9fcf5e`: every commit is on dev
- [ ] delete `restructure-field-test-name` at `1a5b24c385`: every commit is on dev
- [ ] delete `restructure-hotstrings` at `300bb7bebe`: every commit is on dev
- [ ] delete `restructure-hotstrings-web` at `e6a98f4dd4`: every commit is on dev
- [ ] delete `restructure-keyviz-classic-style` at `0f75ee9414`: every commit is on dev
- [ ] delete `restructure-lab` at `d2defd632b`: every commit is on dev
- [ ] delete `restructure-layout` at `9458ef5757`: every commit is on dev
- [ ] delete `restructure-leftovers` at `43c53d4d29`: every commit is on dev
- [ ] delete `restructure-metrics` at `53f0969776`: every commit is on dev
- [ ] delete `restructure-placeholders` at `4fca70f06e`: every commit is on dev
- [ ] delete `restructure-product-names` at `1fb044a116`: every commit is on dev
- [ ] delete `restructure-repo-paths` at `0a28aaee41`: every commit is on dev
- [ ] delete `restructure-services` at `587ae4e4e2`: every commit is on dev
- [ ] delete `restructure-site` at `56383fe04b`: every commit is on dev
- [ ] delete `restructure-video` at `bc6af9f21a`: every commit is on dev
- [ ] delete `site-learn` at `2d7a092fac`: every patch is on dev
- [ ] delete `terminal-taps` at `b3356d4462`: every patch is on dev
- [ ] delete `todo-wp1-offline-network` at `760ab62b1c`: every commit is on dev
- [ ] delete `todo-wp10-manual-checks` at `5a424013ac`: every commit is on dev
- [ ] delete `todo-wp11-macos-bundle` at `d7263fdf7d`: every patch is on dev
- [ ] delete `todo-wp1b-offline-ai` at `86541e88b6`: every patch is on dev
- [ ] delete `todo-wp5-linux` at `1fa51736cf`: every patch is on dev
- [ ] delete `todo-wp7-repo-tooling` at `c18a55aaec`: every commit is on dev
- [ ] delete `ui-clarity-geometry` at `a1e9b52d32`: every patch is on dev
- [ ] delete `ui-clarity-live` at `a3e02cf623`: every patch is on dev
- [ ] delete `ui-clarity-reds` at `1e143e0a4d`: every patch is on dev
- [ ] delete `unicode-erase-timer` at `93ebcf1737`: every patch is on dev
- [ ] delete `v2-batch-83` at `d853e23b23`: its work is on dev; pushed today
- [ ] delete `v2-site-articles` at `13fff92830`: every patch is on dev
- [ ] delete `v2-xkeyboard-config` at `478ce15077`: every patch is on dev
- [ ] delete `video-data-repair` at `6062a1505d`: every commit is on dev
- [ ] delete `video-ergoptia` at `f95b887cbc`: every commit is on dev
- [ ] delete `wine-gates` at `f6a80f0e46`: every patch is on dev

## 2. Judged by hand: replayed on `dev` under other commits (111)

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

## 3. Keep (17, and `main`, `dev`, `gh-pages`, `sparkle-appcasts`, `coordination`)

- every branch that starts with `android` (`android-037`, `android-audit`, `android-audit-fixes`, `android-comfort`, `android-performance`, `android-tests`, the first version for testers), `deps-security`,
  `ios-keyboard`: the features session still works on them
- `fix-site-reds`: on `dev`, but the features session ends it itself
- `dependabot/npm_and_yarn/npm_and_yarn-aaf5c04653`: open pull request of Dependabot: close the request, GitHub removes the branch
- `dependabot/uv/static/ergopti_plus/macos/uv-9fea418d9d`: open pull request of Dependabot: close the request, GitHub removes the branch
- `fix-ci-reds-b24`: three small corrections are not on dev: the clone restart on Linux (2ef1a05351), the icon of a menu row (bb4a502064), the pause of a prepared reload (dbf96ce8f3)
- `keyboard-intelligence`: work in progress of the features session
- `site-redesign`: the research and the five mockup directions of the site are only there; delete it if you no longer want them
- `v2-macos-shared-mode-deletion`: the removal of the shared Karabiner mode is not on dev (TODO.md plans it)
- `v2-reorg-tools-7`: its folders for tools/build and tools/diagnostics are being replayed on dev; delete it once they are there

## 4. Mutation branches (64 to delete, 7 to keep)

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

To keep:

- `mutation/ai-common-policy`: one contract test of the AI profiles is not on `dev`
- `mutation/hotstrings-windows`: holds work `dev` does not have; its lot is still to finish
- `mutation/metrics-common-b`: to be compared with `dev` by the metrics lot
- `mutation/metrics-macos`: the macOS side of « Purge » is only there
- `mutation/metrics-windows`: the Windows side of « Purge » is only there
- `mutation/swift`: waits for the test on a real Mac
- `mutation/swift-lane`: goes with `swift`
