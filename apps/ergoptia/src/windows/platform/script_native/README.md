# script_native (Windows)

## Purpose

The compiled code that the AutoHotkey driver and its PowerShell workers load:

- `script_assemblies/`: the C# of the workers, one assembly per entry of
  `assemblies.json`, built by `tools/build/build_windows_script_assemblies.ps1`,
  so that no script compiles code at run time;
- `ergopti_network_pac*`: reads a company's automatic proxy file;
- `ergopti_screen_vision_*.cs`: captures the screen and finds an image in it;
- `lua_host*`: the shared Lua of the driver in one program, whose first argument
  names the use: `words`, the word engine, or `export`, a step of the layout
  editor's export. `ergopti_lua_export*` and `words_host.c` are the two programs
  it replaces, kept until its executable is committed.

Only the build reads these sources. What it makes is placed under `vendor/`, where
the driver loads it.

## Why it is not in `platform/native`

That folder is the source of one library, the owner of the keyboard hook, whose
recorded fingerprint covers every file in it.
