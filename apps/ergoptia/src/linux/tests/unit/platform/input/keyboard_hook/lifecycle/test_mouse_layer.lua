--- tests/unit/platform/input/keyboard_hook/lifecycle/test_mouse_layer.lua

--- ==============================================================================
--- MODULE: A Mouse The Navigation Layer Holds
--- DESCRIPTION:
--- While the layer binds the wheel, the hook grabs the mice too. A mouse that
--- leaves, a dialog or a stop must lift the buttons it sent and give the mouse
--- back, or a click stays down on the desktop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local BOARD, MOUSE, OTHER = "/dev/input/event1", "/dev/input/event7", "/dev/input/event8"
local SLOT = "pointer:" .. MOUSE
local PLAIN_MOUSE = 7
local LEFT_BUTTON = 272

--- Runs a body with the layer held, the mouse grabbed and its button down.
--- @param body function
local function with_grabbed_mouse(body)
	local options = { pointers = { MOUSE }, start = { onEmitRelative = function() return true end },
		engine = function(w)
			local engine = Session.engine(w, { [58] = 29 })
			w.layer = true
			function engine.pointer_bound() return w.layer end
			return engine
		end }
	Session.run(options, function(w)
		w.masks[MOUSE], w.masks[OTHER] = PLAIN_MOUSE, PLAIN_MOUSE
		w.type(BOARD, { 30, 1 }, { 30, 0 })
		w.type(MOUSE, { LEFT_BUTTON, 1 })
		helpers.assert_eq({ w.reader.is_grabbed(SLOT), w.hook.held_forwarded_keys() }, { true, { LEFT_BUTTON } },
			"the layer holds the mouse and its click went through")
		w.happened()
		body(w)
	end)
end

helpers.describe("keyboard hook: a mouse the layer holds", function()

	helpers.it("lifts the button of a mouse that leaves before closing it", function()
		with_grabbed_mouse(function(w)
			w.pointers = { OTHER }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), { "open pointer:" .. OTHER, "emit 272:0", "retire " .. SLOT })
			w.type(BOARD, { 48, 1 })
			helpers.assert_eq(w.reader.is_grabbed("pointer:" .. OTHER), true, "the layer takes the new mouse")
			w.layer = false
			w.type(BOARD, { 48, 0 })
			helpers.assert_eq(w.reader.is_grabbed("pointer:" .. OTHER), false, "and gives it back: no button is left down")
		end)
	end)

	helpers.it("still waits for the button of a mouse that stays", function()
		with_grabbed_mouse(function(w)
			w.pointers = { MOUSE, OTHER }
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), { "open pointer:" .. OTHER })
			w.layer = false
			w.type(BOARD, { 48, 1 })
			helpers.assert_eq(w.reader.is_grabbed(SLOT), true, "its button is still down")
			w.type(MOUSE, { LEFT_BUTTON, 0 })
			helpers.assert_eq(w.reader.is_grabbed(SLOT), false)
		end)
	end)

	helpers.it("ends the capture when the button cannot be lifted", function()
		with_grabbed_mouse(function(w)
			w.refused.emit["272:0"] = true
			w.pointers = {}
			helpers.assert_eq(w.check(), false)
			helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open(SLOT) }, { false, false })
		end)
	end)

	helpers.it("lifts the button at a stop, wanted or not", function()
		for _, stop in ipairs({ "stop", "emergency_stop" }) do
			with_grabbed_mouse(function(w)
				w.hook[stop]()
				local trail = table.concat(w.happened(), "|")
				helpers.assert_contains(trail, "emit 272:0|close " .. SLOT .. "|close keyboard:" .. BOARD)
				w.layer = false
				helpers.assert_eq(w.hook.start(w.start_options), true)
				w.type(BOARD, { 48, 1 })
				helpers.assert_eq({ w.hook.isRunning(), w.reader.is_grabbed(SLOT) }, { true, false })
			end)
		end
	end)

	helpers.it("gives the mouse to a dialog and takes it again on the next key", function()
		with_grabbed_mouse(function(w)
			local during
			w.hook.while_released(function() during = w.reader.is_grabbed(SLOT) end)
			helpers.assert_eq(during, false, "the dialog can be clicked")
			local trail = w.happened()
			helpers.assert_eq({ trail[2], trail[3], trail[4] }, { "emit 272:0", "ungrab " .. SLOT, "ungrab keyboard:" .. BOARD })
			helpers.assert_eq(w.reader.is_grabbed(SLOT), false)
			w.type(BOARD, { 48, 1 })
			helpers.assert_eq(w.reader.is_grabbed(SLOT), true)
		end)
	end)

	helpers.it("opens no dialog when the mouse cannot be given back", function()
		for _, break_it in ipairs({
			function(w) w.refused.ungrab[SLOT] = true end,
			function(w) w.on.ungrab = function() error("controlled ungrab failure", 0) end end,
		}) do
			with_grabbed_mouse(function(w)
				break_it(w)
				local reason, ran
				w.hook.while_released(function() ran = true end, { observer = function(_, receipt) reason = receipt.reason end })
				helpers.assert_eq({ ran, reason }, { nil, "ungrab_failed" })
				helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open(SLOT) }, { false, false })
			end)
		end
	end)

end)
