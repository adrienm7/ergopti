<!-- packages/features/apps/README.md -->

# @ergopti/apps

App Cloner and Encryptor, and the way the application lists, chooses, opens and
excludes the other applications of the computer.

## Purpose

- **App Cloner** makes a second copy of an application, with its own name and
  icon, and its own data where the application allows it.
- **Encryptor** turns a file into an encrypted one, and back, with a password. A
  file encrypted on one system opens on the two others.
- **Choosing an application**: the lists behind « open an application » and
  behind the applications the user excludes from a function.
- **Protected applications**: password managers and the like, whose text is never
  read.

The drivers still load these files from the app tree, under `apps/` of the shared
and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical, so
the Lua module names, the AutoHotkey includes and the bundles are unchanged. Edit
the files here, never a mount; `npm run gen` and the pre-commit hook rewrite it.
The menus and windows stay in the application, under `apps/ui/`.

## Public API

The public entry is `catalog/common/app_cloner/families.json`, which says how App
Cloner isolates each family of applications. `src/common/engine/` holds the rules
macOS and Linux share. Each system has its own App Cloner and Encryptor: two
small applications on macOS (`src/macos/*.app`), and `cloner_core` and
`encryptor_core` in `src/windows/` and `src/linux/`.

## Data

`catalog/common/` holds the hand-edited files: `app_cloner/families.json`,
`encryptor/format.json` (the encrypted file's layout), `secure_apps.json` (the
protected applications) and `linux_app_identities.json` (the other names of a
Linux application). `_generated/engine/` holds the Lua form of the last two,
written by `node tools/codegen/app/codegen-secure-apps.cjs`, and the rules of the program
list, whose source is in the actions catalog; never edit it by hand.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:app-cloner-families
npm run test:encryptor-shared-vectors
npm run test:secure-apps-single-source
```

`tests/common/unit/encryptor/vectors.json` holds the encrypted files every system
must read. The other `test:app-cloner-*` and `test:encryptor-*` scripts hold the
macOS applications. Each driver's own tests still live in its `tests/` folder.

## How to add…

- A family of applications: add its executables and arguments to
  `catalog/common/app_cloner/families.json`, and teach
  `src/macos/App Cloner.app/Contents/Resources/clone_app.sh` the same names.
- A protected application: add it to `catalog/common/secure_apps.json`, then run
  `node tools/codegen/app/codegen-secure-apps.cjs`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Parall](https://parall.app)**, compared with current release, no version shown on 2026-12-24 (macOS; proprietary, $10.99 on the US App Store).
  - Does better: It publishes a table of the apps it was tested with, and what each one supports.
  - Deliberate difference: It runs on macOS only; App Cloner runs on the three systems.
- **[VeraCrypt](https://www.veracrypt.fr/en/Home.html)**, compared with VeraCrypt 1.26.31 on 2026-12-24 (Windows, macOS, Linux; open-source, free).
  - Does better: It encrypts whole disks, in real time.
  - Deliberate difference: Encryptor turns one file into one encrypted file, with no disk to create or mount.

<!-- competitors:end -->
