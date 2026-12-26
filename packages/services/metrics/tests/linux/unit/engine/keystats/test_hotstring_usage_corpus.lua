--- tests/unit/metrics/engine/keystats/test_hotstring_usage_corpus.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared hotstring usage contract with the vectors decoded by the
--- shared decoder. The macOS suite runs the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/metrics/hotstring_usage_vectors.json", "rb"))
local vectors = assert(Json.decode(handle:read("*a")), "the hotstring usage vectors must decode")
handle:close()

require("tests.lua.metrics.hotstring_usage_contract").register(helpers, { vectors = vectors })
require("tests.lua.metrics.readers.view_rules_contract").register(helpers)
