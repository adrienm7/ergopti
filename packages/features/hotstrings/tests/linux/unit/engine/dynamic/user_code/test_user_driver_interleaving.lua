--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_driver_interleaving.lua

--- ==============================================================================
--- MODULE: Programmable Driver Interleaving
--- DESCRIPTION:
--- A change made while another is in progress wins, and a refused cancellation
--- keeps every later change closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_driver_world")

--- Runs `action` once, at the next read of the source.
local function at_next_read(w, action)
	w.on_read = function()
		w.on_read = nil
		action()
	end
end

local function desired(w)
	return w.module.scope_snapshot().desired
end

--- A world with a running request whose cancellation is refused.
local function stuck()
	local w = World.ready()
	w.hold = true
	assert(w.module.request("x@c"))
	w.cancel_answer = false
	return w
end

helpers.describe("programmable driver: a change during a load", function()
	helpers.it("abandons the load another operation overtook", function()
		local w = World.new()
		w.source = World.SOURCE
		w.module.start(w.native)
		w.module.set_time_activation(1)
		at_next_read(w, function() w.module.set_time_activation(1) end)
		helpers.assert_eq((w.module.set_enabled(true)), false)
		helpers.assert_eq(w.module.count(), 0)
		helpers.assert_eq(w.module.is_enabled(), false)
		helpers.assert_eq((w.module.set_enabled(false)), true)
		helpers.assert_eq(desired(w), false, "switching off withdraws the wish")
	end)

	helpers.it("survives a stop made while the source is read", function()
		local w = World.new()
		w.source = World.SOURCE
		w.module.start(w.native)
		at_next_read(w, function() w.module.stop() end)
		helpers.assert_eq((w.module.set_enabled(true)), false)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("does not confirm an enabled source another operation overtook", function()
		local w = World.ready()
		at_next_read(w, function() w.module.set_time_activation(0.5) end)
		helpers.assert_eq((w.module.set_enabled(true)), false)
	end)
end)

helpers.describe("programmable driver: the interval", function()
	helpers.it("enables nothing when the default interval is refused", function()
		local w = World.new({ apply_time = function() return false end })
		w.source = World.SOURCE
		w.module.start(w.native)
		helpers.assert_eq((w.module.set_enabled(true)), false)
		helpers.assert_eq(w.module.count(), 0)
		helpers.assert_eq((w.module.set_time_activation(2)), false)
		helpers.assert_nil(w.module.time_activation())
	end)

	helpers.it("yields to an interval set while the native owner applied it", function()
		local w
		local nested = false
		w = World.ready({ apply_time = function()
			if nested then
				nested = false
				w.module.set_time_activation(3)
			end
			return true
		end })
		nested = true
		helpers.assert_eq((w.module.set_time_activation(2)), false)
		helpers.assert_eq(w.module.time_activation(), 3)
	end)

	helpers.it("retires the running work when the interval changes", function()
		local w = World.ready()
		w.hold = true
		w.module.request("x@c")
		w.module.set_time_activation(1)
		helpers.assert_eq(w.done("a"), false)
		helpers.assert_eq(w.retired, "stale-completion")
	end)
end)

helpers.describe("programmable driver: refused cancellations", function()
	helpers.it("keeps the interval, the disable and the reload closed", function()
		local w = stuck()
		helpers.assert_eq((w.module.set_time_activation(1)), false)
		helpers.assert_eq(w.module.time_activation(), 0.5)
		helpers.assert_eq((w.module.set_enabled(false)), false)
		helpers.assert_eq((w.module.set_enabled(false)), false, "asked again")
		helpers.assert_eq((w.module.reload()), false)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("does not load a source over retained work", function()
		local w = stuck()
		w.source = "not lua"
		helpers.assert_eq((w.module.reload()), false)
		helpers.assert_nil(w.module.problem(), "the new source was never read for publication")
		helpers.assert_eq(#w.warns, 0, "no refusal of that source is told")
	end)

	helpers.it("restores nothing while the cancellation is refused", function()
		local w = World.ready()
		local snapshot = w.module.scope_snapshot()
		w.hold = true
		w.module.request("x@c")
		w.cancel_answer = false
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("restores no posture another operation overtook", function()
		local w
		local nested = false
		w = World.ready({ apply_time = function()
			if nested then
				nested = false
				w.module.set_time_activation(4)
			end
			return true
		end })
		local snapshot = w.module.scope_snapshot()
		nested = true
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_eq(w.module.time_activation(), 4)
	end)
end)

helpers.describe("programmable driver: what stays after a change", function()
	helpers.it("runs nothing once switched off", function()
		local w = World.ready()
		helpers.assert_eq((w.module.set_enabled(false)), true)
		helpers.assert_eq(w.module.request("x@c"), false)
		helpers.assert_eq(desired(w), false)
	end)

	helpers.it("keeps a reload of a switched-off source switched off", function()
		local w = World.ready()
		w.module.set_enabled(false)
		helpers.assert_eq((w.module.reload()), true)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("withdraws the wish after a failed enable and after a stop", function()
		local w = World.new()
		w.module.start(w.native)
		helpers.assert_eq((w.module.set_enabled(true)), false)
		helpers.assert_eq(desired(w), false)
		w = World.ready()
		w.module.stop()
		w.module.start(w.native)
		helpers.assert_eq(desired(w), false)
	end)

	helpers.it("follows a moved route once it is loaded again", function()
		local w = World.ready()
		w.dir = "/other"
		helpers.assert_eq((w.module.reload()), true)
		w.hold = true
		helpers.assert_eq(w.module.request("x@c"), true)
		helpers.assert_eq(w.done("a"), true)
	end)

	helpers.it("leaves a claimed suffix to its native action", function()
		local w = World.ready({ claims = function() return true end })
		helpers.assert_eq(w.module.request("x@c"), false)
	end)
end)

helpers.describe("programmable driver: what is told once", function()
	helpers.it("does not repeat the same refusal", function()
		local w = World.new()
		w.module.start(w.native)
		w.source = "not lua"
		w.module.set_enabled(true)
		w.module.set_enabled(true)
		helpers.assert_eq(#w.warns, 1)
		helpers.assert_eq(#w.notified, 1)
		helpers.assert_eq(w.notified[1].severity, "warning")
	end)

	helpers.it("drops the problem once a source publishes", function()
		local w = World.new()
		w.module.start(w.native)
		w.module.set_enabled(true)
		helpers.assert_eq(w.module.problem(), "missing")
		w.source = World.SOURCE
		helpers.assert_eq((w.module.set_enabled(true)), true)
		helpers.assert_nil(w.module.problem())
	end)

	helpers.it("treats an invalid result as the script's own failure", function()
		local w = World.ready(nil, 'return function() return { { id = "a", suffix = "@c", preview = "A", '
			.. 'callback = function() return "" end } } end')
		w.module.request("x@c")
		helpers.assert_eq(#w.errors, 0)
		helpers.assert_contains(w.warns[1], "script failed (invalid-result")
	end)
end)
