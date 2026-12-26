--- tests/unit/metrics/engine/log_manager/test_ledger_a_walk.lua

--- ==============================================================================
--- MODULE: Ledger Rebuild Count Tests
--- DESCRIPTION:
--- That rebuilding the statistics from stored rows counts each row once, under
--- the device that typed it, and publishes nothing when a step is refused.
---
--- FEATURES & RATIONALE:
--- 1. A doubled or lost batch shows in the dashboard as wrong key counts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")
local Ledger = require("tests.support.metrics.ledger_a_world")

local logged = World.logged

local function insert(id)
	return "INSERT OR IGNORE INTO events_typing(device_id,id,ts) VALUES ('mine'," .. id .. ",'" .. Ledger.AT .. "');\n"
end

local MARKER = "-- === day rollover 2026-03-04 -> 2026-03-05 ===\n"

local function transaction(first, last)
	local parts = { "BEGIN TRANSACTION;\n" }
	for id = first, last do parts[#parts + 1] = insert(id) end
	parts[#parts + 1] = "COMMIT;\n"
	return table.concat(parts)
end

--- Stores `content` as this computer's ledger.
local function ledger(content)
	return function(world)
		world.attributes = function() return { mode = "file", size = #content } end
		world.read = function() return content end
	end
end

local function two_days(first_day, last_id)
	return ledger(transaction(1, first_day) .. MARKER .. transaction(first_day + 1, last_id))
end





-- =================================
-- =================================
-- ======= 1/ Day Boundaries =======
-- =================================
-- =================================

helpers.describe("a rebuild across a day boundary", function()
	helpers.it("counts each row once and starts the new day without carried letters", function()
		Ledger.rebuild({ typing = Ledger.rows(4) }, function(_, world)
			helpers.assert_eq({ #world.entries, world.published_rows, world.settled }, { 4, 5, 1 })
			helpers.assert_eq(world.walk_ctx, { "empty", "carried", "empty", "carried" })
			helpers.assert_eq(world.flushes, 2)
			helpers.assert_eq(#world.publications, 1)
		end, two_days(2, 4))
	end)

	helpers.it("publishes the settled counts when the day ends exactly on a full batch", function()
		Ledger.rebuild({ typing = Ledger.rows(500) }, function(_, world)
			helpers.assert_eq(world.published_rows, 501)
		end, ledger(transaction(1, 500) .. MARKER))
	end)

	for _, case in ipairs({
		{ "the open counts cannot be settled", "cannot settle typing boundary",
			function(world) world.settle_refused = true end },
		{ "the day's counts cannot be saved", "typing boundary flush failed",
			function(world) world.flush_refused = true end },
	}) do
		helpers.it("publishes nothing when " .. case[1], function()
			Ledger.rebuild({ typing = Ledger.rows(4) }, function(_, world)
				helpers.assert_true(logged(world, case[2]) ~= nil, case[2])
				helpers.assert_eq(#world.publications, 0)
			end, function(world) two_days(2, 4)(world); case[3](world) end)
		end)
	end

	helpers.it("refuses rows the ledger does not hold past a boundary", function()
		Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
			helpers.assert_true(logged(world, "typing ahead of canonical rollover facts") ~= nil)
			helpers.assert_eq(#world.publications, 0)
		end, function(world)
			ledger("BEGIN TRANSACTION;\nCOMMIT;\n" .. MARKER)(world)
			world.stored.outbox = transaction(2, 2)
		end)
	end)

	helpers.it("names why a boundary in the ledger cannot be read", function()
		Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
			helpers.assert_true(logged(world, "unsupported or ambiguous typing SQL") ~= nil)
			helpers.assert_eq(#world.publications, 0)
		end, ledger("BEGIN TRANSACTION;\n/* note */\nCOMMIT;\n" .. MARKER))
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Batch Counts =======
-- ===============================
-- ===============================

helpers.describe("the batches of a rebuild", function()
	helpers.it("add every row exactly once over several commits", function()
		Ledger.rebuild({ typing = Ledger.rows(1001) }, function(_, world)
			helpers.assert_eq({ world.published_rows, world.flushes, world.stage.open }, { 1001, 3, false })
		end)
	end)

	for _, kind in ipairs({
		{ "app_switch", "app-switch aggregate flush failed" },
		{ "window_switch", "window-switch aggregate flush failed" },
		{ "system", "system aggregate flush failed" },
	}) do
		helpers.it("stops at the " .. kind[1] .. " row whose batch is refused", function()
			local stored = { typing = Ledger.rows(499), [kind[1]] = Ledger.rows(1) }
			Ledger.rebuild(stored, function(_, world)
				helpers.assert_true(logged(world, kind[2]) ~= nil, kind[2])
				helpers.assert_eq({ #world.publications, world.published_rows }, { 0, 0 })
			end, function(world) world.flush_refused = true end)
		end)
	end

	helpers.it("rolls the staged batch back when its totals cannot be written", function()
		Ledger.rebuild({ typing = Ledger.rows(2) }, function(_, world)
			helpers.assert_eq(world.stage.open, false)
			helpers.assert_eq(#world.publications, 0)
		end, function(world) world.flush_refused = true end)
	end)

	helpers.it("rolls the staged batch back when its commit is refused", function()
		Ledger.rebuild({ typing = Ledger.rows(2) }, function(_, world)
			helpers.assert_eq(world.stage.open, false)
		end, function(world)
			local commits = 0
			world.refuse_stage = function(sql)
				if sql == "COMMIT;" and #world.entries > 0 then commits = commits + 1 end
				return commits == 1 and sql == "COMMIT;"
			end
		end)
	end)
end)

helpers.describe("the rows of a rebuild", function()
	helpers.it("replays window switches and network changes oldest first", function()
		local late = "2026-03-04 12:00:00.000"
		local change = { kind = "network_change",
			meta_json = '{"connection_state":"disconnected","prev_connection_state":"connected"}' }
		local first, second = Ledger.row(1, change), Ledger.row(2, change)
		second.ts = late
		Ledger.rebuild({ window_switch = { Ledger.row(2, { ts = late }), Ledger.row(1) },
			network = { second, first } }, function(_, world)
			local walked = {}
			for index, entry in ipairs(world.entries) do walked[index] = entry.timestamp end
			helpers.assert_eq(walked, { Ledger.AT, late, Ledger.AT, late })
		end)
	end)

	helpers.it("counts a Wi-Fi change only for a change of the connection", function()
		local down = '{"connection_state":"disconnected","prev_connection_state":"connected"}'
		local same = '{"connection_state":"connected","prev_connection_state":"connected"}'
		Ledger.rebuild({ network = {
			Ledger.row(1, { kind = "network_change", meta_json = down }),
			Ledger.row(2, { kind = "network_change", meta_json = same }),
			Ledger.row(3, { kind = "network_change", meta_json = "{" }),
			Ledger.row(4, { kind = "vpn", meta_json = down }),
			Ledger.row(5, { kind = "dns", meta_json = down }),
		} }, function(_, world)
			helpers.assert_eq(#world.entries, 1)
			helpers.assert_eq(#world.publications, 1)
		end)
	end)

	helpers.it("still counts a system row whose details are damaged", function()
		Ledger.rebuild({ system = { Ledger.row(1, { action = "lock", metadata_json = "{" }),
			Ledger.row(2, { action = "wake", metadata_json = "5" }) } }, function(_, world)
			helpers.assert_eq({ world.entries[1].action, world.entries[2].action }, { "lock", "wake" })
			helpers.assert_eq(#world.publications, 1)
		end)
	end)

	helpers.it("says how many Linux rows had no UTC offset, not how many had one", function()
		local rows = Ledger.rows(3)
		rows[1].utc_offset_min = nil
		Ledger.rebuild({ typing = rows, os = "linux" }, function(_, world)
			helpers.assert_true(logged(world, "info 1 row(s) of Linux device mine predate") ~= nil)
		end)
	end)

	helpers.it("remembers which keys could not open a sealed row", function()
		Ledger.rebuild({ typing = { Ledger.row(1, { events_json = "sealed" }) } }, function(_, world)
			helpers.assert_true(world.publications[1].sql:find(
				"VALUES('aggregate_unread:mine','key-1');", 1, true) ~= nil)
		end, function(world)
			package.loaded["metrics.engine.privacy.text_cipher"].readable_keys = function() return "key-1" end
			world.decrypt = function() return "" end
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Damaged Rows =======
-- ===============================
-- ===============================

helpers.describe("a stored typing row that cannot be trusted", function()
	for _, case in ipairs({
		{ "is a number", "5", "typing event shape refused" },
		{ "holds a bare value", "[1]", "typing event shape refused" },
		{ "has no event list at all", "", "typing event shape refused" },
		{ "is cut short", "[{", "typing event decoding failed" },
		{ "cannot be decrypted", "raise", "typing event decryption failed" },
	}) do
		helpers.it("publishes nothing and says why when it " .. case[1], function()
			Ledger.rebuild({ typing = { Ledger.row(1, { events_json = case[2] }) } }, function(_, world)
				helpers.assert_eq(logged(world, "Device aggregate recovery failed:"),
					"error Device aggregate recovery failed: " .. case[3] .. ".")
				helpers.assert_eq(#world.publications, 0)
			end, function(world)
				world.decrypt = function(value)
					if value == "raise" then error("no key") end
					return value
				end
			end)
		end)
	end

	helpers.it("is asked of the cipher without one log line per unopened row", function()
		local loud = 0
		Ledger.rebuild({ typing = Ledger.rows(3) }, function() helpers.assert_eq(loud, 0) end, function()
			package.loaded["metrics.engine.privacy.text_cipher"].decrypt = function(value, quiet)
				if not quiet then loud = loud + 1 end
				return value
			end
		end)
	end)

	helpers.it("does not exist between batches that only blank lines separate", function()
		Ledger.rebuild({ typing = Ledger.rows(2) }, function(_, world)
			helpers.assert_eq(world.settled, 0)
			helpers.assert_eq(world.walk_ctx, { "empty", "carried" })
		end, ledger(transaction(1, 1) .. "\n" .. transaction(2, 2)))
	end)
end)
