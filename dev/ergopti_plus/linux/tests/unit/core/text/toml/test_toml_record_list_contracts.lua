--- tests/unit/core/text/toml/test_toml_record_list_contracts.lua

--- Replays the shared contracts of the saved model list on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_record_list.capture_contract").register(helpers)
require("tests.lua.core_text.toml_record_list.authority_contract").register(helpers)
require("tests.lua.core_text.toml_record_list.edits_contract").register(helpers)
require("tests.lua.core_text.toml_record_list.undo_contract").register(helpers)
require("tests.lua.core_text.toml_record_list.cleanup_contract").register(helpers)
