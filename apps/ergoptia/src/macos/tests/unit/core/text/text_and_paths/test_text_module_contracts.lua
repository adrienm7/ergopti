--- tests/unit/core/text/text_and_paths/test_text_module_contracts.lua

--- Replays the shared contracts of the small shared text modules on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.text_modules.table_util_edges_contract").register(helpers)
require("tests.lua.core_text.text_modules.number_policy_text_contract").register(helpers)
require("tests.lua.core_text.text_modules.repo_paths_tree_contract").register(helpers)
require("tests.lua.core_text.text_modules.unicode_case_rules_contract").register(helpers)
