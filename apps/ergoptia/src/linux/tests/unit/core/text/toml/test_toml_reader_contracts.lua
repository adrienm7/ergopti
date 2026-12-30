--- tests/unit/core/text/toml/test_toml_reader_contracts.lua

--- Replays the shared contracts of the hotstring TOML reader on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_reader.line_forms_contract").register(helpers)
require("tests.lua.core_text.toml_reader.crossing_lines_contract").register(helpers)
require("tests.lua.core_text.toml_reader.documents_contract").register(helpers)
require("tests.lua.core_text.toml_reader.files_contract").register(helpers)
require("tests.lua.core_text.toml_reader.damaged_lines_contract").register(helpers)
