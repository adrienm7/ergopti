# extensions (extension packs in the repository)

One folder per pack. A pack adds its own hotstrings and shortcuts to the
application without changing it.

| File                 | Description                                                     |
| -------------------- | --------------------------------------------------------------- |
| `manifest.toml`      | The pack's id, name, version, author and translated description |
| `hotstrings/*.toml`  | The pack's hotstrings                                           |
| `shortcuts/menu.ahk` | The rows and shortcuts it adds on Windows                       |
| `shortcuts/menu.lua` | The same rows for macOS                                         |

`ergopti-demo` is the example to copy. Users keep their own packs in their
configuration folder, never here.
