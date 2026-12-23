--- tests/meta/corpus/test_corpus_ledger_rewrite.lua

--- ==============================================================================
--- MODULE: Metrics Ledger Rewrite Contract (Linux)
--- DESCRIPTION:
--- Runs the shared metrics ledger rewrite contract. The other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.ledger_rewrite_contract").register(helpers)
