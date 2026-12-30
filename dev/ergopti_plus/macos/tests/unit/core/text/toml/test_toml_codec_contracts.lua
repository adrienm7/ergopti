--- tests/unit/core/text/toml/test_toml_codec_contracts.lua

--- Replays the shared contracts of the TOML codec on the macOS suite.
local helpers = require("tests.helpers")

require("tests.lua.core_text.toml_codec.encode_values_contract").register(helpers)
require("tests.lua.core_text.toml_codec.encode_receipts_contract").register(helpers)
require("tests.lua.core_text.toml_codec.decode_sources_contract").register(helpers)
require("tests.lua.core_text.toml_codec.decode_receipts_contract").register(helpers)
require("tests.lua.core_text.toml_codec.spans_contract").register(helpers)
require("tests.lua.core_text.toml_codec.refusal_texts_contract").register(helpers)
