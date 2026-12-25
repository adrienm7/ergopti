--- tests/unit/core/text/text_and_paths/test_identifiers.lua

--- Replays the shared generated identifiers contract on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.identifiers_contract").register(helpers, helpers.shared)
