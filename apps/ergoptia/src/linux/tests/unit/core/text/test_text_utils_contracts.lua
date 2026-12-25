--- tests/unit/core/text/test_text_utils_contracts.lua

--- Replays the shared contracts of the text helpers on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.text_utils.characters_contract").register(helpers)
require("tests.lua.core_text.text_utils.slices_contract").register(helpers)
require("tests.lua.core_text.text_utils.escapes_contract").register(helpers)
require("tests.lua.core_text.text_utils.diff_contract").register(helpers)
require("tests.lua.core_text.text_utils.case_tables_contract").register(helpers)
require("tests.lua.core_text.text_utils.case_conversions_contract").register(helpers)
