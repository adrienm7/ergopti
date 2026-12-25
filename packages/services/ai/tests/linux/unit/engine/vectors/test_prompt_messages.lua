--- tests/unit/ai/engine/vectors/test_prompt_messages.lua

--- ==============================================================================
--- MODULE: Prediction Messages Of The Shared Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared prediction messages contract with the corpus decoded by the
--- decoder this driver uses. The macOS suite runs the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/llm/prompt_messages_vectors.json", "rb"))
local corpus = assert(Json.decode(handle:read("*a")), "the vectors must decode")
handle:close()

require("tests.lua.ai.prompt_messages_contract").register(helpers, { corpus = corpus })
