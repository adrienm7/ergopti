--- tests/unit/metrics/ui/wpm/test_menubar_refusals.lua

--- ==============================================================================
--- MODULE: Menu Bar Readout Refusals
--- DESCRIPTION:
--- What the menu bar readout answers and logs when its canon, its timer or its
--- item is refused, and that a callback of an old timer never draws again.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menubar = require("tests.support.metrics.wpm_menubar_fixture")

local START_BANNER = "debug: Starting WPM menubar widget…"
local STARTED, STOPPED = "info: WPM menubar widget started successfully.", "info: WPM menubar widget stopped."
local STOPPING = "debug: Stopping WPM menubar widget…"

--- Runs the readout with every record under its own name formatted.
local function with_records(body)
	with_menubar(function(menubar, state)
		local records = {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "debug", "info", "error" }) do
			logger[level] = function(tag, message, ...)
				if tag == "wpm_menubar" then records[#records + 1] = level .. ": " .. string.format(message, ...) end
			end
		end
		body(menubar, state, records, package.loaded["core.events.timer_scheduler"])
	end)
end

--- The records since the last call, which are then forgotten.
local function taken(records)
	local copy = { table.unpack(records) }
	for index = #records, 1, -1 do records[index] = nil end
	return copy
end

helpers.describe("menu bar readout records", function()
	helpers.it("pairs a start and a stop, and says nothing about a stop with nothing to stop", function()
		with_records(function(menubar, state, records)
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(taken(records), {})
			menubar.start()
			helpers.assert_eq(taken(records), { START_BANNER, "debug: Menubar item created.", STARTED })
			helpers.assert_eq(menubar.start(), true)
			helpers.assert_eq(taken(records), {})
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(taken(records), { STOPPING, STOPPED })
			local cancels = 0
			package.loaded["core.events.timer_scheduler"].cancel = function() cancels = cancels + 1; return true end
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq({ cancels, #records, #state.timers }, { 0, 0, 1 })
		end)
	end)

	helpers.it("says that it hides an idle item, and which colors it uses", function()
		with_records(function(menubar, state, records)
			menubar.start()
			taken(records)
			package.loaded["metrics.engine"].get_live_stats = function() return { wpm = 0 } end
			state.timers[1].run()
			helpers.assert_eq(taken(records), { "debug: Menubar item hidden (idle)." })
			menubar.set_use_source_colors(false)
			helpers.assert_eq(taken(records), { "debug: WPM menubar source colors set to false." })
		end)
	end)

	helpers.it("reports a failing refresh once until the next start", function()
		with_records(function(menubar, state, records)
			menubar.start()
			taken(records)
			package.loaded["metrics.engine"].get_live_stats = function() error("PRIVATE_DETAIL") end
			state.timers[1].run()
			state.timers[1].run()
			local said = taken(records)
			helpers.assert_eq(#said, 1)
			helpers.assert_contains(said[1], "error: WPM menubar update failed")
			helpers.assert_nil(said[1]:find("PRIVATE_DETAIL", 1, true))
		end)
	end)

	helpers.it("refuses a configuration that is not whole", function()
		with_records(function(menubar)
			for _, config in ipairs({ "on", { running = true }, { colors = true } }) do
				local ok, failure = pcall(menubar.apply_configuration, config)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(failure, "invalid WPM scope configuration")
			end
		end)
	end)
end)

helpers.describe("menu bar readout without its canon or tooltip", function()
	helpers.it("does not start without the canon, and reports no failure of its own", function()
		with_records(function(menubar, state, records)
			package.loaded["metrics.ui.wpm.shared"].canon = function() return nil end
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_eq({ menubar.is_running(), #state.items }, { false, 0 })
			for _, record in ipairs(records) do helpers.assert_nil(record:find("error", 1, true), record) end
		end)
	end)

	helpers.it("shows nothing when idle although no tooltip can be asked, on the current clock", function()
		with_records(function(menubar, state)
			local asked_at
			package.loaded["core.ui.ui.tooltip"] = {}
			package.loaded["metrics.engine"].get_live_stats = function() return { wpm = 0 } end
			package.loaded["metrics.ui.wpm.shared"].get_active_source = function(_, _, now) asked_at = now; return "none" end
			hs.timer.absoluteTime = function() return 3 * 1000000000 end
			helpers.assert_eq(menubar.start(), true)
			helpers.assert_eq({ #state.items, asked_at }, { 0, 3.0 })
		end)
	end)
end)

helpers.describe("menu bar readout native refusals", function()
	helpers.it("names why its timer was not armed, and can start again", function()
		for _, case in ipairs({
			{ function() error("no run loop") end, "no run loop" },
			{ function(real, ...) return (real(...)), false end, "false" },
			{ function() return nil, true end, "true" },
		}) do
			with_records(function(menubar, _, records, scheduler)
				local real = scheduler.every
				scheduler.every = function(...) return case[1](real, ...) end
				helpers.assert_eq(menubar.start(), false)
				helpers.assert_eq(#records, 2, table.concat(records, " | "))
				helpers.assert_contains(records[2], "error: WPM menubar timer acquisition failed: ")
				helpers.assert_contains(records[2], case[2])
				scheduler.every = real
				helpers.assert_eq(menubar.start(), true)
				helpers.assert_eq(records[#records], STARTED)
			end)
		end
	end)

	helpers.it("draws nothing for the callback of a timer that is no longer its own", function()
		with_records(function(menubar, state, _, scheduler)
			local real = scheduler.every
			scheduler.every = function(...) return (real(...)), false end
			menubar.start()
			scheduler.every = real
			local asked = 0
			package.loaded["metrics.engine"].get_live_stats = function() asked = asked + 1; return { wpm = 1 } end
			menubar.start()
			asked = 0
			state.timers[1].run()
			helpers.assert_eq(asked, 0, "the timer of the start that failed")
			for _ = 1, 3 do menubar.stop() end
			menubar.start()
			asked = 0
			state.timers[1].run()
			state.timers[2].run()
			helpers.assert_eq(asked, 0)
			state.timers[3].run()
			helpers.assert_eq(asked, 1)
		end)
	end)
end)

helpers.describe("menu bar readout refused cleanup", function()
	helpers.it("keeps and reports a timer it could not cancel, before any new start", function()
		with_records(function(menubar, _, records, scheduler)
			menubar.start()
			local cancel = scheduler.cancel
			scheduler.cancel = function() return false end
			taken(records)
			local held = "error: WPM menubar timer cleanup failed; exact handle retained: false."
			helpers.assert_eq(menubar.apply_configuration({ running = false, colors = true }), false)
			helpers.assert_eq(taken(records), { "debug: WPM menubar source colors set to true.", held, STOPPING,
				"error: WPM menubar stop incomplete: timer cleanup remains pending." })
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_eq(taken(records), { START_BANNER, held,
				"error: WPM menubar start refused: prior timer cleanup remains pending." })
			scheduler.cancel = cancel
			helpers.assert_eq(menubar.start(), true)
		end)
	end)

	helpers.it("keeps and reports an item it could not delete", function()
		with_records(function(menubar, state, records)
			menubar.start()
			taken(records)
			state.delete_failure = true
			helpers.assert_eq(menubar.stop(), false)
			helpers.assert_eq(taken(records), { "error: WPM menubar item cleanup failed; exact item retained." })
			state.delete_failure = false
			helpers.assert_eq(menubar.stop(), true)
			state.on_new = function() menubar.stop(); state.delete_failure = true end
			taken(records)
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_contains(table.concat(records, "\n"), "error: Retired WPM menubar item cleanup failed")
		end)
	end)

	helpers.it("forgets the restore it owed once it runs", function()
		with_records(function(menubar)
			menubar.start()
			helpers.assert_eq(menubar.resume_after_pause(), true)
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(menubar.is_running(), false)
		end)
	end)
end)
