--- tests/unit/metrics/engine/keystats/test_ledger_row_corpus.lua

--- ==============================================================================
--- MODULE: Ledger Row Format Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared ledger row contract with the JSON codec this driver writes
--- events_json with. The macOS and Windows suites replay the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/keystats/ledger_row_vectors.json", "rb"))
local vectors = assert(Json.decode(handle:read("*a")), "the ledger row vectors must decode")
handle:close()

require("tests.lua.metrics.ledger_row_contract").register(helpers, { vectors = vectors, encode = Json.encode })
