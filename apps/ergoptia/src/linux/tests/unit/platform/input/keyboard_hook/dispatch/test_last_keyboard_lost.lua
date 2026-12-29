--- tests/unit/platform/input/keyboard_hook/dispatch/test_last_keyboard_lost.lua

--- ==============================================================================
--- MODULE: What The Mouse Did When The Last Keyboard Went
--- DESCRIPTION:
--- Without a keyboard the hook waits for one and reads nothing. A click that had
--- arrived is not lost for all that: read or still in the kernel's queue, it is
--- told once the keyboard is back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local EV_KEY, EV_REL = Dispatch.EV_KEY, Dispatch.EV_REL
local A, LEFT = 30, 0x110
local UNPLUGGED = { fatal = "ENODEV" }

--- Runs a keyboard and a mouse whose clicks are told.
local function with_mouse(body)
	Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onClick = true } }, body)
end

--- Plugs the keyboard back in and pumps what is waiting.
local function plug_in(s)
	assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, true }, "the hook waits for a keyboard")
	assert_eq(s.clicks, {}, "no click is told without one")
	for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
	s.hook.pump()
	assert_eq(s.hook.isRunning(), true, "the keyboard is back")
end

helpers.describe("last keyboard lost: the click that came with it", function()
	helpers.it("is told once the keyboard is back, wherever it was waiting", function()
		local arrivals = {
			["behind it in the same reading"] = function(s)
				s.queue(Dispatch.KEYBOARD_SLOT, UNPLUGGED)
				s.queue(Dispatch.MOUSE_SLOT, { EV_KEY, LEFT, 1, 10 })
			end,
			["read, while its last key was typed"] = function(s)
				s.queue(Dispatch.KEYBOARD_SLOT, { EV_KEY, A, 1, 5 }, UNPLUGGED)
				s.queue(Dispatch.MOUSE_SLOT, { EV_KEY, LEFT, 1, 10 })
			end,
			["read, at the end of a long movement"] = function(s)
				for at = 1, 16 do s.queue(Dispatch.MOUSE_SLOT, { EV_REL, 0, 1, at }) end
				s.queue(Dispatch.MOUSE_SLOT, { EV_KEY, LEFT, 1, 20 })
				s.hook.pump()
				s.queue(Dispatch.KEYBOARD_SLOT, UNPLUGGED)
			end,
		}
		for name, arrive in pairs(arrivals) do
			with_mouse(function(s)
				arrive(s)
				s.hook.pump()
				plug_in(s)
				assert_eq(s.first(s.clicks), { LEFT }, name)
			end)
		end
	end)
end)

helpers.describe("last keyboard lost: a mouse the layer holds", function()
	helpers.it("keeps the first reason when its button cannot be lifted", function()
		local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return true end })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE },
			start = { onClick = true, onEmitRelative = function() return true end } }, function(s)
			s.type({ A, 1 }, { A, 0 })
			s.mouse({ EV_KEY, LEFT, 1 })
			s.refuse = function(code) return code == LEFT end
			s.keyboard(UNPLUGGED)
			assert_eq(s.hook.isRunning(), false)
			helpers.assert_contains(s.hook.last_stop().detail, "raw ownership")
		end)
	end)
end)
