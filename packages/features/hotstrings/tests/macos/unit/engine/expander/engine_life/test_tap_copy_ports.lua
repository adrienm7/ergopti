--- tests/unit/hotstrings/engine/expander/engine_life/test_tap_copy_ports.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Copy Watch Is Given
--- DESCRIPTION:
--- The keys, clipboard counter, delays, reports and user notice the started
--- keymap hands to the watch that checks a tap-hold copy.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

--- A started keymap with the ports of its copy watch captured.
local function with_watch(body)
	local seen = { outcomes = {}, notices = {}, built = 0 }
	World.with({ prepare = function()
		local CopyCheck = require("tap_hold.engine.copy_check")
		local new, reporter = CopyCheck.new, CopyCheck.reporter
		CopyCheck.new = function(ports) seen.check = ports return new(ports) end
		CopyCheck.reporter = function(log, warn_user)
			seen.log, seen.warn_user = log, warn_user
			reporter(log, warn_user)
			return function(outcome, detail) seen.outcomes[#seen.outcomes + 1] = { "told", outcome, detail } end
		end
		local TapCopy = require("hotstrings.engine.expander.tap_copy")
		local build = TapCopy.new
		TapCopy.new = function(ports)
			seen.built, seen.watch = seen.built + 1, ports
			local watch = build(ports)
			watch.note_outcome = function(_, outcome) seen.outcomes[#seen.outcomes + 1] = { "counted", outcome } end
			return watch
		end
		require("clipboard.adapters.clipboard")._change_count = function() return 41, "extra" end
		require("core.ui.engine.notifications").notify = function(...)
			seen.notices[#seen.notices + 1] = { ... }
			if seen.notify then return seen.notify() end
			return true
		end
	end }, function(w)
		helpers.assert_eq(w.keymap.tap_copy_statistics(), nil)
		assert(w.keymap.start() == true)
		body(w, seen)
	end)
end

helpers.describe("copy check ports", function()
	it("sends Cmd+C and reports whether it was sent", function()
		with_watch(function(w, seen)
			local sent, answer = nil, true
			w.synthetic.emit_key_stroke = function(...) sent = { ... } return answer end
			helpers.assert_eq(seen.check.send_copy(), true)
			helpers.assert_eq(sent, { { "cmd" }, "c", 0 })
			answer = false
			helpers.assert_eq(seen.check.send_copy(), false)
		end)
	end)

	it("reads the clipboard counter as one number", function()
		with_watch(function(_, seen)
			helpers.assert_eq({ seen.check.read_counter() }, { 41 })
			helpers.assert_eq({ seen.watch.change_count() }, { 41 })
		end)
	end)

	it("waits in milliseconds and answers no handle when no timer was armed", function()
		with_watch(function(w, seen)
			local handle = seen.check.after(250, function() end)
			helpers.assert_eq(handle, w.timers[#w.timers])
			helpers.assert_eq(handle.delay, 0.25)
			w.timer_committed = false
			helpers.assert_eq(seen.check.after(250, function() end), nil)
		end)
	end)

	it("counts each outcome for the field run and still reports it", function()
		with_watch(function(_, seen)
			seen.check.report("copied", "ok")
			helpers.assert_eq(seen.outcomes, { { "counted", "copied" }, { "told", "copied", "ok" } })
		end)
	end)

	it("logs under its own name and tells the user a copy failed", function()
		with_watch(function(w, seen)
			local Logger = require("core.logger.engine.logger")
			local names = {}
			Logger.warn = function(name) names[#names + 1] = name end
			Logger.error = function(name, message) names[#names + 1] = name .. " " .. message end
			seen.log("warn", "lost")
			seen.warn_user()
			helpers.assert_eq(names, { "keymap.tap_copy" })
			helpers.assert_eq(seen.notices[1][3], "warning")
			for _, failure in ipairs({ function() return false end, function() error("no centre") end }) do
				seen.notify, names = failure, {}
				seen.warn_user()
				helpers.assert_eq(names, { "keymap.tap_copy Copy failure notice was not delivered: %s." })
			end
		end)
	end)
end)

helpers.describe("copy watch ports", function()
	it("reads an event's flags and characters", function()
		with_watch(function(w, seen)
			local event = World.event({ flags = { cmd = true } })
			event.getCharacters = function(_, ignoring) return ignoring and "base" or "composed" end
			helpers.assert_eq(seen.watch.event_flags(event), { cmd = true })
			helpers.assert_eq(seen.watch.event_chars(event), "base")
			local Generator = require("keyboard.engine.runtime.generator")
			Generator.last_tap_waits = function() return { left = 180 } end
			helpers.assert_eq({ seen.watch.tap_wait_ms("left"), seen.watch.tap_wait_ms("right") }, { 180, 0 })
		end)
	end)

	it("keeps one watch and its statistics across a restart", function()
		with_watch(function(w, seen)
			local first = w.keymap.tap_copy_statistics()
			helpers.assert_eq(type(first), "table")
			assert(w.keymap.stop() == true)
			assert(w.keymap.start() == true)
			helpers.assert_eq(seen.built, 1)
		end)
	end)
end)
