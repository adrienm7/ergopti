--- tests/unit/core/text/toml/test_toml_record_scanner_contracts.lua

--- Replays the shared contracts of the TOML record scanner on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_reader.record_scanner_lexical_contract").register(helpers)
require("tests.lua.core_text.toml_reader.record_scanner_records_contract").register(helpers)
require("tests.lua.core_text.toml_reader.record_names_contract").register(helpers)
