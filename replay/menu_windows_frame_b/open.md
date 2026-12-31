# menu_windows_frame_b: what stays open

No survivor and no fallen equivalent is open. Final code: 14d2c06aed of `mutation/menu_windows_frame_b`;
the scores are in `docs/plans/mutation-lots/menu-windows-frame.md` there.

- Lines 2639 and 3277 of `manifest_menu.ahk` (equivalents) were judged once each, by tests dealt over four
  workers, since the stock command does not end within two hours. Their verdicts are not in the cache.
- To decide by the maintainer: `MenuCapability_Register` has no caller in the shipped Windows code; its
  comment says it mirrors the shared Lua table.
- Without a caller in the shipped code by a search of names only, not removed: `MenuManifest_LoadDebugMenu`,
  `MenuRowOrderSorted`, `ManifestVersion`, `ManifestSectionOrder`, `MenuReloadReplay_HeldCount`.
- `menu-windows.mutation.json` still holds two entries of `manifest_menu.ahk` that name no mutant
  (`Allowed := Map(…)`, `true` -> `false`); they are not of this lot's configuration.
