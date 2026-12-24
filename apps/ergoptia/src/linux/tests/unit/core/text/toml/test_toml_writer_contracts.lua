--- tests/unit/core/text/toml/test_toml_writer_contracts.lua

--- Replays the shared contracts of the TOML writer on the Linux suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_writer.staging_contract").register(helpers)
require("tests.lua.core_text.toml_writer.sources_contract").register(helpers)
require("tests.lua.core_text.toml_writer.adapters_contract").register(helpers)
require("tests.lua.core_text.toml_writer.removal_contract").register(helpers)
require("tests.lua.core_text.toml_writer.documents_contract").register(helpers)
require("tests.lua.core_text.toml_writer.commits_contract").register(helpers)
require("tests.lua.core_text.toml_writer.registries_contract").register(helpers)
require("tests.lua.core_text.toml_writer.case_twins_contract").register(helpers)
require("tests.lua.core_text.toml_writer.journal_contract").register(helpers)
require("tests.lua.core_text.toml_writer.receipts_contract").register(helpers)
