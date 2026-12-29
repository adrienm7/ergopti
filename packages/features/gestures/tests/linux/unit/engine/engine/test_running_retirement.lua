--- tests/unit/gestures/engine/engine/test_running_retirement.lua

--- ==============================================================================
--- MODULE: Held Clicks Across a Scoped Change, and Who Can Take Part in One
--- DESCRIPTION:
--- A click a gesture holds is released only once a change that takes its
--- binding away is committed. The gesture scope is offered to a composed
--- restore or clear, and is available only where a touchpad can be read.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local FINDER = "gestures.adapters.touchpad_finder"

--- A click-hold port recording which captured hold was released.
local function holds()
	local port = { released = {}, captured = {} }
	function port.capture_binding_retirement(button, slot)
		port.captured[#port.captured + 1] = button .. " " .. slot
		return function()
			if port.broken then error("mouseup refused") end
			port.released[#port.released + 1] = button .. " " .. slot
		end
	end
	function port.pump() end
	function port.holding() return false end
	function port.release_all() return true end
	function port.capture_retirement() return function() end end
	function port.retire_binding() end
	return port
end

--- Runs a case with two gestures bound to the click toggles, reading enabled.
local function held(body)
	local port = holds()
	World.run({ modules = { ["gestures.engine.click_hold"] = { new = function() return port end } },
		late = { ["platform.input.evdev_reader"] = { TOUCHPAD = "t", close = function() return true end } } },
	function(world)
		world.M.set_action("tap_3", "left_click_toggle")
		world.M.set_action("tap_4", "right_click_toggle")
		world.M.set_action("tap_5", "enter")
		world.M._test_begin_reading({})
		helpers.assert_true(world.M.enable())
		body(world, port)
	end)
end

--- The current state with some of it replaced.
local function candidate(world, changes)
	local state = world.M.capture_scope_state()
	for name, value in pairs(changes) do state[name] = value end
	return state
end

helpers.describe("click holds across a scoped change", function()
	helpers.it("captures the click bindings only, and owns bindings until finished", function()
		held(function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			table.sort(port.captured)
			helpers.assert_eq(port.captured, { "1 tap_3", "3 tap_4" })
			helpers.assert_eq(world.M.set_action("tap_5", "tab_next"), false, "owned by the change")
			helpers.assert_eq(world.M.capture_scope_click_retirement(), nil, "one change at a time")
			finish(true)
			helpers.assert_eq(port.released, {}, "nothing changed, nothing released")
			helpers.assert_true(world.M.set_action("tap_5", "tab_next"))
		end)
	end)

	helpers.it("releases only the hold whose binding the committed change took", function()
		held(function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			local state = candidate(world, {})
			state.actions.tap_4 = "none"
			helpers.assert_eq(world.M.apply_scope_state_provisional(state), true)
			helpers.assert_eq(world.M.get_action("tap_4"), "none")
			helpers.assert_eq(port.released, {}, "not before the verdict")
			finish(true)
			helpers.assert_eq(port.released, { "3 tap_4" })
		end)
	end)

	helpers.it("releases every hold when the committed change turns gestures off", function()
		held(function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			helpers.assert_true(world.M.apply_scope_state_provisional(candidate(world,
				{ enabled = false, reading = false })))
			finish(true)
			table.sort(port.released)
			helpers.assert_eq(port.released, { "1 tap_3", "3 tap_4" })
		end)
	end)

	helpers.it("keeps every hold when the change is not committed", function()
		held(function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			helpers.assert_true(world.M.apply_scope_state_provisional(candidate(world,
				{ enabled = false, reading = false })))
			finish(false)
			helpers.assert_eq(port.released, {})
		end)
	end)

	helpers.it("logs a release that fails and still hands the bindings back", function()
		held(function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			port.broken = true
			world.M.apply_scope_state_provisional(candidate(world, { enabled = false, reading = false }))
			finish(true)
			helpers.assert_eq(World.count(world, "error", "Could not advance captured gesture click cleanup"), 2)
			helpers.assert_true(world.M.set_action("tap_5", "tab_next"))
		end)
	end)

	helpers.it("ignores a finished change called again", function()
		held(function(world, port)
			local first = world.M.capture_scope_click_retirement()
			first(false)
			local second = world.M.capture_scope_click_retirement()
			world.M.apply_scope_state_provisional(candidate(world, { enabled = false, reading = false }))
			first(true)
			helpers.assert_eq(port.released, {})
			helpers.assert_eq(world.M.set_action("tap_5", "tab_next"), false, "the second still owns")
			second(false)
		end)
	end)

	helpers.it("refuses to capture while the parameters are owned", function()
		held(function(world)
			local owner = {}
			helpers.assert_true(world.M.acquire_parameter_configuration(owner))
			helpers.assert_eq(world.M.capture_scope_click_retirement(), nil)
		end)
	end)
end)

helpers.describe("the gesture scope's availability", function()
	helpers.it("is available on a machine with a touchpad, or while one is read", function()
		local found = { nil }
		World.run({ late = { [FINDER] = { find = function() return found[1] end } } }, function(world)
			helpers.assert_eq(world.M.scope_available(), false)
			found[1] = { path = "/p" }
			helpers.assert_eq(world.M.scope_available(), true)
			found[1] = nil
			world.M._test_begin_reading({})
			helpers.assert_eq(world.M.scope_available(), true)
		end)
	end)

	helpers.it("takes part in a composed restore with the reason of its refusal", function()
		World.run({}, function(world)
			local participant = world.M.scope_participant()
			helpers.assert_eq(participant.pending(), false)
			local answer
			participant.apply("clear", function(ok, detail) answer = { ok, detail } end)
			helpers.assert_eq(answer, { false, "gesture persistence is not initialized" })
		end)
	end)

	helpers.it("commits a composed clear and can take it back", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write("[gestures]\ntap_3 = \"enter\"\n")
		file:close()
		local ok, failure = xpcall(function()
			World.run({ init = { persist = true, config_path = path } }, function(world)
				local participant = world.M.scope_participant()
				local committed
				participant.apply("clear", function(result) committed = result end)
				helpers.assert_eq(committed, true)
				helpers.assert_eq(world.M.get_action("tap_3"), "none")
				participant.revert(function(result) committed = result end)
				helpers.assert_eq(committed, true)
				helpers.assert_eq(world.M.get_action("tap_3"), "enter")
				participant.release()
			end)
		end, debug.traceback)
		os.execute("rm -f '" .. path .. "' '" .. path .. "'.gestures-*.bak")
		if not ok then error(failure, 0) end
	end)
end)
