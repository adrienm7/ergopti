--- tests/unit/metrics/engine/storage/test_ledger_check.lua

--- ==============================================================================
--- MODULE: Ledger Check
--- DESCRIPTION:
--- Replays the shared cases of the read-back that decides whether a rewritten
--- ledger may replace the statistics.
--- ==============================================================================

require("tests.lua.metrics.transfer.ledger_check_contract").register(require("tests.helpers"))
