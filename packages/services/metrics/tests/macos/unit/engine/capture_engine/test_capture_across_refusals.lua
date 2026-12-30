--- tests/unit/metrics/engine/capture_engine/test_capture_across_refusals.lua

--- ==============================================================================
--- MODULE: Capture Across Refusals, Clicks and Silent Keys
--- DESCRIPTION:
--- Without these, two halves of a word typed around a pause become one suggested
--- trigger, a key refused by the pause blocks the resume, a stopped engine keeps
--- typing, or a click with nothing typed cuts the day into empty rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local COMMAND, SHIFT, CAPS_LOCK, UNKNOWN_KEY = 55, 56, 57, 12

--- Runs a scenario whose typed words are candidates: an identified window and no trigger known yet.
local function with_candidates(w, scenario)
	helpers.with_stub_scope({ "hotstrings.engine.expander" }, function()
		package.loaded["hotstrings.engine.expander"] = { is_known_trigger = function() return false end }
		w.engine.stop()
		helpers.assert_eq(w.engine.start({ is_paused = function() return w.paused end }), true)
		w.state.is_secure_field, w.state.roi_window_id = false, 42
		scenario(w.state.trigger_roi.words)
	end)
end

--- The two ways the context refuses a key, each with its switch.
local function refusals(w)
	return {
		pause = function(on) w.paused = on end,
		["password field"] = function(on) w.state.is_secure_field = on end,
	}
end

--- Keeps every message of one logger level.
local function record(level)
	local lines = {}
	package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
		lines[#lines + 1] = string.format(message, ...)
	end
	return lines
end

helpers.describe("capture: words around an interruption", function()
	World.it("joins no word across a refused or a silent key", function(w)
		local interruptions = {
			silent = function() w.key(90, "x") end,
			action = function()
				local epoch = {}
				w.synthetic.current_action_epoch = function() return epoch, w.now end
			end,
			clipboard = function() w.key(8, "c", { cmd = true }) end,
		}
		for name, switch in pairs(refusals(w)) do
			interruptions[name] = function() switch(true); w.type("x"); switch(false) end
		end
		with_candidates(w, function(words)
			for name, interrupt in pairs(interruptions) do
				w.type("secr")
				interrupt()
				w.type("et ")
				helpers.assert_nil(words.secret, name)
			end
			local epoch = {}
			w.synthetic.current_action_epoch = function() return epoch, w.now end
			w.type("secret")
			w.key(49, " ")
			helpers.assert_eq(words.secret, 1, "typed in one go")
		end)
	end)

	World.it("keeps one word across Caps Lock, which types nothing", function(w)
		with_candidates(w, function(words)
			w.type("secr")
			w.key(CAPS_LOCK, nil)
			w.type("et ")
			helpers.assert_eq(words.secret, 1)
		end)
	end)
end)

helpers.describe("capture: modifiers seen while refused", function()
	World.it("keeps the modifiers still held, whatever was released", function(w)
		for name, switch in pairs(refusals(w)) do
			w.modifier(COMMAND, { cmd = true })
			switch(true)
			w.modifier(SHIFT, { cmd = true, shift = true })
			helpers.assert_eq(w.state.prev_flags, { cmd = true, shift = true }, name)
			w.modifier(COMMAND, { shift = true })
			switch(false)
			w.modifier(SHIFT, { alt = true })
			helpers.assert_eq(w.state.prev_flags, { alt = true }, name .. ", the release after it")
		end
	end)

	World.it("takes a typed key for no modifier", function(w)
		for name, switch in pairs(refusals(w)) do
			local before = #w.presses
			w.state.prev_flags = { alt = true }
			switch(true)
			w.key(CAPS_LOCK, nil, { shift = true })
			switch(false)
			helpers.assert_eq(w.state.prev_flags, { alt = true }, name)
			w.modifier(CAPS_LOCK, { capslock = true })
			helpers.assert_eq(#w.presses, before + 1, name)
			w.modifier(CAPS_LOCK, {})
		end
	end)

	World.it("resumes after a key that is no modifier changed the flags", function(w)
		package.loaded["metrics.engine.context_tracker"].resync_context = function() return true end
		for name, switch in pairs(refusals(w)) do
			switch(true)
			w.modifier(UNKNOWN_KEY, {})
			switch(false)
			helpers.assert_eq(w.engine.resync_context(), true, name)
		end
	end)
end)

helpers.describe("capture: engine that may not write", function()
	World.it("keeps nothing once stopped, even with the password filter off", function(w)
		w.engine.set_secure_field_filter_enabled(false)
		w.engine.stop()
		w.rows, w.entries = {}, {}
		w.type("a")
		w.modifier(COMMAND, { cmd = true })
		helpers.assert_eq({ w.stored(), #w.entries, #w.presses }, { {}, 0, 0 })
	end)

	World.it("says why nothing is stored when the pause cannot be read", function(w)
		w.engine.stop()
		w.engine.start({ is_paused = function() error("pause broke") end })
		w.state.is_secure_field = false
		local errors = record("error")
		helpers.assert_eq(w.engine.may_persist(), false)
		helpers.assert_eq(#errors, 1)
		helpers.assert_true(errors[1]:find("Pause predicate raised", 1, true) ~= nil
			and errors[1]:find("pause broke", 1, true) ~= nil, errors[1])
	end)
end)

helpers.describe("capture: sessions and the pointer", function()
	World.it("stores when a session starts and when a click ends an idle span", function(w)
		w.type("a")
		helpers.assert_eq(w.entries, { { type = "session_start" } })
		w.state.is_micro_idle = true
		w.click()
		helpers.assert_eq({ #w.entries, w.entries[2].type }, { 2, "idle_end" })
		w.wait(500)
		w.scroll()
		helpers.assert_eq(w.state.session_last_active, w.now)
	end)

	World.it("closes no row for a click or a scroll with nothing typed", function(w)
		local log = package.loaded["metrics.engine.journal.log_manager"]
		local closed, flush = 0, log.flush_buffer
		log.flush_buffer = function() closed = closed + 1; return flush() end
		w.click()
		w.scroll()
		helpers.assert_eq(closed, 0)
		w.type("a")
		w.click()
		helpers.assert_eq(closed, 1)
		w.type("a")
		w.scroll()
		helpers.assert_eq(closed, 2)
	end)
end)

helpers.describe("capture: typing burst", function()
	World.it("is not extended by a silent key nor ended by Caps Lock", function(w)
		w.type("a")
		local typed = w.engine.get_live_stats().last_input_time
		w.wait(40)
		w.key(90, "x")
		local stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.last_input_time, stats.last_break_time }, { typed })
		w.modifier(CAPS_LOCK, { capslock = true })
		w.modifier(CAPS_LOCK, {})
		helpers.assert_nil(w.engine.get_live_stats().last_break_time)
	end)

	World.it("still ends on a lone modifier when the key table cannot be read", function(w)
		local keys = require("metrics.engine.wpm.typing_keys")
		local files = require("core.fs.adapters.file_system")
		local read = files.read
		keys._reset()
		files.read = function() return nil, "volume gone" end
		w.type("a")
		w.wait(10)
		w.modifier(COMMAND, { cmd = true })
		w.wait(10)
		w.modifier(COMMAND, {})
		files.read = read
		keys._reset()
		helpers.assert_eq(w.engine.get_live_stats().last_break_time, w.now / 1000)
	end)
end)

helpers.describe("capture: what one key types", function()
	World.it("stores the composed character, not the key under it", function(w)
		local types, properties = w.hs.eventtap.event.types, w.hs.eventtap.event.properties
		w.dispatch({
			getType = function() return types.keyDown end,
			getKeyCode = function() return 0 end,
			getFlags = function() return { shift = true } end,
			getCharacters = function(_, clean) return clean and "a" or "A" end,
			getProperty = function(_, property)
				if property == properties.eventSourceUserData then return 0 end
				return w.hs.processInfo.processID
			end,
		})
		helpers.assert_eq(w.stored(), { "A" })
	end)

	World.it("reports no failure for a shortcut that is neither a copy nor a paste", function(w)
		local warnings = record("warn")
		w.key(1, "s", { cmd = true })
		helpers.assert_eq({ warnings, #w.shortcuts, #w.clipboard }, { {}, 1, 0 })
	end)
end)
