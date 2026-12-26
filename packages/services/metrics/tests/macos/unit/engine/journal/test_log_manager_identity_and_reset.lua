--- tests/unit/metrics/engine/journal/test_log_manager_identity_and_reset.lua

--- ==============================================================================
--- MODULE: Device Identity And Rollover Reset Tests
--- DESCRIPTION:
--- Which device identity a start adopts or refuses, what the rotation's cache
--- reset commits, and where the replay of the local ledger resumes.
---
--- FEATURES & RATIONALE:
--- 1. A wrong identity hides the whole history, so every doubt must refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

local HOST = "HOST-UUID-1234"
local FOLDER = "/virtual/metrics/by_device/"

local function identity(device_id, host)
	return require("hs.json").encode({ device_id = device_id, host_signature = host })
end

--- The device whose cache folder the manager uses.
local function cache_of(manager)
	return manager.kept_cache_copies()[1]:match("^/virtual/cache/([^/]+)/")
end





-- ====================================
-- ====================================
-- ======= 1/ Device Identity =========
-- ====================================
-- ====================================

helpers.describe("device identity at start", function()
	helpers.it("adopts the identity this computer already published", function()
		with_manager(function(manager, world)
			helpers.assert_eq({ world.initialised, cache_of(manager), #world.created }, { true, "mine", 0 })
		end, function(world)
			world.devices = { ".", "..", "theirs", "mine" }
			world.files[FOLDER .. "theirs/device.json"] = identity("theirs", "ANOTHER-HOST")
			world.files[FOLDER .. "mine/device.json"] = identity("mine", HOST)
		end)
	end)

	helpers.it("creates a version 4 identity when only other computers are listed", function()
		with_manager(function(manager, world)
			helpers.assert_eq(world.initialised, true)
			local id = cache_of(manager)
			helpers.assert_true(id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-4%x%x%x%-[89ab]%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$")
				~= nil, id)
			helpers.assert_eq(world.created[1].path, FOLDER .. id .. "/device.json")
			local published = require("hs.json").decode(world.created[1].body)
			helpers.assert_eq({ published.device_id, published.host_signature, published.os }, { id, HOST, "darwin" })
		end, function(world)
			world.devices = { "theirs", "empty" }
			world.files[FOLDER .. "theirs/device.json"] = identity("theirs", "ANOTHER-HOST")
		end)
	end)

	for _, case in ipairs({
		{ "cannot be read", false }, { "is not JSON", "{" }, { "has no identifier", '{"host_signature":"h"}' },
		{ "has an empty identifier", '{"device_id":"","host_signature":"h"}' },
		{ "names no host", '{"device_id":"d"}' }, { "names an empty host", '{"device_id":"d","host_signature":""}' },
	}) do
		helpers.it("refuses to start when a listed identity " .. case[1], function()
			with_manager(function(_, world)
				helpers.assert_eq({ world.initialised, #world.created }, { false, 0 })
			end, function(world)
				world.devices = { "doubt" }
				world.files[FOLDER .. "doubt/device.json"] = case[2]
			end)
		end)
	end

	for _, case in ipairs({
		{ "adopts the identity published at the same time", true },
		{ "refuses another identifier published at the same time", false, "other", HOST },
		{ "refuses another host published at the same time", false, nil, "ANOTHER-HOST" },
	}) do
		helpers.it(case[1], function()
			with_manager(function(_, world)
				helpers.assert_eq(world.initialised, case[2])
			end, function(world)
				world.create = function(path, body)
					if not path:match("/device%.json$") then return true, "created" end
					local mine = require("hs.json").decode(body)
					world.files[path] = identity(case[3] or mine.device_id, case[4] or mine.host_signature)
					return false, "exists"
				end
			end)
		end)
	end

	helpers.it("refuses to start when the identity is not published", function()
		with_manager(function(_, world)
			helpers.assert_eq(world.initialised, false)
		end, function(world)
			world.create = function() return false, "error" end
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Rotation Reset ==========
-- ====================================
-- ====================================

local RECEIPT = { path = "/p", resolved = "/r", dev = 1, ino = 2, offset = 3, batch = "b" }

--- Rotates once so the manager hands its reset to the rotation owner.
local function with_reset(body, before)
	with_manager(function(manager, world)
		helpers.assert_eq(manager.day_rollover(), true)
		world.db.sql = {}
		world.ctx = { word = "live" }
		world.rows.ngram_ctx_json = { { value = '{"word":"stored"}' } }
		if before then before(world) end
		body(world, function(receipt) return world.reset("2026-03-05", receipt or RECEIPT) end, manager)
	end)
end

local function ran(world, fragment)
	return table.concat(world.db.sql, "\n"):find(fragment, 1, true) ~= nil
end

helpers.describe("cache reset of a rotation", function()
	helpers.it("settles the context and restarts the new day in one commit", function()
		with_reset(function(world, reset)
			helpers.assert_eq(reset(), true)
			helpers.assert_eq({ world.settled, world.db.sql[1], world.db.sql[#world.db.sql] },
				{ 1, "BEGIN TRANSACTION;", "COMMIT;" })
			for _, fragment in ipairs({ "SET value='0' WHERE key='today_log_offset'",
				"SET value='2026-03-05' WHERE key='today_log_date'", "SET value='{}' WHERE key='ngram_ctx_json'",
				"VALUES('rollover_settlement_receipt'" }) do
				helpers.assert_true(ran(world, fragment), fragment)
			end
		end)
	end)

	helpers.it("does not settle the same receipt twice", function()
		with_reset(function(world, reset)
			local identity_text = require("hs.json").encode({ "/p", "/r", 1, 2, 3, "b" })
			world.rows.rollover_settlement_receipt = { { value = identity_text } }
			helpers.assert_eq(reset(), true)
			helpers.assert_eq(world.settled, 0)
		end)
	end)

	helpers.it("refuses an incomplete receipt without touching the cache", function()
		with_reset(function(world, reset)
			for field in pairs(RECEIPT) do
				local broken = {}
				for key, value in pairs(RECEIPT) do broken[key] = value end
				broken[field] = nil
				helpers.assert_eq(reset(broken), false, field)
			end
			helpers.assert_eq(world.reset("2026-03-05", "receipt"), false)
			helpers.assert_eq(#world.db.sql, 0)
		end)
	end)

	helpers.it("waits while totals are not flushed yet", function()
		with_reset(function(world, reset)
			helpers.assert_eq(reset(), false)
			helpers.assert_eq(#world.db.sql, 0)
		end, function(world) world.pending_aggregate = true end)
	end)

	for _, case in ipairs({
		{ "a batch still waits for the ledger", function(world)
			world.rows.local_data_sql_outbox = { { value = "older" } }
		end },
		{ "the stored context is missing", function(world) world.rows.ngram_ctx_json = nil end },
		{ "the context cannot be settled", function(world) world.settle_refused = true end },
		{ "the totals cannot be flushed", function(world) world.aggregate_pending = true end },
		{ "the receipt cannot be recorded", function(world) world.refuse = "rollover_settlement_receipt'," end },
		{ "the commit is refused", function(world) world.refuse = "COMMIT;" end },
	}) do
		helpers.it("rolls back and keeps the live context when " .. case[1], function()
			with_reset(function(world, reset)
				helpers.assert_eq(reset(), false)
				helpers.assert_eq(world.db.sql[#world.db.sql], "ROLLBACK;")
				helpers.assert_eq(world.ctx, { word = "live" })
			end, case[2])
		end)
	end
end)

helpers.describe("cache replay and ledger rewrite admission", function()
	helpers.it("schedules a whole replay for a cache of an older revision", function()
		with_reset(function(world, reset, manager)
			helpers.assert_eq(reset(), true)
			helpers.assert_eq(world.settled, 0)
			helpers.assert_true(ran(world, "VALUES('local_ledger_replay'"), "the replay is recorded")
			helpers.assert_true(ran(world, "SET value='0' WHERE key='aggregate_cache_revision'"))
			helpers.assert_eq(manager.ledger_for_rewrite().is_idle(), false)
		end, function(world) world.rows.aggregate_cache_revision = { { value = "5" } } end)
	end)

	helpers.it("admits a ledger whose tail holds only comments or the first header", function()
		with_reset(function(world)
			for content, complete in pairs({ [""] = true, ["-- note\n\n"] = true,
				["-- h\nPRAGMA foreign_keys = OFF;\n"] = true, ["INSERT INTO x;"] = false,
				["PRAGMA foreign_keys = OFF;\nBEGIN;"] = false }) do
				helpers.assert_eq(world.origin(content), complete, content)
			end
		end)
	end)

	helpers.it("lets the ledger be rewritten only when nothing waits", function()
		with_reset(function(world, _, manager)
			local ledger = manager.ledger_for_rewrite()
			helpers.assert_eq(ledger.is_idle(), true)
			helpers.assert_true(ledger.path:find("/data.sql", 1, true) ~= nil)
			world.rows.local_data_sql_outbox = { { value = "older" } }
			helpers.assert_eq(ledger.is_idle(), false)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Replay Resume ===========
-- ====================================
-- ====================================

local function batch(from, to, stamp)
	return "-- === ingest batch " .. stamp .. " (offset " .. from .. " -> " .. to .. ", 1 entry(ies)) ===\n"
		.. "BEGIN TRANSACTION;\nCOMMIT;\n"
end

local function rollover(previous, date)
	return "-- === day rollover " .. previous .. " -> " .. date .. " ===\n"
end

helpers.describe("local ledger resume point", function()
	helpers.it("takes the last committed offset of the current day", function()
		with_manager(function(manager)
			local cursor = manager._local_ledger_replay_cursor
			local first = batch(0, 40, "2026-03-04 10:00:00.000")
			local both = first .. batch(40, 90, "2026-03-05 09:00:00.000")
			local at = cursor(both, #both)
			helpers.assert_eq({ at.offset, at.date, at.trailing_rollover }, { 90, "2026-03-04", false })
			helpers.assert_eq(cursor(both, #first).offset, 40, "bytes past the complete batch are ignored")
			local none = cursor(nil, nil)
			helpers.assert_eq({ none.offset, none.date }, { 0, nil })
		end)
	end)

	helpers.it("restarts at zero after a day rollover, trailing or not", function()
		with_manager(function(manager)
			local cursor = manager._local_ledger_replay_cursor
			local old = batch(0, 40, "2026-03-04 10:00:00.000")
			local marker = old .. rollover("2026-03-04", "2026-03-05")
			local at = cursor(marker, #old)
			helpers.assert_eq({ at.offset, at.date, at.trailing_rollover }, { 0, "2026-03-05", true })
			local later = marker .. rollover("", "2026-03-06") .. batch(0, 7, "2026-03-06 08:00:00.000")
			local new = cursor(later, #later)
			helpers.assert_eq({ new.offset, new.date }, { 7, "2026-03-06" })
			local broken = cursor(old .. rollover("yesterday", "2026-03-05"), #old)
			helpers.assert_eq(broken.trailing_rollover, false)
		end)
	end)
end)
