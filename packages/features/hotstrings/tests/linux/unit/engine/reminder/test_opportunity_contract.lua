--- tests/unit/hotstrings/engine/reminder/test_opportunity_contract.lua

--- The missed-hotstring matcher answers the vectors every driver reads, and the
--- reminder keeps its own rules (pause, erase, undo).
local helpers = require("tests.helpers")
require("tests.lua.hotstrings.opportunity_contract")(helpers)
