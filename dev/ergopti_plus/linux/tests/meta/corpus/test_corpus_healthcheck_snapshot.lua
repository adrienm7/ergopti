--- tests/meta/corpus/test_corpus_healthcheck_snapshot.lua

--- ==============================================================================
--- MODULE: Healthcheck Snapshot Corpus (Linux)
--- DESCRIPTION:
--- Runs the shared healthcheck snapshot contract with the corpus decoded by the
--- decoder this driver uses. The macOS suite runs the same one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root()
	.. "/../_shared/tests/corpus/healthcheck/snapshot_vectors.json", "rb"))
local corpus = assert(Json.decode(handle:read("*a")), "the vectors must decode")
handle:close()

require("tests.lua.diagnostics.healthcheck_snapshot_contract").register(helpers, { corpus = corpus })
