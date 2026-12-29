--- tests/unit/metrics/engine/journal/ingest/test_ledger_reopen.lua

--- ==============================================================================
--- MODULE: A Cache Lost While The Metrics Were Off
--- DESCRIPTION:
--- The metrics are switched on again in the same session over a new cache file: it
--- must record the history it lacks before any row, or refuse to take rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

helpers.describe("switching the metrics on over a new cache", function()
	helpers.it("ingests nothing when the missing history cannot be recorded", function()
		World.with(nil, function(manager, world)
			manager.stop()
			world.attributes = function(path)
				return not path:find("db.sqlite", 1, true) and { mode = "file", size = 1 } or nil
			end
			world.refuse = "local_ledger_replay"
			helpers.assert_eq({ manager.ensure_ingest_running(), world.closed }, { false, true })
			World.says(world, "error The re-opened SQLite cache cannot record the history it lacks")
			world.refuse = nil
			world.rows["key='local_ledger_replay'"] = { { value = '{"version":1,"offset":0}' } }
			helpers.assert_eq({ manager.ensure_ingest_running(), world.closed }, { true, false }, "the next try succeeds")
		end)
	end)
end)
