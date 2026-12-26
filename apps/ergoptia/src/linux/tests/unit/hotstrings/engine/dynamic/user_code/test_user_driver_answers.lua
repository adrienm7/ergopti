--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_driver_answers.lua

--- ==============================================================================
--- MODULE: Programmable Driver Answers
--- DESCRIPTION:
--- What the shared lifecycle answers its driver: the outcome of a deferred
--- report, the posture after a switch or a restore that something else
--- interrupted, and which refusal its log names.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_driver_world")

--- A started, enabled world with one operation waiting for its completion.
local function running(extra)
	local w = World.ready(extra)
	w.hold = true
	helpers.assert_eq(w.module.request("x@c"), true)
	return w
end

--- A started, enabled world whose native binding `change` has altered.
local function started(change)
	local w = World.new()
	local plain = w.ports.native_binding
	w.ports.native_binding = function(native)
		local binding = plain(native)
		change(w, binding)
		return binding
	end
	w.source = World.SOURCE
	w.module.start(w.native)
	helpers.assert_eq((w.module.set_enabled(true)), true)
	return w
end

--- A world with one held operation whose retirement the native owner refuses.
--- @return table world, table asked The retirement reasons it was asked.
local function owing()
	local asked = {}
	local w = started(function(_, binding)
		binding.retire = function(_, _, reason) asked[#asked + 1] = reason; return false end
	end)
	w.hold = true
	helpers.assert_eq(w.module.request("x@c"), true)
	return w, asked
end

helpers.describe("programmable driver: a deferred report", function()
	helpers.it("answers its driver whether it was deferred or delivered", function()
		local held, mode, answer = nil, nil, true
		local w = World.ready({
			defer_report = function(report) held = report; return mode end,
			notify = function() return answer end,
		})
		w.commit_answer = false
		w.module.request("x@c")
		helpers.assert_eq(held("output-refused", "a"), true)
		answer = false
		helpers.assert_eq(held("output-refused", "a"), false)
		mode = true
		helpers.assert_eq(held("output-refused", "a"), true)
		mode = false
		helpers.assert_eq(held("output-refused", "a"), false)
	end)
end)

helpers.describe("programmable driver: the refusal its log names", function()
	helpers.it("is the activation interval when that change could not cancel", function()
		local w = running()
		w.cancel_answer = false
		helpers.assert_eq((w.module.set_time_activation(3)), false)
		helpers.assert_contains(w.errors[1], "rule=activation interval")
	end)

	helpers.it("is the configuration inverse when a restore could not cancel", function()
		local w = running()
		local snapshot = w.module.scope_snapshot()
		w.cancel_answer = false
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_contains(w.errors[1], "rule=configuration inverse")
	end)
end)

helpers.describe("programmable driver: an interrupted switch", function()
	helpers.it("keeps what a switch made while the source was read asked for", function()
		local w = World.new()
		w.source = World.SOURCE
		w.module.start(w.native)
		local nested
		w.on_read = function()
			w.on_read = nil
			nested = w.module.set_enabled(true)
		end
		helpers.assert_eq((w.module.set_enabled(true)), false, "superseded")
		helpers.assert_eq(nested, true)
		helpers.assert_eq((w.module.reload()), true)
		helpers.assert_eq(w.module.is_enabled(), true)
	end)

	helpers.it("stays off after a switch off that followed a failed reload", function()
		local w = World.ready()
		w.source = "not lua!"
		helpers.assert_eq((w.module.reload()), false)
		helpers.assert_eq((w.module.set_enabled(false)), true)
		w.source = World.SOURCE
		helpers.assert_eq((w.module.reload()), true)
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("retries a refused cancellation on the next switch off", function()
		local w = running()
		w.cancel_answer = false
		helpers.assert_eq((w.module.set_enabled(false)), false)
		helpers.assert_eq((w.module.set_enabled(false)), false)
		w.cancel_answer = true
		helpers.assert_eq((w.module.set_enabled(false)), true)
	end)

	helpers.it("asks the native owner nothing when it is already off", function()
		local w, asked = owing()
		helpers.assert_eq((w.module.set_enabled(false)), true)
		w.done("t")
		local before = #asked
		helpers.assert_eq((w.module.set_enabled(false)), true)
		helpers.assert_eq(#asked, before)
	end)

	helpers.it("keeps the problem the menu shows after a load it cannot admit", function()
		local w = World.new()
		w.source = "not lua!"
		w.module.start(w.native)
		w.module.set_enabled(true)
		helpers.assert_eq(w.module.problem(), "failed")
		w.source, w.dir = World.SOURCE, "/not\255text"
		helpers.assert_eq((w.module.set_enabled(true)), false)
		helpers.assert_eq(w.module.problem(), "failed")
	end)
end)

--- A started, enabled world that applies its interval itself and runs `during`
--- once, in the middle of a restore. `cancelling` answers a cancellation.
local function restoring(during, cancelling)
	local w = started(function(world, binding)
		binding.invoke = function()
			return { start = function() return true end, cancel = function() return cancelling(world) end }
		end
	end)
	local pending
	w.ports.apply_time = function()
		local action = pending
		pending = nil
		if action then action(w) end
		return true
	end
	w.module.set_time_activation(1)
	local snapshot = w.module.scope_snapshot()
	helpers.assert_eq(w.module.scope_adopt(snapshot, 2, true), true)
	pending = during
	return w, snapshot
end

helpers.describe("programmable driver: a restore", function()
	helpers.it("takes no inverse of a closed feature that still owes a retirement", function()
		local w = owing()
		w.source = nil
		helpers.assert_eq((w.module.reload()), false)
		helpers.assert_true(w.module.scope_snapshot() ~= nil, "nothing is owed yet")
		w.done("t")
		helpers.assert_nil(w.module.scope_snapshot())
	end)

	helpers.it("answers no when the owner cannot take the inverse back", function()
		local w, snapshot = restoring(function(world)
			world.module.request("x@c")
		end, function() return false end)
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_nil(w.module.preview("x@c"), "the cancellation is still owed")
	end)

	helpers.it("leaves the interval of a change made while it restored", function()
		local w, snapshot = restoring(function(world)
			world.module.request("x@c")
		end, function(world)
			world.module.set_time_activation(3)
			return true
		end)
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_eq(w.module.time_activation(), 3)
	end)
end)
