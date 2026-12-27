--- tests/unit/gestures/engine/actions/typing/test_lookup_reentry.lua

--- ==============================================================================
--- MODULE: Dictionary Lookup Met by a Pause
--- DESCRIPTION:
--- A pause inside a native step of a lookup or of its cleanup, and what a
--- finished lookup leaves to the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.gestures.typing_fixture").it

local GESTURES = "gestures"

helpers.describe("a lookup click discarded inside another pause", function()
	it("does not count as settled when its discard is refused", { aux_pause_on_query = 3 }, function(w)
		local discard = w.input.discard_mouse_event
		w.input.discard_mouse_event = function() return false end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		local inside
		w.input.discard_mouse_event = function()
			w.input.discard_mouse_event = discard
			inside = w.actions.force_cleanup(GESTURES)
			return false
		end
		helpers.assert_eq(w.actions.force_cleanup(GESTURES), false)
		helpers.assert_eq(inside, true)
		helpers.assert_true(w.actions.force_cleanup(GESTURES))
	end)
end)

helpers.describe("a finished lookup", function()
	--- Counts how often a lookup asks whether its feature is paused.
	local function questions(w)
		local ask, count = w.aux.is_paused, 0
		w.aux.is_paused = function(...) count = count + 1; return ask(...) end
		local done = w.actions.trigger_lookup()
		w.aux.is_paused = ask
		return count, done
	end

	it("leaves nothing for the next one to settle", function(w)
		local first, done = questions(w)
		helpers.assert_eq(done, true)
		helpers.assert_eq({ questions(w) }, { first, true })
		w.controls.mouse_read_mode = "nil"
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.controls.mouse_read_mode = nil
		helpers.assert_eq({ questions(w) }, { first, true })
	end)
end)

helpers.describe("the pause of an unknown feature", function()
	it("closes neither known one", function(w)
		w.actions.force_cleanup("mutated")
		helpers.assert_eq(w.actions.trigger_lookup(GESTURES), true)
		helpers.assert_eq(w.actions.trigger_lookup("shortcut_bindings"), true)
	end)
end)

helpers.describe("a lookup paused while its click is built", function()
	--- Follows every event prepared for a lookup until it is posted or discarded.
	--- @return function open Answers how many are still held.
	local function follow_events(w)
		local held = {}
		local prepare, discard, post = w.input.prepare_mouse_event, w.input.discard_mouse_event, w.input.post_mouse_event
		w.input.prepare_mouse_event = function(...)
			local event, detail = prepare(...)
			if event then held[event] = true end
			return event, detail
		end
		w.input.discard_mouse_event = function(event)
			local settled = discard(event)
			if settled then held[event] = nil end
			return settled
		end
		w.input.post_mouse_event = function(event)
			local settled, detail = post(event)
			if settled then held[event] = nil end
			return settled, detail
		end
		return function()
			local count = 0
			for _ in pairs(held) do count = count + 1 end
			return count
		end
	end

	--- Runs a step once, when macOS builds one event of the click.
	local function while_building(w, wanted, step)
		local build = w.hs.eventtap.event.newMouseEvent
		w.hs.eventtap.event.newMouseEvent = function(event_type, ...)
			if event_type == wanted then
				w.hs.eventtap.event.newMouseEvent = build
				step()
			end
			return build(event_type, ...)
		end
	end

	for wanted, phase in ipairs({ "press", "release" }) do
		it("discards both events when it comes with the " .. phase, function(w)
			local open = follow_events(w)
			while_building(w, wanted, function() w.actions.force_cleanup(GESTURES) end)
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			helpers.assert_eq({ open(), #w.calls.mouse_post_attempts, #w.log }, { 0, 0, 0 })
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
		end)

		it("clicks nothing when another lookup comes with the " .. phase, function(w)
			local open = follow_events(w)
			local second
			while_building(w, wanted, function() second = w.actions.trigger_lookup() end)
			helpers.assert_eq(w.actions.trigger_lookup(), false)
			helpers.assert_eq({ open(), #w.calls.mouse_post_attempts, second }, { 0, 0, false })
			helpers.assert_eq(w.actions.trigger_lookup(), true)
			helpers.assert_eq(open(), 0)
		end)
	end

	it("builds nothing when the pause was lifted while the pointer was read", function(w)
		local open = follow_events(w)
		local read = w.hs.mouse.absolutePosition
		w.hs.mouse.absolutePosition = function(...)
			w.hs.mouse.absolutePosition = read
			helpers.assert_true(w.actions.force_cleanup(GESTURES))
			helpers.assert_true(w.actions.resume_after_cleanup(GESTURES))
			return read(...)
		end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		helpers.assert_eq({ open(), #w.calls.mouse_post_attempts }, { 0, 0 })
	end)
end)
