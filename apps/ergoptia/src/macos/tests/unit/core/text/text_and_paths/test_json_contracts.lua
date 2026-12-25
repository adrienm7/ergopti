--- tests/unit/core/text/text_and_paths/test_json_contracts.lua

--- Replays the shared JSON value and member edit contracts on the macOS suite.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

require("tests.lua.core_text.json_values_contract").register(helpers, Json)
require("tests.lua.core_text.json_edit_contract").register(helpers, Json)
require("tests.lua.core_text.json_negative_zero_contract")(helpers, Json)
