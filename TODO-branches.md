# Branches to keep

State of 27 December 2026. The 212 branches this page listed for deletion were deleted on 27 December 2026 at 15:45 Paris
by the local session of the maintainer, each one only while it was still at the commit judged here. Before that, one file
outside the repository kept every remote branch (`ergopti-branches-2026-12-27.bundle`, 296 branches, verified with
`git bundle verify`): any deleted branch comes back from it.

The program `finished-branches.yml` cannot judge these branches: it proves that a commit is on `dev` only when nothing was
adapted on the way.

## 1. Keep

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

## 2. Mutation branches

Keep every `mutation/*` branch, and in particular:

- `mutation/ai-common-policy`: one contract test of the AI profiles is not on `dev`
- `mutation/hotstrings-windows`: holds work `dev` does not have; its lot is still to finish
- `mutation/metrics-common-b`: to be compared with `dev` by the metrics lot
- `mutation/metrics-macos`: the macOS side of « Purge » is only there
- `mutation/metrics-windows`: the Windows side of « Purge » is only there
- `mutation/swift`: waits for the test on a real Mac
- `mutation/swift-lane`: goes with `swift`
