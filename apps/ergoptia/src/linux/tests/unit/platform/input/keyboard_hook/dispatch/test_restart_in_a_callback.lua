--- tests/unit/platform/input/keyboard_hook/dispatch/test_restart_in_a_callback.lua

--- ==============================================================================
--- MODULE: A Capture Started Again From A Callback Of The Mouse
--- DESCRIPTION:
--- A callback may stop the capture and start another one. The rest of the turn is
--- over for both: the new capture takes its mouse at its own first turn, and it is
--- told nothing of the event that was being handled. A layer that lets its mouse go
--- gives it back before the motion is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, BUTTON = 30, 31, 0x110
local EV_KEY, EV_REL = Dispatch.EV_KEY, Dispatch.EV_REL

--- Runs a session whose layer holds the mouse; `on[name](session, world, ...)`
--- answers the callbacks, which are listed in world.told.
local function with_mouse(on, body)
	local world = { bound = true, told = {} }
	local function heard(name, text, answer)
		return function(...)
			world.told[#world.told + 1] = text or tostring((...))
			if on[name] and world.session then on[name](world.session, world, ...) end
			return answer
		end
	end
	local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return world.bound end })
	Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = {
		onEmitRelative = heard("relative", "moved", true), onReleasePointer = heard("released", "released", true),
		onPointerEvent = heard("pointer"), onClick = heard("click", "click"), onPhysical = heard("physical", "key"),
	} }, function(s)
		s.type({ S, 1 }, { S, 0 })
		world.session, world.told, s.device.grabs = s, {}, {}
		body(s, world)
	end)
end

--- Stops the capture and starts another one, once.
local function restarting()
	local done = false
	return function(s, world)
		if done then return end
		done = true
		s.hook.stop()
		world.told = {}
		s.hook.start(s.start)
	end
end

helpers.describe("keyboard hook: a capture started again inside a turn", function()
	helpers.it("takes its mouse at its own first turn, and hears nothing of the old event", function()
		local moments = {
			relative = function(s) s.mouse({ EV_REL, 0, 1 }) end, pointer = function(s) s.mouse({ EV_REL, 0, 1 }) end,
			click = function(s) s.mouse({ EV_KEY, BUTTON, 1 }) end, physical = function(s) s.type({ A, 1 }) end,
		}
		for name, turn in pairs(moments) do
			with_mouse({ [name] = restarting() }, function(s, world)
				turn(s)
				assert_eq({ world.told, s.device.grabs, s.hook.isRunning() }, { {}, { "grab " .. Dispatch.KEYBOARD_SLOT }, true }, name)
				s.type({ S, 1 })
				-- A mouse whose button is down stays the desktop's until it is lifted.
				assert_eq(s.device.grabs[2], name ~= "click" and "grab " .. Dispatch.MOUSE_SLOT or nil, name)
			end)
		end
	end)

	helpers.it("hears nothing of the motion that ended the layer either", function()
		with_mouse({ relative = function(_, world) world.bound = false end, released = restarting() }, function(s, world)
			s.mouse({ EV_REL, 0, 1 })
			assert_eq({ world.told, s.hook.isRunning() }, { {}, true })
		end)
	end)
end)

helpers.describe("keyboard hook: a layer that ends as the mouse moves", function()
	helpers.it("gives the mouse back before the motion is told, even when that ends the capture", function()
		for _, stops in ipairs({ false, true }) do
			with_mouse({ relative = function(_, world) world.bound = false end,
				pointer = function(s, _, kind) if stops and kind == "motion" then s.hook.stop() end end }, function(s, world)
				s.mouse({ EV_REL, 0, 1 })
				assert_eq({ world.told[1], world.told[2], world.told[3] }, { "moved", "released", "motion" }, "stops " .. tostring(stops))
			end)
		end
	end)
end)
