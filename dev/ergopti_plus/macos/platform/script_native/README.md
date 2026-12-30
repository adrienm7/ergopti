# script_native (macOS)

## Purpose

The compiled helpers that the build makes for the Lua driver, one source per
helper, read by the build alone:

- `SystemSwitcherState.swift`: prints which system switcher is on screen, then
  exits. It comes from the keyboard module.

Windows keeps more here, because its PowerShell workers cannot compile code at
run time.
