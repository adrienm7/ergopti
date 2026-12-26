--- tests/unit/ai/engine/vectors/test_model_identifiers.lua

--- ==============================================================================
--- MODULE: Model Identifiers Of The Shared Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared model identifier contract with the corpus decoded by the
--- decoder this driver uses. The macOS suite runs the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/llm/model_identifiers.json", "rb"))
local corpus = assert(Json.decode(handle:read("*a")), "the model identifiers must decode")
handle:close()

require("tests.lua.ai.model_identifier_contract").register(helpers, { corpus = corpus })
