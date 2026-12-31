--- tests/unit/gestures/engine/actions/test_click_hold_owner_emitting.lua

--- ==============================================================================
--- MODULE: A Held Mouse Button Always Comes Back Up
--- DESCRIPTION:
--- Drives the click hold over controlled native helpers: the button is released
--- when its binding is retired, when the admission is withdrawn or when its
--- helper fails, and every failure is reported once.
--- ==============================================================================

local helpers = require("tests.helpers")

local PROCESS = "core.process.adapters.owned_process"
local CLOCK = "core.logger.engine.monotonic"
local LOGGER = "core.logger.engine.shim"
local Errors = require("diagnostics._generated.adapter_errors")

--- Runs a body against a click-hold owner whose helpers the case controls.
--- @param body function Receives the owner and the world.
local function with_owner(body)
	local world = { admitted = true, clock = 1000, starts = {}, warns = {} }
	function world.admission() return world.admitted end
	local process = { start = function(program, args, options)
		if world.constructor then return world.constructor() end
		local child = { started = true, settled = false, cancels = 0 }
		function child.is_settled(self)
			if world.during_receipt then world.during_receipt(self) end
			return self.settled
		end
		function child.cancel(self) self.cancels = self.cancels + 1 end
		world.starts[#world.starts + 1] = { program = program, args = args, options = options, child = child }
		return child
	end }
	local log = helpers.make_logger_stub()
	log.warn = function(_, pattern, ...)
		world.warns[#world.warns + 1] = string.format(pattern, ...)
		if world.during_warning then world.during_warning() end
	end
	local names = { PROCESS, CLOCK, LOGGER, "gestures.engine.click_hold" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[PROCESS], package.loaded[LOGGER] = process, log
	package.loaded[CLOCK] = { now_ms = function() return world.clock end }
	local ok, err = pcall(function()
		local owner = helpers.load_module("gestures.engine.click_hold").new(function()
			return world.admission()
		end)
		body(owner, world)
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- The helper commands started so far.
local function commands(world)
	local out = {}
	for _, start in ipairs(world.starts) do out[#out + 1] = start.args[1] .. " " .. start.args[2] end
	return table.concat(out, ", ")
end

--- Ends the helper at `index` with a result (success by default).
local function settle(world, index, result)
	local child = world.starts[index].child
	child.result = result or { ok = true, exit_code = 0 }
	child.settled = true
end

--- A button held down by an acknowledged helper.
local function hold(owner, world, button, binding)
	helpers.assert_eq(owner.toggle(button, binding), true)
	settle(world, #world.starts)
	owner.pump()
end

local function warning(button, phase, category)
	return "Synthetic mouse button " .. button .. " " .. phase .. " refused (" .. category .. ")."
end

helpers.describe("click hold: a toggle presses, the next releases (click-hold-owner)", function()
	helpers.it("starts a bounded, private mousedown then the mouseup", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.holding(), false)
			hold(owner, world, "1", "a")
			local down = world.starts[1]
			helpers.assert_eq(down.program, "xdotool")
			helpers.assert_eq(down.options.timeout_ms, 10000)
			helpers.assert_eq(down.options.capture_output, false)
			helpers.assert_eq(down.options.authorized(), false, "the helper is no longer in flight")
			helpers.assert_eq(owner.holding(), true)
			helpers.assert_eq(owner.toggle("1", "a"), false)
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
			helpers.assert_true(world.starts[2].options.owner ~= down.options.owner,
				"the process owner refuses a name whose cleanup is still pending")
			helpers.assert_nil(world.starts[2].options.authorized, "a release is never refused")
			settle(world, 2)
			helpers.assert_eq(owner.pump(), true)
			helpers.assert_eq(owner.holding(), false)
			helpers.assert_eq(world.warns, {})
		end)
	end)

	helpers.it("holds the right button as button 3, beside the left one", function()
		with_owner(function(owner, world)
			hold(owner, world, "3", "r")
			hold(owner, world, "1", "l")
			helpers.assert_eq(commands(world), "mousedown 3, mousedown 1")
			helpers.assert_true(world.starts[1].options.owner ~= world.starts[2].options.owner,
				"two helpers never share a process owner")
		end)
	end)

	helpers.it("refuses another button and a withdrawn or unsure admission", function()
		with_owner(function(owner, world)
			for _, button in ipairs({ "2", 1, "" }) do
				helpers.assert_eq(owner.toggle(button, "a"), false, tostring(button))
			end
			for _, admitted in ipairs({ false, "yes" }) do
				world.admitted = admitted
				helpers.assert_eq(owner.toggle("1", "a"), false)
			end
			world.admission = function() error("controlled") end
			helpers.assert_eq(owner.toggle("1", "a"), false)
			helpers.assert_eq(commands(world), "")
		end)
	end)

	helpers.it("admits the mousedown only while its button is still wanted and admitted", function()
		with_owner(function(owner, world)
			owner.toggle("1", "a")
			local authorized = world.starts[1].options.authorized
			helpers.assert_eq(authorized(), true)
			world.admitted = false
			helpers.assert_eq(authorized(), false)
			world.admitted = true
			world.admission = function() owner.retire_binding("1", "a"); return true end
			helpers.assert_eq(authorized(), false, "retired while the admission was asked")
		end)
	end)

	helpers.it("drops a toggle when everything is released while admission is asked", function()
		with_owner(function(owner, world)
			local once = true
			world.admission = function()
				if once then once = false; owner.release_all() end
				return true
			end
			helpers.assert_eq(owner.toggle("1", "a"), false)
			helpers.assert_eq(commands(world), "")
			owner.pump()
			helpers.assert_eq(owner.toggle("1", "a"), true, "and takes the next one after a harvest")
		end)
	end)
end)

helpers.describe("click hold: every release path (click-hold-owner)", function()
	helpers.it("releases when the admission is withdrawn", function()
		with_owner(function(owner, world)
			hold(owner, world, "1", "a")
			world.admitted = false
			helpers.assert_eq(owner.pump(), false)
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
			world.admitted = true
			helpers.assert_eq(owner.toggle("3", "b"), false, "no new hold until the old one is up")
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
		end)
	end)

	helpers.it("release_all cancels a mousedown in flight once, then releases after it", function()
		with_owner(function(owner, world)
			owner.toggle("1", "a")
			helpers.assert_eq(owner.release_all(), false)
			owner.pump()
			local child = world.starts[1].child
			helpers.assert_eq(child.cancels, 1)
			helpers.assert_eq(commands(world), "mousedown 1", "no mouseup before the helper is gone")
			settle(world, 1, { ok = false, error = "cancelled" })
			owner.pump()
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
			helpers.assert_eq(world.starts[2].child.cancels, 0)
			owner.pump()
			helpers.assert_eq(world.starts[2].child.cancels, 0, "a release is never canceled")
			helpers.assert_eq(owner.toggle("3", "b"), false, "no new hold while retiring")
			settle(world, 2)
			helpers.assert_eq(owner.pump(), true)
			helpers.assert_eq(owner.toggle("3", "b"), true)
			helpers.assert_eq(world.warns, {}, "a cancellation asked for is no failure")
		end)
	end)

	helpers.it("stays silent for a press the source admission refused after retirement", function()
		with_owner(function(owner, world)
			owner.toggle("1", "a")
			owner.release_all()
			settle(world, 1, { ok = false, error = Errors.PROCESS_SOURCE_ADMISSION_REFUSED })
			owner.pump()
			helpers.assert_eq(world.warns, {})
		end)
	end)

	helpers.it("retires only the binding that holds the button", function()
		with_owner(function(owner, world)
			hold(owner, world, "1", "a")
			for _, other in ipairs({ { "1", "b" }, { "3", "a" }, { "1", nil } }) do
				helpers.assert_eq(owner.retire_binding(other[1], other[2]), true)
			end
			helpers.assert_eq(commands(world), "mousedown 1")
			helpers.assert_eq(owner.retire_binding("1", "a"), false, "not released yet")
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
			settle(world, 2)
			helpers.assert_eq(owner.retire_binding("1", "a"), true)
		end)
	end)

end)

helpers.describe("click hold: captured retirements (click-hold-owner)", function()
	helpers.it("a captured binding retirement releases that hold, never its successor", function()
		with_owner(function(owner, world)
			local nothing = owner.capture_binding_retirement("1", "a")
			hold(owner, world, "1", "a")
			local stranger = owner.capture_binding_retirement("1", "b")
			local retire = owner.capture_binding_retirement("1", "a")
			nothing(); stranger()
			helpers.assert_eq(commands(world), "mousedown 1")
			retire()
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1")
			settle(world, 2)
			owner.pump()
			owner.toggle("1", "a")
			settle(world, 3, { ok = false, exit_code = 1 })
			retire()
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1, mousedown 1",
				"a finished obligation's retirement touches nothing")
		end)
	end)

	helpers.it("a captured retirement releases both current holds, never later ones", function()
		with_owner(function(owner, world)
			hold(owner, world, "1", "a")
			hold(owner, world, "3", "b")
			owner.capture_retirement()()
			helpers.assert_eq(commands(world), "mousedown 1, mousedown 3, mouseup 1, mouseup 3")
			settle(world, 3); settle(world, 4)
			owner.pump()
			local retire = owner.capture_retirement()
			hold(owner, world, "3", "c")
			retire()
			owner.pump()
			helpers.assert_eq(#world.starts, 5)
			helpers.assert_eq(owner.holding(), true)
		end)
	end)

	helpers.it("retiring from inside a harvest does not harvest again", function()
		with_owner(function(owner, world)
			hold(owner, world, "3", "r")
			local retire_later = owner.capture_binding_retirement("3", "r")
			local retire_all = owner.capture_retirement()
			owner.toggle("1", "a")
			local reentered = {}
			world.during_receipt = function()
				world.during_receipt = nil
				reentered.pump = owner.pump()
				reentered.toggle = owner.toggle("1", "a")
				retire_later(); retire_all()
				reentered.binding = owner.retire_binding("3", "r")
				reentered.started = #world.starts
			end
			owner.pump()
			helpers.assert_eq(reentered, { pump = false, toggle = false, binding = false, started = 2 })
		end)
	end)
end)

helpers.describe("click hold: a failing helper (click-hold-owner)", function()
	helpers.it("names why a mousedown failed, once, and releases the button", function()
		local cases = {
			{ { not_found = true }, nil, "unavailable" },
			{ {}, false, "receipt_unknown" },
			{ {}, { ok = false, error = Errors.PROCESS_DEADLINE_EXCEEDED, exit_code = -1 }, "deadline" },
			{ {}, { ok = false, exit_code = 3 }, "exit_failed" },
			{ {}, { ok = false, exit_code = 0 }, "native_refused" },
			{ {}, { ok = false }, "native_refused" },
			{ {}, { ok = false, error = "cancelled", exit_code = 0 }, "native_refused" },
		}
		for _, case in ipairs(cases) do
			with_owner(function(owner, world)
				owner.toggle("1", "a")
				local child = world.starts[1].child
				for key, value in pairs(case[1]) do child[key] = value end
				child.result = case[2] or nil
				child.settled = true
				owner.pump()
				helpers.assert_eq(world.warns, { warning("1", "DOWN", case[3]) })
				helpers.assert_eq(commands(world), "mousedown 1, mouseup 1", case[3])
			end)
		end
	end)

	helpers.it("forgets a mousedown that never started: nothing is down", function()
		with_owner(function(owner, world)
			owner.toggle("3", "a")
			local child = world.starts[1].child
			child.started, child.settled, child.result = false, true, { ok = false }
			helpers.assert_eq(owner.pump(), true)
			helpers.assert_eq(owner.holding(), false)
			helpers.assert_eq(commands(world), "mousedown 3")
			helpers.assert_eq(world.warns, { warning("3", "DOWN", "dispatch_refused") })
		end)
	end)

	helpers.it("warns as soon as the failure shows, without releasing before it settles", function()
		with_owner(function(owner, world)
			owner.toggle("1", "a")
			world.starts[1].child.result = { ok = false, exit_code = 1 }
			owner.pump(); owner.pump()
			helpers.assert_eq(world.warns, { warning("1", "DOWN", "exit_failed") })
			helpers.assert_eq(commands(world), "mousedown 1")
		end)
	end)

	helpers.it("retries a failed mouseup only after the retry delay, warning once", function()
		with_owner(function(owner, world)
			hold(owner, world, "1", "a")
			owner.toggle("1", "a")
			settle(world, 2, { ok = false, exit_code = 1 })
			helpers.assert_eq(owner.pump(), false)
			world.clock = world.clock + 499
			owner.pump()
			helpers.assert_eq(#world.starts, 2)
			world.clock = world.clock + 1
			owner.pump()
			helpers.assert_eq(commands(world), "mousedown 1, mouseup 1, mouseup 1")
			settle(world, 3, { ok = false, exit_code = 1 })
			owner.pump()
			helpers.assert_eq(world.warns, { warning("1", "UP", "exit_failed") })
			world.clock = world.clock + 500
			owner.pump()
			settle(world, 4)
			helpers.assert_eq(owner.pump(), true)
		end)
	end)

end)

helpers.describe("click hold: a helper out of reach (click-hold-owner)", function()
	helpers.it("reports a helper that cannot be canceled or read", function()
		with_owner(function(owner, world)
			world.constructor = function()
				return { is_settled = function() error("controlled") end, cancel = function() end }
			end
			owner.toggle("1", "a")
			helpers.assert_eq(world.warns, { warning("1", "DOWN", "receipt_unknown") })
			helpers.assert_eq(owner.holding(), true)
		end)
		with_owner(function(owner, world)
			owner.toggle("1", "a")
			local child = world.starts[1].child
			owner.pump()
			helpers.assert_eq(child.cancels, 0)
			child.cancel = function() error("late replacement") end
			owner.release_all()
			helpers.assert_eq(child.cancels, 1, "the capability captured at start is the one used")
			helpers.assert_eq(world.warns, {})
		end)
		with_owner(function(owner, world)
			world.constructor = function()
				return { is_settled = function() return false end, cancel = function() error("controlled") end }
			end
			owner.toggle("1", "a")
			owner.release_all()
			helpers.assert_eq(world.warns, { warning("1", "DOWN", "cancel_unknown") })
		end)
	end)

	helpers.it("keeps the button owed when the helper's start cannot be known", function()
		local shapes = {
			function() error("controlled") end,
			function() return nil end,
			function() return { cancel = function() end } end,
			function() return { is_settled = function() return true end } end,
		}
		for index, shape in ipairs(shapes) do
			with_owner(function(owner, world)
				world.constructor = shape
				helpers.assert_eq(owner.toggle("1", "a"), false, "shape " .. index)
				helpers.assert_eq(owner.holding(), true)
				helpers.assert_eq(owner.pump(), false)
				helpers.assert_eq(world.warns, { warning("1", "DOWN", "constructor_unknown") })
			end)
		end
	end)
end)
