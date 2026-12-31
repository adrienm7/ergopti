<!-- tools/build/README.md -->

# Build tools

What makes the packages, the site and the generated files. A new tool goes into
the folder of its subject, its test in the `tests/` folder beside it.

- `core_sdk/`: Karabiner's own service and client, built from source with Xcode.
- `fixtures/`: files and small native programs the tests of the builders read.
- `generators/`: writers of generated data for the systems and the phones.
- `imports/`: imports of layouts, fonts and other data made elsewhere.
- `linux/`: the Linux packages and the runtime they carry.
- `macos/`: the macOS application and what is put in it.
- `mobile/`: the Android and iOS keyboards.
- `mounts/`: the copies that serve a package's code at its old place.
- `nix/`: the Nix package.
- `owned-runtime-installer/`: the Swift installer of the remapping runtime.
- `owned-runtime-native/`: the native source file of that runtime.
- `release/`: changelogs, archives and signatures of a release.
- `remap-runtime/`: the macOS remapping runtime, from its source to its package.
- `site/`: what the site serves besides its pages.
- `tests/`: tests of what several of these folders share.
- `windows/`: the Windows bundle and its native libraries.
