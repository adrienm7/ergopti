--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_cache_refusal.lua

--- ==============================================================================
--- MODULE: Regression - data.sql is not replaced over a cache that refused
--- DESCRIPTION:
--- Before data.sql is replaced, a replay still pending in the cache is sent back
--- to its start: its byte offset means nothing in the new file. When a busy or
--- full database refused that change, the file was replaced all the same, and
--- the replay resumed in the middle of it, past rows it never read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.purge_ledger_ports")

helpers.describe("a cache that refuses to send its replay back", function()
	for _, key in ipairs({ "local_ledger_replay", "last_applied_data_sql_off" }) do
		helpers.it("keeps data.sql as it is, so its rows stay readable: " .. key, function()
			Ports.with(function(ledger, world)
				world.meta = { local_ledger_replay = "resumed", last_applied_data_sql_off = "4096" }
				ledger.advance(world.writer)
				world.refuse_sql = key
				local published, reason = world.copy.files.publish(10, 5)
				helpers.assert_eq({ published, world.count("publish 10 5") }, { nil, 0 })
				helpers.assert_true(type(reason) == "string" and reason:find("cache", 1, true) ~= nil, tostring(reason))
				world.refuse_sql = nil
				helpers.assert_eq(world.copy.files.publish(10, 5), "done")
				helpers.assert_true(world.meta.local_ledger_replay ~= "resumed")
				helpers.assert_eq(world.meta.last_applied_data_sql_off, "0")
			end)
		end)
	end

	helpers.it("refuses the purge when the vault pass's own position cannot be dropped", function()
		Ports.with(function(ledger, world)
			world.refuse_sql = "UPDATE meta SET value=''"
			helpers.assert_eq(ledger.advance(world.writer), "refused")
			helpers.assert_nil(world.copy, "no copy began")
		end)
	end)
end)
