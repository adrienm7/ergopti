<!-- packages/features/actions/README.md -->

# @ergopti/actions

Runs the actions a shortcut, a gesture, a held key or a hotstring starts:
windows, media, screenshots, text, applications and commands.

## Purpose

An action is one thing the application can do: move a window, turn the sound down,
read the text of a zone of the screen, open the selected path, run a command. The
user gives it to a key, a gesture or a hotstring. This package runs it, whatever
started it.

- **Common**: the list of actions as the drivers read it, the check of the value
  an action asks for, and the sections of the window that lists them.
- **Each driver**: the code that acts on the system. Windows calls its own
  functions, macOS goes through Hammerspoon and Apple Shortcuts, Linux through
  the desktop's commands.

What each action is called and which system has it is data, kept in a package of
its own. The menus and the windows stay in the application.

The drivers still load these files from the app tree, under `shortcuts/` and `gestures/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical, so
the Lua module names, the AutoHotkey includes and the bundles are unchanged. Edit
the files here, never a mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/engine/actions/catalogue.lua`, the list of actions the Lua
drivers read. Each driver's side is `src/<os>/engine/` and `src/<os>/adapters/`;
`_generated/common/` holds the Lua copies the generators write.

## Data

The module holds no data of its own: `catalog/`, a package of its own, names the
actions and the systems that have them.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:action-catalogue-codegen
npm run test:user-action-vectors-shared
```

`tests/common/unit/` holds the cases the drivers replay. Each driver's own tests
still live in its `tests/` folder and run on its own system.

## How to add…

- What an action does on one system: change its function in `src/<os>/engine/`,
  then its case in that driver's tests.
- A check of a typed value: change `src/common/engine/actions/parameter_validation.lua`,
  with a case in `tests/common/unit/parameters/`.
