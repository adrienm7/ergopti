--- tests/unit/hotstrings/engine/catalogue/test_language_menu.lua

--- ==============================================================================
--- MODULE: Hotstring Language Menu Rows
--- DESCRIPTION:
--- The « Je tape aussi en » and « Ne plus jamais corriger » rows this driver
--- draws (_shared/hotstrings/engine/language_menu.lua), held to the shared
--- contract; Windows holds its own rows to the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.language_menu_contract").register(helpers)
