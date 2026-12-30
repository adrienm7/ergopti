--- tests/unit/core/lifecycle/engine/test_engine_worker_succession.lua

--- ==============================================================================
--- MODULE: Native Worker Succession Contract
--- DESCRIPTION:
--- A completion may start the next worker, stop the owner or resume it while a
--- frame of the previous worker is still running. That frame must neither release
--- nor cancel the worker that followed it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.unit.core.lifecycle.engine.worker_fixture")

--- Lets the first worker's process settle, with the next worker's still running.
local function settle_first(f)
	f.completed(0)
	f.settled = true
	f.notify()
end

--- Starts the next worker from the completion of the first one, once.
local function start_next(f)
	if #f.done > 1 then return end
	f.settled = false
	f.next_started = f.run("next")
end

helpers.describe("native worker succession (engine-native-worker)", function()
	helpers.it("keeps the next worker when the first one settles while its timer is being stopped", function()
		local f = fixture({
			complete = start_next,
			timer_stop = function(f)
				if f.stops == 1 then f.notify() end
				return 0
			end,
		})
		helpers.assert_eq(f.run("first"), true)
		settle_first(f)
		helpers.assert_eq(f.next_started, true)
		helpers.assert_eq(f.done, { { 0, "first" } })
		helpers.assert_eq(f.owner.has_pending(), true, "the next worker is still owned")
	end)

	helpers.it("completes once and keeps the next worker when admission lets the first one settle", function()
		local reentered = false
		local f = fixture({
			complete = start_next,
			admission = function(f)
				if f.settled and not reentered then
					reentered = true
					f.notify()
				end
				return true
			end,
		})
		helpers.assert_eq(f.run("first"), true)
		settle_first(f)
		helpers.assert_eq(reentered, true)
		helpers.assert_eq(f.done, { { 0, "first" } })
		helpers.assert_eq(f.owner.has_pending(), true, "the next worker is still owned")
	end)

	helpers.it("retires nothing more for a worker released while its handle was being asked", function()
		local reentered, retired = false, 0
		local f = fixture({ is_settled = function(f)
			if f.settled and not reentered then
				reentered = true
				f.notify()
				f.ports.retire = function() retired = retired + 1; return true end
			end
			return f.settled
		end })
		f.run("first")
		settle_first(f)
		helpers.assert_eq({ reentered, retired, f.owner.has_pending() }, { true, 0, false })
	end)
end)

helpers.describe("native worker already retired (engine-native-worker)", function()
	helpers.it("ignores a tick of a retired worker's timer", function()
		local f = fixture({ pulse = function() return true end })
		f.run("first")
		local late_tick = f.tick
		settle_first(f)
		helpers.assert_eq(f.owner.has_pending(), false)
		late_tick()
		helpers.assert_eq(f.pulses, {}, "a retired worker is not pulsed")
		helpers.assert_eq(f.terminated, {})
	end)

	helpers.it("does not terminate a worker the tick itself finds settled", function()
		local f = fixture()
		f.run("first")
		f.completed(0)
		f.settled = true
		f.tick()
		helpers.assert_eq(f.done, { { 0, "first" } })
		helpers.assert_eq(f.owner.has_pending(), false)
		helpers.assert_eq(f.terminated, {})
	end)

	helpers.it("refuses the admission and the status of a retired worker", function()
		local f = fixture()
		f.run("first")
		helpers.assert_eq(f.admitted(), true)
		settle_first(f)
		helpers.assert_eq(f.admitted(), false)
		f.completed(4)
		helpers.assert_eq(f.observed, { 0 })
	end)
end)

--- Runs a worker that settles while the last check of its start asks for admission,
--- then does what the case says before that check gets its answer.
local function settled_during_start(after)
	local reentered = false
	local f = fixture({ admission = function(f)
		if f.notify and not reentered then
			reentered = true
			after(f)
		end
		return true
	end })
	local answer = f.run("first")
	helpers.assert_eq(reentered, true)
	return answer, f
end

helpers.describe("native worker start revoked at its last check (engine-native-worker)", function()
	helpers.it("answers false once the owner was resumed", function()
		helpers.assert_eq((settled_during_start(function(f)
			settle_first(f)
			f.owner.set_paused(false)
		end)), false)
	end)

	helpers.it("answers false once the owner was stopped and resumed after the release", function()
		helpers.assert_eq((settled_during_start(function(f)
			settle_first(f)
			f.owner.stop()
			f.owner.set_paused(false)
		end)), false)
	end)

	helpers.it("answers false once the owner was stopped, then resumed by the release", function()
		local answer, f = settled_during_start(function(f)
			f.owner.stop()
			helpers.assert_eq(f.owner.set_paused(false), false, "the stopped worker is still owned")
			settle_first(f)
		end)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(f.done, {}, "a stopped worker reports nothing")
		helpers.assert_eq(f.run("next"), true, "the release resumed the owner")
	end)
end)
