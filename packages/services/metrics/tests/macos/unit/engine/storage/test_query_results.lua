--- tests/unit/metrics/engine/storage/test_query_results.lua

--- ==============================================================================
--- MODULE: Keystats Query Results (macOS)
--- DESCRIPTION:
--- Runs the shared query-results contract on a real SQLite, in the in-process
--- dialect the macOS reader renders through hs.sqlite3.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_real_store = require("tests.support.metrics.sqlite_cli_fixture")

require("tests.lua.metrics.query_results_contract").register(helpers, {
	shared = helpers.shared,
	dialect = "native",
	with_store = function(script, body)
		-- The fixture has laid the schema of the store already; the script lays it
		-- again, which every statement of the schema allows.
		with_real_store(function(_, world)
			world.write(script)
			body(world.rows)
		end)
	end,
})
