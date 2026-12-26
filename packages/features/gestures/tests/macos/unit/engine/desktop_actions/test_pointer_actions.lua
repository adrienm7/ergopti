--- tests/unit/gestures/engine/desktop_actions/test_pointer_actions.lua

--- ==============================================================================
--- MODULE: Clicks and Wheel Turns (macOS)
--- DESCRIPTION:
--- Drives the click and scroll actions against recording owners, and the wheel
--- event and the gesture scroll blocker through the real synthetic input.
---
--- ROOT CAUSES ENCODED:
--- 1. No action could turn the wheel or click once: the catalogue only held
---    a button down.
--- 2. A scroll bound to a three-finger gesture reached the tap that blocks the
---    native scroll during that gesture, which would swallow it.
--- 3. A click the driver sends is tagged as its own, so the mouse tap skips it:
---    the typed word has to be forgotten by the action itself.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Recording owners.
--- @param refuse boolean|nil True when both owners refuse.
--- @return table deps, table log
local function world(refuse)
	local log = {}
	return {
		click = function(owner, _, _, button, count)
			log[#log + 1] = owner .. ":" .. button .. "x" .. count
			return not refuse, refuse and "refused" or nil
		end,
		synthetic = {
			prepare_scroll_event = function(owner, x, y) return { text = owner .. ":" .. x .. "," .. y } end,
			post_mouse_event = function(event)
				log[#log + 1] = event.text
				return not refuse, refuse and "refused" or nil
			end,
		},
		note_click = function() log[#log + 1] = "caret moved" end,
	}, log
end

--- @return table PointerActions A fresh module.
local function load_pointer()
	package.loaded["gestures.engine.pointer_actions"] = nil
	return helpers.load_with_stubs("gestures.engine.pointer_actions")
end

helpers.describe("macOS pointer actions (pointer-actions)", function()
	helpers.it("a click names its button and count, then forgets the typed word (pointer-actions)", function()
		local Pointer = load_pointer()
		for action, expected in pairs({ left_click = "leftx1", right_click = "rightx1",
			middle_click = "middlex1", double_click = "leftx2" }) do
			local deps, log = world()
			helpers.assert_eq(Pointer.run(action, deps), true)
			helpers.assert_eq(log, { "pointer_action:" .. expected, "caret moved" })
		end
	end)

	helpers.it("a scroll turns three notches its own way and leaves the typed word (pointer-actions)", function()
		local Pointer = load_pointer()
		for action, expected in pairs({ scroll_up = "0,3", scroll_down = "0,-3",
			scroll_left = "3,0", scroll_right = "-3,0" }) do
			local deps, log = world()
			helpers.assert_eq(Pointer.run(action, deps), true)
			helpers.assert_eq(log, { "pointer_action:" .. expected })
		end
	end)

	helpers.it("a refused click keeps the typed word, and both report the refusal (pointer-actions)", function()
		local Pointer = load_pointer()
		local deps, log = world(true)
		helpers.assert_eq(Pointer.run("left_click", deps), false)
		helpers.assert_eq(log, { "pointer_action:leftx1" })
		helpers.assert_eq(Pointer.run("scroll_up", deps), false)
	end)
end)

helpers.describe("macOS synthetic wheel event (pointer-actions)", function()
	--- Loads the real synthetic input, provenance and gesture engine on one stub.
	local function real()
		for _, name in ipairs({ "diagnostics.adapters.event_provenance", "platform.input.synthetic_input",
			"core.events.timer_scheduler", "gestures.engine.engine", "tests.stubs.hs" }) do
			package.loaded[name] = nil
		end
		local eventtap = require("tests.stubs.hs").eventtap
		local created = {}
		local native = eventtap.event.newScrollEvent
		eventtap.event.newScrollEvent = function(...)
			local event = native(...)
			created[#created + 1] = event
			return event
		end
		local Synthetic = helpers.load_with_stubs("platform.input.synthetic_input", { eventtap = eventtap })
		return Synthetic, require("diagnostics.adapters.event_provenance"), created, eventtap
	end

	helpers.it("carries no modifier, counts lines and is Ergopti's own (pointer-actions)", function()
		local Synthetic, Provenance, created = real()
		local owner = assert(Synthetic.prepare_scroll_event("pointer_action", 0, 3))
		helpers.assert_eq(Synthetic.post_mouse_event(owner), true)
		helpers.assert_eq(#created, 1)
		helpers.assert_eq(created[1].offsets, { 0, 3 })
		helpers.assert_eq(created[1].mods, {}, "a held Ctrl would zoom")
		helpers.assert_eq(created[1].unit, "line")
		helpers.assert_eq((Provenance.is_owned(created[1])), true)
	end)

	helpers.it("refuses a fractional notch before building anything (pointer-actions)", function()
		local Synthetic, _, created = real()
		helpers.assert_nil((Synthetic.prepare_scroll_event("pointer_action", 0, 0.5)))
		helpers.assert_eq(#created, 0)
	end)
end)
