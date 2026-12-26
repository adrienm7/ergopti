<!-- tools/build/README.md -->

# Build tools

What turns the sources into the files the app, the site and the packages ship.
`npm run gen` regenerates every derived file; `generators/generators.cjs` lists
them. The generators of code and data tables are in `tools/codegen/`.

| To…                                                              | Open                                                           |
| ---------------------------------------------------------------- | -------------------------------------------------------------- |
| Regenerate the derived files, or register a generator            | `generators/`                                                  |
| Copy a package's files where the app and the site read them      | `mounts/`                                                      |
| Build the pages, scripts and data of the site                    | `site/`                                                        |
| Import layouts, corpora or fonts published by others             | `imports/`                                                     |
| Build the Linux packages, the AppImage or their network runtime  | `linux/`                                                       |
| Build and sign the Mac app, its update feed or its Ollama        | `macos/`                                                       |
| Build the Windows helpers and the keyboard layout package        | `windows/`                                                     |
| Do a step several systems share: stamp, changelog, compact, sign | `release/`                                                     |
| Build the keyboard remapping runtime of the Mac app              | `remap-runtime/`, `core_sdk/`, `owned-runtime-*/`, `fixtures/` |

`nix/` must stay where it is: users install from the address
`github:adrienm7/ergopti?dir=tools/build/nix`.
