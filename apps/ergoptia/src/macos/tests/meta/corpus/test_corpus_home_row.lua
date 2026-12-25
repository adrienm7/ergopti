--- tests/meta/corpus/test_corpus_home_row.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Corpus Replay (Hammerspoon)
--- DESCRIPTION:
--- Replays _shared/tests/corpus/home_row/vectors.json through the shared machine
--- (tap_hold/engine/home_row.lua), and settings.json beside it through the shared
--- reader (home_row_settings.lua). The Windows suite replays the same
--- files through its AutoHotkey ports.
--- ==============================================================================

require("tests.lua.keyboard.home_row_contract").run_all(require("tests.helpers"), "macos")
