--- tests/unit/core/text/toml/test_toml_batch_contracts.lua

--- Replays the shared contracts of the TOML batch writer on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_batch.lines_contract").register(helpers)
require("tests.lua.core_text.toml_batch.tables_contract").register(helpers)
require("tests.lua.core_text.toml_batch.numbers_contract").register(helpers)
require("tests.lua.core_text.toml_batch.policies_contract").register(helpers)
require("tests.lua.core_text.toml_batch.models_contract").register(helpers)
require("tests.lua.core_text.toml_batch.calls_contract").register(helpers)
require("tests.lua.core_text.toml_batch.sources_contract").register(helpers)
require("tests.lua.core_text.toml_batch.candidates_contract").register(helpers)
require("tests.lua.core_text.toml_batch.journals_contract").register(helpers)
require("tests.lua.core_text.toml_batch.inline_parents_contract").register(helpers)
require("tests.lua.core_text.toml_batch.line_edits_contract").register(helpers)
