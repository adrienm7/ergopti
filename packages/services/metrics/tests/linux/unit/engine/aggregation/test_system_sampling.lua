--- tests/unit/metrics/engine/aggregation/test_system_sampling.lua

--- ==============================================================================
--- MODULE: Which Time Belongs To Which Day And State
--- DESCRIPTION:
--- The clocks of a laptop stop, jump and come back. These cases fix what one
--- sampling interval credits, what it refuses, when the next one starts, and
--- what the log says when a clock cannot be believed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Machine = require("tests.support.metrics.system_machine")

local STEP = 30000
local DAY_MS = 24 * 3600 * 1000

--- The transitions of one action since the last call.
local function taken(metrics, action)
	local found = {}
	for _, event in ipairs(metrics.take_events()) do
		if event.action == action then found[#found + 1] = event.metadata or {} end
	end
	return found
end

helpers.describe("system sampling: the interval", function()
	helpers.it("system-interval: a sample asked too early answers the day as it stands", function()
		Machine.with(function(metrics, machine)
			machine.answer("battery", "50")
			local day = metrics.sample()
			machine.run(STEP - 1)
			helpers.assert_eq(metrics.sample(), day)
			helpers.assert_eq(day.battery_count, 1)
			machine.run(1)
			helpers.assert_eq(metrics.sample().battery_count, 2)
		end)
	end)

	helpers.it("system-interval: readings taken at one same instant are both counted", function()
		Machine.with(function(metrics)
			metrics.sample({ battery = 50 })
			helpers.assert_eq(metrics.sample({ battery = 60 }).battery_count, 2)
		end)
	end)

	helpers.it("system-interval: the tick starts one reading per interval, at once after a suspension", function()
		Machine.with(function(metrics, machine)
			local function started()
				metrics.tick(function() return true end)
				local count = #machine.pending
				machine.finish()
				return count
			end
			helpers.assert_eq(started(), 1)
			helpers.assert_eq(machine.deadline, STEP / 2, "a hung program costs one reading, not the next")
			helpers.assert_eq(started(), 0, "the same instant")
			machine.run(1)
			helpers.assert_eq(started(), 0)
			machine.suspend(STEP)
			helpers.assert_eq(started(), 1)
		end)
	end)

	helpers.it("system-interval: load waits for its own interval, long after boot too", function()
		Machine.with(function(metrics, machine)
			local meminfo = os.tmpname()
			local handle = assert(io.open(meminfo, "wb"))
			assert(handle:write("MemTotal: 8000 kB\nMemAvailable: 2000 kB\n"))
			assert(handle:close())
			local ok, reason = pcall(function()
				metrics._set_proc_paths("/nonexistent/stat", meminfo)
				metrics.sample()
				helpers.assert_eq(#taken(metrics, "system_load"), 1)
				machine.run(STEP)
				metrics.sample()
				helpers.assert_eq(#taken(metrics, "system_load"), 0)
			end)
			os.remove(meminfo)
			assert(ok, reason)
		end)
	end)
end)

helpers.describe("system sampling: suspension", function()
	helpers.it("system-sleep: the whole suspension counts, from more than three intervals", function()
		for _, case in ipairs({ { 0, 8 * STEP, 8 * STEP }, { 500, 8 * STEP, 8 * STEP }, { 0, 3 * STEP, 0 },
			{ 0, 3 * STEP + 1, 3 * STEP + 1 } }) do
			Machine.with(function(metrics, machine)
				metrics.sample()
				machine.run(case[1])
				machine.suspend(case[2])
				helpers.assert_eq(metrics.sample().sleep_ms, case[3], case[1] .. " then " .. case[2])
			end)
		end
	end)

	helpers.it("system-sleep: the log says once that suspensions may be missed, and only then", function()
		Machine.with(function(metrics, machine, lines)
			machine.boot = nil
			metrics.sample()
			machine.run(STEP)
			metrics.sample()
			helpers.assert_eq(Machine.times(lines, "warn", "Suspend-aware clock unavailable"), 1)
			World.assert_tag(lines, Machine.MODULE)
		end)
		Machine.with(function(metrics, _, lines)
			metrics.sample()
			helpers.assert_eq(Machine.times(lines, "warn", "Suspend-aware clock unavailable"), 0)
		end)
	end)

	helpers.it("system-sleep: a clock that refuses or runs backwards defers the sample and says so", function()
		for label, case in pairs({
			["the clock refuses"] = { "Suspend-aware clock refused", function(machine) machine.boot = nil end },
			["both run backwards"] = { "moved backwards", function(machine) machine.run(-1) end },
			["only the suspend-aware clock does"] = { "moved backwards", function(machine) machine.boot = machine.boot - 1 end },
			["only the active clock does"] = { "moved backwards", function(machine)
				machine.run(STEP)
				machine.active = machine.active - STEP - 1
			end },
			["the only clock does"] = { "moved backwards", function(machine) machine.active = machine.active - 1 end, true },
		}) do
			Machine.with(function(metrics, machine, lines)
				if case[3] then machine.boot = nil end
				metrics.sample({ battery = 50 })
				case[2](machine)
				helpers.assert_nil(metrics.sample({ battery = 50 }), label)
				helpers.assert_eq(metrics.current().battery_count, 1, label)
				helpers.assert_eq(Machine.times(lines, "error", case[1]), 1, label)
			end)
		end
	end)
end)

helpers.describe("system sampling: midnight", function()
	--- Moves the machine to a time of the starting day and locks it.
	local function locked_at(machine, hour, min, sec)
		machine.wall = os.time({ year = 2026, month = 8, day = 6, hour = hour, min = min, sec = sec }) * 1000
		machine.answer("loginctl", "yes")
	end

	helpers.it("system-midnight: each day gets its own side of the interval", function()
		Machine.with(function(metrics, machine)
			locked_at(machine, 23, 59, 50)
			metrics.sample()
			machine.run(STEP)
			metrics.sample()
			local days = metrics.snapshot().values
			helpers.assert_eq(days["2026-08-06"].locked_ms, 10000)
			helpers.assert_eq(days["2026-08-07"].locked_ms, 20000)
		end)
	end)

	helpers.it("system-midnight: a clock set forward invents no day in between", function()
		Machine.with(function(metrics, machine)
			metrics.sample()
			machine.run(STEP)
			machine.wall = machine.wall + 3 * DAY_MS
			metrics.sample()
			helpers.assert_eq(machine.dates(metrics), { "2026-08-06", "2026-08-09" })
		end)
	end)

	helpers.it("system-midnight: nothing is credited until every day of the interval can be read", function()
		Machine.with(function(metrics, machine)
			local refused = true
			metrics.bind("database", "device", function(date) return nil, not (refused and date == "2026-08-07") end)
			machine.answer("loginctl", "yes")
			metrics.sample()
			machine.run(2 * DAY_MS)
			helpers.assert_nil(metrics.sample())
			helpers.assert_eq(metrics.snapshot().values["2026-08-06"].locked_ms, 0)
			refused = false
			metrics.sample()
			local days = metrics.snapshot().values
			helpers.assert_eq({ days["2026-08-06"].locked_ms, days["2026-08-07"].locked_ms, days["2026-08-08"].locked_ms },
				{ DAY_MS / 2, DAY_MS, DAY_MS / 2 })
		end)
	end)
end)

helpers.describe("system sampling: the transitions", function()
	helpers.it("system-lock: a lock whose start was not seen borrows no earlier one", function()
		Machine.with(function(metrics, machine)
			for _, answer in ipairs({ "no", "yes", "no", "", "yes", "no" }) do
				machine.answer("loginctl", answer)
				metrics.sample()
				machine.run(STEP)
			end
			helpers.assert_eq(taken(metrics, "passive_period"), { { kind = "lock", duration_ms = STEP } })
			helpers.assert_eq(metrics.current().passive_count, 1)
		end)
	end)
end)

helpers.describe("system sampling: a failed reading", function()
	helpers.it("system-failure: is raised once, word for word, and the next tick reads again", function()
		Machine.with(function(metrics, machine)
			metrics.bind_event_capture(function() error("policy refused", 0) end)
			local function tick() metrics.tick(function() return true end) end
			tick()
			machine.finish()
			helpers.assert_eq(Machine.refusal(tick), "policy refused")
			machine.run(STEP)
			tick()
			helpers.assert_eq(#machine.pending, 1)
		end)
	end)

	helpers.it("system-failure: a program that cannot start is named in the log", function()
		Machine.with(function(metrics, machine, lines)
			machine.refusal = "no process left"
			metrics.tick(function() return true end)
			helpers.assert_contains(World.said(lines, "warn"), "could not start: no process left")
		end)
	end)

	helpers.it("system-failure: a tick without its admission starts nothing", function()
		Machine.with(function(metrics, machine)
			helpers.assert_contains(Machine.refusal(function() metrics.tick() end), "needs its admission")
			helpers.assert_eq(#machine.pending, 0)
		end)
	end)
end)
