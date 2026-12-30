--- tests/unit/core/text/text_and_paths/test_fold_collation.lua

--- Replays the shared accent-folding collation contract on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.fold_collation_contract").register(helpers, helpers.shared)
