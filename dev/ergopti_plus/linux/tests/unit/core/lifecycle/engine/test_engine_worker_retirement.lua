--- tests/unit/core/lifecycle/engine/test_engine_worker_retirement.lua

--- ==============================================================================
--- MODULE: Native Worker Retirement Contract
--- DESCRIPTION:
--- Ticks, cancellation, pause, idle observers and the receipts each retirement
--- step needs.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.unit.core.lifecycle.engine.worker_fixture")

helpers.describe("native worker ticks and cancellation (engine-native-worker)", function()
	helpers.it("cancels exactly when the elapsed ticks reach the timeout, then forces", function()
		local f = fixture()
		f.run()
		for _ = 1, 3 do f.tick() end
		helpers.assert_eq(f.terminated, {})
		f.tick()
		helpers.assert_eq(f.terminated, { false })
		f.tick()
		helpers.assert_eq(f.terminated, { false, true })
	end)

	helpers.it("never times a service out", function()
		local f = fixture({ ports = { timeout_ms = false } })
		f.run()
		for _ = 1, 40 do f.tick() end
		helpers.assert_eq(f.terminated, {})
		f.admit = false
		f.tick()
		helpers.assert_eq(f.terminated, { false })
	end)

	helpers.it("releases from the tick a handle that never notified, terminating nothing", function()
		local f = fixture()
		f.run()
		f.completed(0)
		f.settled = true
		f.tick()
		helpers.assert_eq(f.owner.has_pending(), false)
		helpers.assert_eq(#f.done, 1)
		helpers.assert_eq(f.terminated, {})
		f.tick()
		helpers.assert_eq(f.terminated, {})
	end)

	helpers.it("pulses with the binding and continues only on a literal true", function()
		local f = fixture({ pulse = function() return true end })
		f.run("bound")
		f.tick()
		helpers.assert_eq(f.pulses, { "bound" })
		helpers.assert_eq(f.terminated, {})
		f.settled = true
		f.tick()
		local pulses = #f.pulses
		f.tick()
		helpers.assert_eq(#f.pulses, pulses, "a late tick pulses nothing")
		for _, pulse in ipairs({ function() return false end, function() return 1 end, function() error(true) end }) do
			local g = fixture({ pulse = pulse })
			g.run()
			g.tick()
			helpers.assert_eq(g.terminated, { false }, "one cancellation per refused pulse")
		end
	end)

	helpers.it("terminates gently first and survives a raising terminate", function()
		local f = fixture({ terminate = function() error("terminate probe") end })
		f.run()
		helpers.assert_eq(f.owner.stop(), false)
		helpers.assert_eq(f.owner.stop(), false)
		helpers.assert_eq(f.terminated, { false, true })
	end)
end)

helpers.describe("native worker clock units (engine-native-worker)", function()
	helpers.it("converts both millisecond bounds by the same factor", function()
		-- Enough ticks that a factor off by one part in a thousand moves the edge.
		local f = fixture({ ports = { retry_ms = 1, timeout_ms = 5000 } })
		f.run()
		for _ = 1, 4999 do f.tick() end
		helpers.assert_eq(f.terminated, {})
		f.tick()
		helpers.assert_eq(f.terminated, { false })
		local slow = fixture({ ports = { retry_ms = 5000, timeout_ms = 60000 } })
		slow.run()
		helpers.assert_eq({ slow.timer_starts[1][2], slow.timer_starts[1][3] }, { 5000, 5000 })
	end)
end)

helpers.describe("native worker pause and idle (engine-native-worker)", function()
	helpers.it("stays paused after a stop until resumed", function()
		local f = fixture({ retire = function() return true end })
		f.run("x")
		helpers.assert_eq(f.owner.stop(), false)
		f.finish(0)
		helpers.assert_eq(f.done, {})
		helpers.assert_eq(f.retires, { { "x", nil, true } })
		helpers.assert_eq(f.run(), false)
		helpers.assert_eq(#f.captured, 1)
	end)

	helpers.it("resumes by itself once the pending work retires after set_paused(false)", function()
		local f = fixture()
		f.run()
		helpers.assert_eq(f.owner.set_paused(true), false)
		helpers.assert_eq(f.terminated, { false })
		helpers.assert_eq(f.owner.set_paused(false), false)
		helpers.assert_eq(f.run(), false)
		f.settled = true
		f.notify()
		f.settled = false
		helpers.assert_eq(f.run(), true)
	end)

	helpers.it("answers true for an idle pause and refuses a non-boolean", function()
		local f = fixture()
		helpers.assert_eq(f.owner.set_paused(true), true)
		helpers.assert_eq(f.owner.set_paused(nil), false)
		helpers.assert_eq(f.owner.set_paused("false"), false)
		helpers.assert_eq(f.run(), false, "a refused value resumes nothing")
	end)

	helpers.it("calls idle observers once, at once when idle, and isolates their errors", function()
		local f = fixture()
		local calls = {}
		helpers.assert_eq(f.owner.when_settled("no"), false)
		helpers.assert_eq(f.owner.when_settled(function() calls[#calls + 1] = "now"; error("probe") end), true)
		helpers.assert_eq(calls, { "now" })
		f.run()
		helpers.assert_eq(f.owner.when_settled(function() calls[#calls + 1] = "first"; error("probe") end), true)
		f.owner.when_settled(function() calls[#calls + 1] = "second" end)
		helpers.assert_eq(calls, { "now" })
		f.finish(0)
		f.settled = false
		f.run()
		f.finish(0)
		helpers.assert_eq(calls, { "now", "first", "second" })
	end)
end)

helpers.describe("native worker retirement receipts (engine-native-worker)", function()
	helpers.it("retires once with binding, status and cancellation, before the timer", function()
		local f = fixture({ retire = function(f) helpers.assert_eq(f.stops, 0); return true end,
			close = function() return true end })
		f.run("x")
		f.finish(4)
		f.tick()
		helpers.assert_eq(f.retires, { { "x", 4, false } })
		helpers.assert_eq(f.owner.has_pending(), true)
		f.closes[1]()
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("retains the entry until the retirement answers a literal true", function()
		for _, answer in ipairs({ function() return 1 end, function() return false end, function() error(true) end }) do
			local accept = false
			local f = fixture({ retire = function() if accept then return true end return answer() end })
			f.run()
			f.finish(0)
			helpers.assert_eq(f.owner.has_pending(), true)
			helpers.assert_eq(f.stops, 0)
			accept = true
			f.tick()
			helpers.assert_eq(f.owner.has_pending(), false)
			helpers.assert_eq(#f.retires, 2)
		end
	end)

	helpers.it("does not reenter a retirement in progress", function()
		local f = fixture({ retire = function(f) f.notify(); return true end })
		f.run()
		f.finish(0)
		helpers.assert_eq(#f.retires, 1)
		helpers.assert_eq(#f.done, 1)
	end)

	helpers.it("stops the timer only on a zero or true receipt, and only once", function()
		for _, answer in ipairs({ function() return 1 end, function() return false end, function() return nil end,
				function() error(0, 0) end, function() error(true) end }) do
			local accept = false
			local f = fixture({ timer_stop = function() if accept then return true end return answer() end })
			f.run()
			f.finish(0)
			helpers.assert_eq(f.owner.has_pending(), true)
			helpers.assert_eq(#f.closes, 0)
			accept = true
			f.tick()
			helpers.assert_eq(f.owner.has_pending(), false)
			helpers.assert_eq(f.stops, 2)
		end
		local f = fixture({ close = function() return false end })
		f.run()
		f.finish(0)
		f.tick()
		helpers.assert_eq({ f.stops, #f.closes }, { 1, 2 }, "an acknowledged stop is not repeated")
	end)
end)

helpers.describe("native worker timer close (engine-native-worker)", function()
	helpers.it("submits one close at a time", function()
		local f = fixture({ close = function() return nil end })
		f.run()
		f.finish(0)
		f.tick()
		f.notify()
		helpers.assert_eq(#f.closes, 1)
	end)

	helpers.it("admits a close answering zero, true or nothing", function()
		for _, answer in ipairs({ function() return 0 end, function() return true end, function() return nil end }) do
			local f = fixture({ close = function(_, callback) callback(); return answer() end })
			f.run()
			f.finish(0)
			helpers.assert_eq(f.owner.has_pending(), false)
			helpers.assert_eq(#f.closes, 1)
		end
	end)

	helpers.it("never lets a refused close attempt's callback serve a newer one", function()
		local f = fixture({ close = function(f) return #f.closes > 1 end })
		f.run()
		f.finish(0)
		f.tick()
		helpers.assert_eq(#f.closes, 2)
		f.closes[1]()
		helpers.assert_eq(f.owner.has_pending(), true)
		f.closes[2]()
		helpers.assert_eq(f.owner.has_pending(), false)
	end)

	helpers.it("retries a close that raises without a reason or answers another receipt", function()
		for _, answer in ipairs({ function() error() end, function() return 1 end, function() return "ok" end,
				function() return 0, "late" end }) do
			local f = fixture({ close = function(_, callback) callback(); return answer() end })
			f.run()
			f.finish(0)
			helpers.assert_eq(f.owner.has_pending(), true)
			f.tick()
			helpers.assert_eq(#f.closes, 2)
		end
	end)
end)
