--- tests/unit/core/text/toml/test_toml_leaf_rows_contracts.lua

--- Replays the shared contracts of the TOML leaf rows on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_leaf_rows.provenance_contract").register(helpers)
require("tests.lua.core_text.toml_leaf_rows.publication_contract").register(helpers)
require("tests.lua.core_text.toml_leaf_rows.planning_contract").register(helpers)
require("tests.lua.core_text.toml_leaf_rows.operations_contract").register(helpers)
