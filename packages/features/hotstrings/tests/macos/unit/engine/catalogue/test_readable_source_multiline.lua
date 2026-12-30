--- tests/unit/hotstrings/engine/catalogue/test_readable_source_multiline.lua

--- A hotstring written over several lines survives a damaged line after it.
local helpers = require("tests.helpers")
require("tests.lua.hotstrings.editor.readable_source_multiline_contract")(helpers)
