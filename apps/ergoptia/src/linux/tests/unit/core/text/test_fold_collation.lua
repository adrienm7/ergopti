--- tests/unit/core/text/test_fold_collation.lua

--- Replays the shared accent-folding collation contract on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.fold_collation_contract").register(helpers, require("core.fs.engine.paths").shared)
