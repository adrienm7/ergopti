--- tests/unit/metrics/engine/capture_engine/test_synthetic_text_accounting.lua

--- ==============================================================================
--- MODULE: Synthetic Text Accounting, Layout and Corrections
--- DESCRIPTION:
--- Without these, an expansion counts a deletion nobody made, leaves the live
--- speed asleep or is lost without a word in the log, a corrected letter still
--- counts as typed, and a row names the wrong keyboard layout.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local BACKSPACE = 51

--- Runs each deferred synthetic row at once and keeps it.
local function build_rows_now()
	local rows = {}
	package.loaded["metrics.engine.journal.log_manager"].defer_typing_builder = function(builder)
		rows[#rows + 1] = builder()
		return true
	end
	return rows
end

--- Keeps every message of the given logger levels.
local function record(...)
	local lines = {}
	for _, level in ipairs({ ... }) do
		package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
	end
	return lines
end

helpers.describe("synthetic text: accounting", function()
	World.it("deletes whole characters only, and none when no count is given", function(w)
		local rows, lines = build_rows_now(), record("debug")
		w.engine.notify_synthetic("é", "hotstring", 2.9)
		w.engine.notify_synthetic("é", "hotstring", nil)
		helpers.assert_eq({ #rows[1].buffer_events, #rows[2].buffer_events }, { 3, 1 })
		helpers.assert_eq(lines, {
			"Recording synthetic text from 'hotstring' (2 delete(s), 2 byte(s))…",
			"Recording synthetic text from 'hotstring' (0 delete(s), 2 byte(s))…",
		})
	end)

	World.it("wakes the live speed for a single character", function(w)
		build_rows_now()
		w.type("a")
		w.wait(60000)
		w.engine.notify_synthetic("b", "llm", 0)
		helpers.assert_eq(w.state.typing_last_active, w.now)
	end)

	World.it("removes the only letter typed when an expansion erases it", function(w)
		build_rows_now()
		w.type("a")
		w.engine.notify_synthetic("", "hotstring", 1)
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys }, { 0, 1 })
	end)
end)

helpers.describe("synthetic text: refusals in the log", function()
	World.it("names what was wrong with the text or refused it", function(w)
		local lines = record("error", "warn")
		local log = package.loaded["metrics.engine.journal.log_manager"]
		local rows = build_rows_now()
		helpers.assert_eq(w.engine.notify_synthetic("\255", "llm", 0), true)
		helpers.assert_eq({ rows[1].buffer_events[1][1], #w.state.recent_typing_eff }, { "\255", 1 })
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", "1"), false)
		local flush = log.defer_flush_buffer
		log.defer_flush_buffer = function() return false end
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", 0), false)
		helpers.assert_eq(#rows, 1, "nothing is queued before the text typed earlier")
		log.defer_flush_buffer, log.defer_typing_builder = flush, function() return false end
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", 0), false)
		helpers.assert_eq(lines, {
			"notify_synthetic: malformed UTF-8 in synthetic text — queuing an opaque fallback entry.",
			"notify_synthetic(): deletes must be a number or nil.",
			"notify_synthetic(): prior typing was not accepted by the outbox.",
			"notify_synthetic(): synthetic typing was not accepted by the outbox.",
		})
	end)
end)

helpers.describe("typed rows: corrections and layout", function()
	World.it("takes back the only character typed", function(w)
		w.type("a")
		w.key(BACKSPACE, "\8")
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys }, { 0, 1 })
	end)

	World.it("names the layout in use when the row opened", function(w)
		local layout, changed = "Ergopti", nil
		w.engine.stop()
		package.loaded["layouts.adapters.input_source_broker"].subscribe = function(_, callback)
			changed = callback
			return true
		end
		w.hs.keycodes.currentLayout = function()
			if layout == "raises" then error("no input source") end
			return layout
		end
		w.engine.start({ is_paused = function() return false end })
		w.state.is_secure_field = false
		local named = {}
		for _, step in ipairs({ "Ergopti", "French", "raises", false }) do
			layout = step
			if step ~= "Ergopti" then changed() end
			w.type("a")
			w.click()
			named[#named + 1] = w.rows[#w.rows].layout
		end
		helpers.assert_eq(named, { "Ergopti", "French", "French", "French" })
	end)

	World.it("names no layout when none can be read at the start", function(w)
		for _, read in ipairs({ function() error("no input source") end, function() return nil end }) do
			w.engine.stop()
			w.hs.keycodes.currentLayout = read
			w.engine.start({ is_paused = function() return false end })
			w.state.is_secure_field = false
			w.type("a")
			helpers.assert_eq(w.state.session_layout, "Unknown")
			w.click()
		end
	end)
end)
