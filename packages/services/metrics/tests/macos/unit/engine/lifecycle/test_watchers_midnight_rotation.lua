--- tests/unit/metrics/engine/lifecycle/test_watchers_midnight_rotation.lua

--- ==============================================================================
--- MODULE: What Midnight Does To The Statistics (macOS)
--- DESCRIPTION:
--- At midnight the day that ends is archived and the next one starts empty. A
--- step that fails must leave the day open for the next second, or its last
--- hours are lost, and the log must say once what it waits for.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

local TRACKER = "metrics.engine.context_tracker"
local TODAY = os.date("%Y-%m-%d")

--- Runs a scenario whose calendar day is `w.day`; `w.steps` lists what was asked, in order.
local function at_midnight(body)
	world.run(function(watchers, w, state)
		local real = os.date
		w.day, w.steps = "2099-01-02", {}
		os.date = function(format, ...) return format == "%Y-%m-%d" and w.day or real(format, ...) end
		local journal, tracker = package.loaded["metrics.engine.journal.log_manager"], package.loaded[TRACKER]
		tracker.split_active_app_at_midnight = function(day) w.steps[#w.steps + 1] = "split " .. day end
		journal.flush_buffer = function() w.steps[#w.steps + 1] = "flush" end
		journal.day_rollover = function()
			w.steps[#w.steps + 1] = "rollover"
			return w.rollover == nil, w.rollover
		end
		state.today_idx, state.ngram_context = { typed = 1 }, { word = "x" }
		local ok, failure = pcall(body, watchers, w, state)
		os.date = real
		if not ok then error(failure, 0) end
	end)
end

--- Counts the lines that start with a text.
local function count(w, start)
	local found = 0
	for _, line in ipairs(w.lines) do if line:sub(1, #start) == start then found = found + 1 end end
	return found
end

helpers.describe("the rotation at midnight", function()
	helpers.it("closes the interval, the typed row and the day in that order, then starts empty", function()
		at_midnight(function(watchers, w, state)
			watchers.perform_maintenance()
			helpers.assert_eq(w.steps, { "split " .. TODAY, "flush", "rollover" })
			helpers.assert_eq({ state.today_idx, state.ngram_context }, { {} })
			helpers.assert_eq(w.lines[#w.lines], "success: Midnight rotation complete — now tracking 2099-01-02.")
			watchers.perform_maintenance()
			helpers.assert_eq(#w.steps, 3, "the new day is not rotated again")
		end)
	end)

	helpers.it("announces itself and its wait once a day, however long it waits", function()
		at_midnight(function(watchers, w, state)
			for _, day in ipairs({ "2099-01-02", "2099-01-03" }) do
				w.day, w.lines, w.rollover, state.today_idx = day, {}, "recovery", { typed = 1 }
				for _ = 1, 3 do watchers.perform_maintenance() end
				helpers.assert_eq(count(w, "start: Midnight rotation: archiving "), 1, day)
				helpers.assert_eq(count(w, "info: Midnight rotation waits for the aggregate cache recovery"), 1, day)
				helpers.assert_eq(count(w, "warn: "), 0, day)
				helpers.assert_eq(state.today_idx, { typed = 1 }, "nothing is reset yet")
				w.rollover = nil
				watchers.perform_maintenance()
				helpers.assert_eq(count(w, "success: Midnight rotation complete"), 1, day)
			end
		end)
	end)

	helpers.it("keeps the day open and names the cause when the interval cannot be split", function()
		for expected, break_it in pairs({
			["context tracker unavailable: "] = function()
				package.loaded[TRACKER] = nil
				package.preload[TRACKER] = function() error("cannot load") end
			end,
			["context tracker has no split boundary."] = function() package.loaded[TRACKER] = {} end,
			["interval store broke"] = function()
				package.loaded[TRACKER].split_active_app_at_midnight = function() error("interval store broke", 0) end
			end,
		}) do
			at_midnight(function(watchers, w)
				break_it()
				local ok, failure = pcall(watchers.perform_maintenance)
				package.preload[TRACKER] = nil
				helpers.assert_eq({ ok, failure }, { true }, expected)
				helpers.assert_eq(w.steps, {}, expected)
				helpers.assert_true(w.logged("error: Midnight app-interval split failed: " .. expected),
					table.concat(w.lines, "\n"))
			end)
		end
	end)
end)

helpers.describe("the sensors of the maintenance tick", function()
	--- Counts the ticks of both paced watchers.
	local function counted(w)
		w.ticks = { topology = 0, network = 0 }
		for name in pairs(w.ticks) do
			package.loaded["metrics.adapters." .. name .. "_watcher"].tick = function() w.ticks[name] = w.ticks[name] + 1 end
		end
	end

	helpers.it("record only while the hardware watchers run, and report nothing when all is well", function()
		world.run(function(watchers, w)
			counted(w)
			watchers.perform_maintenance()
			helpers.assert_eq(w.ticks, { topology = 0, network = 0 })
			watchers.init_hardware_watchers()
			watchers.perform_maintenance()
			helpers.assert_eq(w.ticks, { topology = 1, network = 1 })
			helpers.assert_eq(count(w, "error: "), 0)
		end)
	end)

	helpers.it("name the connectivity check that raised", function()
		world.run(function(watchers, w)
			watchers.init_hardware_watchers()
			package.loaded["metrics.adapters.network_watcher"].tick = function() error("route table broke", 0) end
			watchers.perform_maintenance()
			helpers.assert_true(w.logged("error: Connectivity tick failed: route table broke"))
		end)
	end)
end)
