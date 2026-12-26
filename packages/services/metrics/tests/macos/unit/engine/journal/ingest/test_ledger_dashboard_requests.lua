--- tests/unit/metrics/engine/journal/ingest/test_ledger_dashboard_requests.lua

--- ==============================================================================
--- MODULE: Dashboard Purge And Export Outcome Tests
--- DESCRIPTION:
--- What a Purge and an Export include, answer and report, and what a purge found
--- in the store makes this computer forget.
---
--- FEATURES & RATIONALE:
--- 1. A purge reported done, or an export missing the last keys, misleads.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local MARK = "SELECT COUNT(*) || ':'"
local TOMBSTONE = "SELECT 1 FROM events_system WHERE action="
local RECORD = "INSERT OR REPLACE INTO meta(key, value) VALUES('metrics_purge_copies_removed', '1:5');"

--- A manager with a destination folder and a recorded removal of copies.
local function with(body, before)
	World.with(function(world)
		package.loaded["metrics.adapters.private_copies"] = { start = function() end,
			forget_purged = function() world.forgotten = (world.forgotten or 0) + 1; return true end }
		if before then before(world) end
	end, function(manager, world, state)
		world.files_port = package.loaded["core.fs.adapters.file_system"]
		body(manager, world, state)
	end)
end

local function request(manager, kind, answers)
	return manager.request_metrics_maintenance(kind, function(...) answers[#answers + 1] = { ... } end)
end

helpers.describe("what a request takes with it", function()
	for _, kind in ipairs({ "purge", "export" }) do
		helpers.it("journals the run being typed before the " .. kind, function()
			with(function(manager, world, state)
				state.buffer_events, state.buffer_text = { { "a", 100 } }, "a"
				world.turns = { World.turn(30, "batch", { type = "shortcut" }) }
				request(manager, kind, {})
				helpers.assert_eq(world.appended[1].type, "typing")
				helpers.assert_eq(#world.appended, kind == "purge" and 2 or 1)
				World.says(world, "start Metrics " .. kind .. " requested; waiting for the ingest to settle.")
			end)
		end)
	end
end)

helpers.describe("how a request ends", function()
	helpers.it("answers a purge as soon as its batch holds the tombstone", function()
		with(function(manager, world)
			local answers = {}
			world.turns = { World.turn(30, "batch", { type = "system_event" }) }
			world.rows[TOMBSTONE] = { {} }
			request(manager, "purge", answers)
			helpers.assert_eq(answers, { { true } })
		end)
	end)

	helpers.it("answers recorded while the tombstone waits for the disk", function()
		with(function(manager, world)
			local answers = {}
			world.disk_full = true
			request(manager, "purge", answers)
			helpers.assert_eq(answers, { { false, nil, "recorded" } })
			World.says(world, "warn Metrics purge recorded; it applies with the next pass.")
			helpers.assert_nil(World.logged(world, "Metrics purge refused"))
		end)
	end)

	helpers.it("accepts the next request once one has ended", function()
		with(function(manager)
			local answers = {}
			helpers.assert_eq({ request(manager, "export", answers), request(manager, "export", answers) },
				{ true, true })
			helpers.assert_eq(#answers, 2)
		end)
	end)

	helpers.it("copies nothing into a folder that is not there", function()
		with(function(manager, world)
			local missing
			world.files_port.exists = function(path) missing = path; return false end
			local answers = {}
			request(manager, "export", answers)
			helpers.assert_eq(answers, { { false } })
			helpers.assert_eq(World.sent(world, "VACUUM INTO"), false)
			World.says(world, "error Metrics export has no destination folder (" .. missing .. ").")
		end)
	end)
end)

helpers.describe("a purge newly in the store", function()
	local function found(before, body)
		with(function(manager, world)
			world.rows[MARK] = { { mark = "1:5" } }
			world.ctx = { word = "secret" }
			world.db.sql = {}
			if before then before(world) end
			manager.ingest_once()
			body(world)
		end)
	end

	helpers.it("drops the pending word, removes the copies and records the purge", function()
		found(nil, function(world)
			helpers.assert_eq({ world.ctx, world.forgotten }, { {}, 1 })
			helpers.assert_true(World.sent(world, RECORD), World.sql(world))
			helpers.assert_nil(World.logged(world, "Cannot forget the purged typing context"))
		end)
	end)

	helpers.it("says when the removal cannot be recorded", function()
		found(function(world) World.refuse(world, { RECORD }, "no space") end, function(world)
			World.says(world, "error Cannot forget the purged typing context: no space.")
		end)
	end)
end)
