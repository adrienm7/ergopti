--- tests/unit/metrics/engine/journal/test_log_manager_second_refusal.lua

--- ==============================================================================
--- MODULE: Two Refusals In A Row Tests
--- DESCRIPTION:
--- What the log manager keeps, answers and starts when a second refusal, or a
--- request made from a log line, comes before it has settled the first one.
---
--- FEATURES & RATIONALE:
--- 1. A context left by rows that were rolled back counts the same words twice.
--- 2. A request answered twice, or a history replayed by two jobs at once, comes
---    from a line of the log that asks for the next ingest.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire
local LIVE = { Editor = { streak = 3 } }

--- Runs once, when the next line of that level holding the fragment is logged.
local function on_line(level, fragment, action)
	local logger, asked = package.loaded["core.logger.engine.logger"], false
	local report = logger[level]
	logger[level] = function(tag, message, ...)
		report(tag, message, ...)
		if not asked and message:find(fragment, 1, true) then
			asked = true
			action()
		end
	end
end





-- =================================
-- =================================
-- ======= 1/ Typing Context =======
-- =================================
-- =================================

--- Lets every text be read until world.unreadable answers in its place.
local function refusing_reader(world)
	local json = require("hs.json")
	world.hs = { json = { encode = json.encode, decode = function(text)
		if world.unreadable then return world.unreadable() end
		return json.decode(text)
	end } }
end

helpers.describe("a typing context that cannot be put back", function()
	for name, unreadable in pairs({
		["its reading raises"] = function() error("no memory left", 0) end,
		["its reading answers nothing"] = function() end,
	}) do
		helpers.it("is empty after a rolled back ingest when " .. name, function()
			World.with(refusing_reader, function(manager, world)
				world.ctx, world.unreadable, world.refuse = LIVE, unreadable, "today_log_offset"
				world.turns = { { { { entry = { type = "typing" } } }, 42, "eof" } }
				manager.ingest_once()
				helpers.assert_eq(#world.walked, 1)
				helpers.assert_true(logged(world, "error Ingest batch rolled back") ~= nil)
				helpers.assert_eq(world.ctx, {})
			end)
		end)

		helpers.it("is empty after a refused day change when " .. name, function()
			World.with(refusing_reader, function(manager, world)
				world.turns, world.rollover_accepts = { { {}, 0, "eof" } }, false
				manager.day_rollover()
				world.ctx, world.unreadable, world.refuse = LIVE, unreadable, "today_log_offset"
				world.rows.rollover_settlement_receipt = {}
				world.rows.ngram_ctx_json = { { value = "{}" } }
				local receipt = { path = "p", resolved = "r", dev = 1, ino = 2, offset = 3, batch = "b" }
				helpers.assert_eq(world.reset("2026-03-05", receipt), false)
				helpers.assert_true(logged(world, "error Rollover cache reset remains pending") ~= nil)
				helpers.assert_eq(world.ctx, {})
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Waiting Rows ========
-- ================================
-- ================================

helpers.describe("a typed row the journal refused", function()
	helpers.it("keeps the hour it was typed at when the Mac changes time zone before the next try", function()
		World.with(nil, function(manager, world, state)
			world.disk_full, state.buffer_started_epoch = true, world.now
			state.buffer_events, state.buffer_text = { { "a", 10, {} } }, "a"
			manager.flush_buffer()
			local typed_at = require("metrics.engine.journal.timestamp").format_epoch(world.now)
			fire(world)
			helpers.assert_eq(#world.appended, 0)
			world.disk_full = false
			local date = os.date
			os.date = function(format, at) return date(format, (at or os.time()) + 3 * 3600) end
			local ok, failure = pcall(fire, world)
			os.date = date
			assert(ok, failure)
			helpers.assert_eq(#world.appended, 1)
			helpers.assert_eq(world.appended[1].timestamp, typed_at)
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 3/ Requests From A Log Line =======
-- ===========================================
-- ===========================================

helpers.describe("an ingest asked from a line of the log", function()
	helpers.it("does not answer a refused Export twice", function()
		World.with(nil, function(manager)
			package.loaded["core.fs.adapters.file_system"].exists = function() return false end
			on_line("error", "Metrics export has no destination folder", manager.ingest_once)
			local replies = {}
			manager.request_metrics_maintenance("export", function(...) replies[#replies + 1] = { ... } end)
			helpers.assert_eq(replies, { { false } })
		end)
	end)

	helpers.it("does not replay the history twice at the same time", function()
		World.with(function(world)
			World.replaying(world, 0)
			world.steps = { function() return "failed", "first attempt" end }
		end, function(manager, world)
			world.rows.local_ledger_replay = { { value = "{" } }
			world.steps = { World.more(world), World.more(world) }
			on_line("warn", "replay state is unreadable", manager.ingest_once)
			local ran, refusal = pcall(manager.ingest_once)
			helpers.assert_eq(#world.steps, 1, "one replay has started")
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(refusal):find("one aggregate recovery at a time", 1, true) ~= nil, tostring(refusal))
			helpers.assert_eq(manager.is_recovering(), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Refused Start ========
-- =================================
-- =================================

helpers.describe("a start refused before the cache is opened", function()
	helpers.it("keeps nothing of this Mac's identity in memory", function()
		local held = setmetatable({}, { __mode = "v" })
		World.with(function(world)
			local json = require("hs.json")
			world.hs = { json = { decode = json.decode, encode = function(value)
				if type(value) == "table" and value.host_signature then held.identity = value end
				return json.encode(value)
			end } }
			package.loaded["metrics.adapters.private_copies"] = { start = function()
				held.published = held.identity ~= nil
				error("copies cannot be listed")
			end }
		end, function(_, world)
			helpers.assert_eq({ world.initialised, held.published }, { false, true })
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(held.identity)
		end)
	end)
end)
