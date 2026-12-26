--- tests/unit/metrics/engine/keystats/test_wpm_canon_corpus.lua

--- ==============================================================================
--- MODULE: Words Per Minute Canon Corpus (macOS)
--- DESCRIPTION:
--- Runs the shared words-per-minute canon contract with the vectors decoded
--- by the decoder this driver uses. The Linux suite runs the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.shared("tests/corpus/keystats/wpm_vectors.json"), "rb"))
local vectors = assert(Json.decode(handle:read("*a")), "the words-per-minute vectors must decode")
handle:close()

require("tests.lua.metrics.wpm_canon_contract").register(helpers, { vectors = vectors })
require("tests.lua.metrics.typing.wpm_contract").register(helpers, { shared = helpers.shared })
require("tests.lua.metrics.typing.row_time_contract").register(helpers)
require("tests.lua.metrics.typing.finger_map_contract").register(require("tests.helpers"))
