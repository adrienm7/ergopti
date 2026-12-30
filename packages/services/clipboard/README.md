<!-- packages/services/clipboard/README.md -->

# @ergopti/clipboard

Reads, writes and gives back the clipboard on each system, so a function can
borrow it without losing what the user had copied.

## Purpose

Several functions of the application use the clipboard for a moment: copying the
selected text, pasting a text the layout cannot type, searching a selection. Each
one saves what the user had copied, uses the clipboard, then puts it back, images
and files included where the system allows it. This package holds that access for
the three systems. It decides nothing about when to copy or paste: the functions
that borrow it do.

It also keeps the history of copies of the computers: `src/common/` holds what is
kept and for how long (`history.lua`), its encrypted file (`service.lua`), its
settings and what its window asks (`page_session.lua`); `src/web/` is that window,
one page for the three systems. Windows ports the Lua rules to AutoHotkey. The
design is in `{ergoptia.docs}/design/clipboard-history.md`.

The drivers still load these files from the app tree, under their `clipboard/`
folder: each is a generated mount of this package (manifest/paths.json `mounts`,
restructure plan section 9.12), byte-identical, so the Lua module names, the
AutoHotkey includes and the bundles are unchanged. Edit the files here, never a
mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

Each driver's `adapters/clipboard` implements the `Clipboard` port
(`{ergoptia.shared}/core/ports/Clipboard.spec.js`): read, write, save, restore.
`src/macos/borrowers.lua` says which function holds the clipboard, so that none
saves another's temporary text as the user's.

## Data

`catalog/common/clipboard.json` holds the rules of the history of copies, for the phone keyboards and the computers:
how long, up to what size, and how a link, an address, a color or a code is recognized. A copy marked as sensitive, or
made in a password field, leaves after an hour unless the user chooses otherwise, and is only written encrypted. On a
computer the whole history is encrypted, and a password manager's copy is never kept.
`tests/common/unit/history_vectors.json` tells what each implementation must answer.

## Tests

Run the module's test from the repository root:

```sh
npm run test:port-compliance
```

It holds the three drivers to the same port. The behavior is tested on each
system, in the driver's own `tests/` folder. `npm run test:clipboard-history-rules`
and `npm run test:clipboard-history-page` test the history's rules and its window.

## How to add…

- A function that borrows the clipboard: save, use, restore through
  `adapters/clipboard`; on macOS also register it in `src/macos/borrowers.lua`.
- A format to give back: change that system's adapter, and test it with a real
  application on that system.
