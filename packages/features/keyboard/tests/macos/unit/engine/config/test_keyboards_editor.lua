--- tests/unit/keyboard/engine/config/test_keyboards_editor.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Session Test (macos)
--- DESCRIPTION:
--- Runs the shared contract of the keyboards editor on this driver's runtime.
--- ==============================================================================

require("tests.lua.keyboard.keyboards_editor_contract").register(require("tests.helpers"), "macos")
