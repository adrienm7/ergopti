--- tests/unit/metrics/engine/storage/test_journal_rows.lua

--- ==============================================================================
--- MODULE: Journal Rows And Seals
--- DESCRIPTION:
--- Replays the shared cases of the ledger's row limits and of the sealed rows.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.journal_seal_contract").register(helpers)
require("tests.lua.metrics.row_format_edge_contract").register(helpers)
