--- tests/unit/metrics/engine/journal/test_log_manager_maintenance_timing.lua

--- ==============================================================================
--- MODULE: Dashboard Purge And Export Timing Tests
--- DESCRIPTION:
--- When the dashboard's Purge and Export are answered, and what the Purge writes.
---
--- FEATURES & RATIONALE:
--- 1. An answer before the journal is read through would report rows still due.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

--- Requests one operation while the journal still has a batch to read.
local function request(kind, body)
	World.with(nil, function(manager, world)
		local answers = {}
		world.turns = { { { { entry = { type = "shortcut" } } }, 30, "batch" } }
		helpers.assert_eq(manager.request_metrics_maintenance(kind, function(...) answers[#answers + 1] = { ... } end),
			true)
		body(manager, world, answers)
	end)
end

helpers.describe("a dashboard request over a journal with more to read", function()
	for _, kind in ipairs({ "purge", "export" }) do
		helpers.it("is not answered after a partial ingest: " .. kind, function()
			request(kind, function(_, _, answers)
				helpers.assert_eq(#answers, 0)
			end)
		end)
	end

	helpers.it("journals the purge as a system event", function()
		request("purge", function(_, world)
			local row = world.appended[#world.appended]
			helpers.assert_eq({ row.type, row.action }, { "system_event", "metrics_purge" })
		end)
	end)
end)
