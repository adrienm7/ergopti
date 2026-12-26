--- tests/unit/metrics/engine/storage/test_ledger_rewrite_corpus.lua

--- ==============================================================================
--- MODULE: Metrics Ledger Rewrite Contract (Linux)
--- DESCRIPTION:
--- Runs the shared metrics ledger rewrite contract. The other Lua driver runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.ledger_rewrite_contract").register(helpers)
require("tests.lua.metrics.transfer.ledger_rewrite_edge_contract").register(helpers)
