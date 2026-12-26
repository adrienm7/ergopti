--- tests/unit/core/text/toml/test_toml_source_contracts.lua

--- Replays the shared contracts of the TOML strings, key paths and source helpers on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_source.basic_string_contract").register(helpers)
require("tests.lua.core_text.toml_source.key_path_contract").register(helpers)
require("tests.lua.core_text.toml_source.source_memo_contract").register(helpers)
require("tests.lua.core_text.toml_source.bom_and_open_contract").register(helpers)
require("tests.lua.core_text.toml_source.line_breaks_contract").register(helpers)
