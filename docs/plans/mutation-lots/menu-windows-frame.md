# Mutation lot menu-windows-frame

Branch `mutation/menu-windows-frame-fin`, started from the end of
[menu-windows-engine](menu-windows-engine.md) (`816949760a`). Three changes of
`{ergoptia.windows}/menu/engine`, then its changed files judged again with
`tools/mutation/modules/menu-windows-engine.mutation.json`.

## What changed

1. **The declared data frame is gone**: `MenuRenderer_AppendFrameData`, the `DeclaredFrames`
   argument of `MenuRenderer_Build`, their helpers and tests, and what served them alone in
   `population.ahk` (the stamp of the sealed rows, the recorded `Fill`). None of the 31 calls of
   `MenuRenderer_Build` passed that argument, on this branch or on `dev` (nine arguments at most).
   - Kept, since live menus use them: `_MR_FrameReceiptCallablesCurrent` (the numbered commands)
     and `_MR_FrameNativeConstructorCurrent` (the extension menus).
   - Moved beside live code: the tests of the receipts and of the capability logs.
   - The startup smoke lost its probe `menu.frame_pending_open_rows`, which no build could move
     any more, and still requires one boot to build the Shortcuts menu.
2. **A click on a row that shares its caption runs its command.** `Menu.Add` updates the first row
   whose name `lstrcmpi` calls equal, so case counts for nothing. `RegisterMenuItem` looked for a
   caption carried once, found none, and its wrapper then refused the click: it ran nothing, or
   60 ms later the command the row had before. The updated row is now bound; a row that still
   cannot be found runs from AutoHotkey's own delivery.
   - macOS and Linux have no such case: `hs.menubar` rows carry their function, and each GTK row
     has an action number of its own (`tray/adapters/appindicator.lua`, `connect`).
3. **`RegisterMenuItemInsert` is gone**, with the parser of its positions and the search for a
   caption carried once.

## Seen, not changed

- `TrayMenuFrameNative` (`tray/adapters/menu.ahk`) keeps one call, at start (`"current"`). Its
  other operations (`capture`, `ids`, `count`, `release`) have only tests left. The file belongs
  to the session of the tray.
- `MenuRenderer_AppendCommand`, `MenuRenderer_AppendToggle`, `MenuRenderer_AppendGroup` and
  `MenuCapability_Register` have no caller in the shipped code.

## To try on a real machine

Under Wine only: a click on each of two rows that bear one caption.
