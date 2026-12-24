--- tests/unit/core/text/toml/test_toml_cleanup_roots_contracts.lua

--- Replays the shared contracts of the whole-root TOML cleanup on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_leaf_rows.cleanup_roots_contract").register(helpers)
