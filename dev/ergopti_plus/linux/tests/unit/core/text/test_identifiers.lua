--- tests/unit/core/text/test_identifiers.lua

--- Replays the shared generated identifiers contract on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.identifiers_contract").register(helpers, require("core.fs.engine.paths").shared)
