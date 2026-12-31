# How every feature is described (applies once `feature_guides` is on `dev`)

Written by the session of `feature_guides`, 31 December 2026, 19:03 Paris. Full text: `docs/howto/describe-a-feature.md` there.

1. Beside the module: `user-features.json` (what it is) and `user_guides.json` (how to use it). Formats:
   `manifest/user-features.schema.json`, `manifest/user_guides.schema.json`.
2. Every new thing belongs to exactly one feature, by its `covers`: settings, phone, ios, actions, hotstrings, windows,
   menus (whole section), commands, stored, notices (keys after `notify.`), panels (Android pages the code draws), keyboards
   (files of `boards/`, without `board-`), widgets (`module/id`). A final `*` takes a group: `"screenshot_*"`, `"widgets/*"`.
3. What nobody sees as a feature goes in `covers.internal`: `"kind:id": "the reason"`.
4. Widgets are listed in `catalog/common/widgets.json` (`{"widgets":[{"id"}]}`) or `widgets.toml` (`[[widget]] id`).
5. A guide: `{"<feature>": {"steps": {"computers": [...], "phones": [...]}, "tips", "limits", "related"}}`. A system that
   differs (windows, macos, linux, android, ios) has its own list, which replaces its family's. Every system needs steps.
6. Each line is `{"en", "fr"}`: one gesture, at most 30 words a sentence, final period, French without « tu » or « vous ».
7. Never type the name of a menu, setting or window: `{menu:id}`, `{setting:path}`, `{phone:id}`, `{panel:id}`,
   `{window:id}`, `{text:locale.key}`, `{feature:id}`.
8. A window needs a fixture in `tools/test/browser/app-windows-fixtures`, then `npm run pictures:windows -- <window>`.
9. `npm run codegen:user-features`, then `test:user-features` and `test:user-guides`: each refusal says what to add.
10. The page of the site, its links and « since » come by themselves.
