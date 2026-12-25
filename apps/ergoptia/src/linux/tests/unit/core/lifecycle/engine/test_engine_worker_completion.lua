--- tests/unit/core/lifecycle/engine/test_engine_worker_completion.lua

--- ==============================================================================
--- MODULE: Native Worker Completion Contract
--- DESCRIPTION:
--- What is delivered once a handle physically settles, and what a late or
--- reentrant callback can no longer do.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.unit.core.lifecycle.engine.worker_fixture")

helpers.describe("native worker completion (engine-native-worker)", function()
	helpers.it("delivers whole statuses as they are and anything else as -1", function()
		for _, case in ipairs({ { 0, 0 }, { 3, 3 }, { 255, 255 }, { 1.5, -1 }, { "0", -1 }, { false, -1 } }) do
			local f = fixture()
			f.run("x")
			f.finish(case[1])
			helpers.assert_eq(f.done, { { case[2], "x" } })
			helpers.assert_eq(f.observed, { case[2] })
		end
		local f = fixture()
		f.run("x")
		f.finish(nil)
		helpers.assert_eq(f.done, { { -1, "x" } })
	end)

	helpers.it("delivers nothing for a handle that settled without a status", function()
		local f = fixture()
		f.run()
		f.settled = true
		f.notify()
		helpers.assert_eq(f.owner.has_pending(), false)
		helpers.assert_eq(f.done, {})
	end)

	helpers.it("ignores a completion once admission is withdrawn or the entry released", function()
		local f = fixture()
		f.run()
		f.admit = false
		f.completed(0)
		helpers.assert_eq(f.observed, {})
		f.admit = true
		f.completed(0)
		helpers.assert_eq(f.observed, { 0 })
		f.settled = true
		f.notify()
		local admissions = f.admissions
		f.completed(0)
		helpers.assert_eq(f.observed, { 0 })
		helpers.assert_eq(f.admissions, admissions, "a released entry asks nothing")
		helpers.assert_eq(f.admitted(), false)
	end)

	helpers.it("ignores a completion after a timeout cancelled the entry", function()
		local f = fixture()
		f.run()
		for _ = 1, 4 do f.tick() end
		helpers.assert_eq(f.owner.has_pending(), true)
		f.completed(0)
		helpers.assert_eq(f.observed, {})
		f.settled = true
		f.notify()
		helpers.assert_eq(f.done, {})
	end)

	helpers.it("survives a completion port that raises and still reports idle", function()
		local f = fixture({ complete = function() error("complete probe") end })
		f.run()
		local idle = 0
		f.owner.when_settled(function() idle = idle + 1 end)
		f.finish(0)
		helpers.assert_eq(idle, 1)
		helpers.assert_eq(f.owner.has_pending(), false)
	end)
end)

helpers.describe("native worker delivery guards (engine-native-worker)", function()
	helpers.it("holds idle observers while a successor started by the completion is pending", function()
		local f = fixture({ complete = function(f)
			if #f.done == 1 then f.settled = false; helpers.assert_eq(f.run("successor"), true) end
		end })
		f.run()
		local idle = 0
		f.owner.when_settled(function() idle = idle + 1 end)
		f.finish(0)
		helpers.assert_eq(idle, 0)
		f.finish(0)
		helpers.assert_eq(idle, 1)
	end)

	helpers.it("probes a released handle no more", function()
		local f = fixture()
		f.run()
		f.finish(0)
		local probes = f.probes
		f.notify()
		f.tick()
		helpers.assert_eq(f.probes, probes)
		helpers.assert_eq(#f.done, 1)
	end)
end)

helpers.describe("native worker settlement races (engine-native-worker)", function()
	helpers.it("takes only a literal true as physical settlement", function()
		for _, answer in ipairs({ function() return 1 end, function() error(true) end, function() return false end }) do
			local f = fixture({ is_settled = answer })
			f.run()
			f.completed(0)
			f.notify()
			helpers.assert_eq(f.owner.has_pending(), true)
			helpers.assert_eq(f.stops, 0)
		end
	end)

	helpers.it("asks admission once more before delivering a recorded status", function()
		local f = fixture()
		f.run()
		f.completed(0)
		f.admit = false
		f.settled = true
		f.notify()
		helpers.assert_eq(f.done, {})
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("withdraws delivery when the last admission cancels the entry", function()
		local late, armed, probes = false, false, 0
		local f = fixture({
			admission = function(f) if late then late = false; f.owner.stop() end return true end,
			is_settled = function()
				if not armed then return false end
				probes = probes + 1
				return probes == 1
			end,
		})
		f.run()
		f.completed(0)
		late, armed = true, true
		f.notify()
		helpers.assert_eq(late, false, "the last admission ran")
		helpers.assert_eq(f.done, {})
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("never releases a successor acquired while the last admission was running", function()
		local late = false
		local f = fixture({ admission = function(f)
			if late then
				late = false
				f.owner.when_settled(function()
					f.owner.set_paused(false)
					f.settled = false
					helpers.assert_eq(f.run("successor"), true)
				end)
				f.owner.stop()
			end
			return true
		end })
		f.run()
		f.completed(0)
		late = true
		f.settled = true
		f.notify()
		helpers.assert_eq(#f.captured, 2)
		helpers.assert_eq(f.owner.has_pending(), true)
		helpers.assert_eq(f.done, {})
	end)
end)

helpers.describe("native worker reentrant callbacks (engine-native-worker)", function()
	helpers.it("ignores a close callback repeated while completion is being delivered", function()
		local late = false
		local f = fixture({ admission = function(f)
			if late then late = false; f.closes[1]() end
			return true
		end })
		f.run()
		f.completed(0)
		late = true
		f.settled = true
		f.probes = 0
		f.notify()
		helpers.assert_eq(f.probes, 1, "the retired timer's callback re-enters nothing")
		helpers.assert_eq(#f.done, 1)
	end)
end)
