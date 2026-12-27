--- tests/unit/keyboard/engine/lease/test_memory_snapshot_boundaries.lua

--- ==============================================================================
--- MODULE: Memory Reading At A Lease Failure, At Its Limits
--- DESCRIPTION:
--- A lease failure reads the free memory at most once a minute and always says
--- what became of the reading: skipped, read, unreadable or not started.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "keyboard.adapters.karabiner.lease_memory_snapshot"
local MODULES = { "core.logger.engine.logger", "core.process.adapters.shell_runner", "core.events.timer_scheduler", MODULE }
local STARTED = "start: Reading the free memory for a Karabiner lease failure (pong)…"

--- Loads the module over a scripted clock, runner and logger.
--- @param scenario function fn(Snapshot, world).
local function with_snapshot(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { now_ns = 0, tasks = {}, lines = {}, started = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "warn", "debug" }) do
			logger[level] = function(name, format, ...)
				helpers.assert_eq(name, "lease_memory")
				world.lines[#world.lines + 1] = level .. ": " .. format:format(...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return world.now_ns end }
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(_, _, on_done)
				world.tasks[#world.tasks + 1] = on_done
				return { start = function() return world.started end }
			end,
		}
		package.loaded[MODULE] = nil
		scenario(require(MODULE), world)
	end)
end





-- =========================
-- =========================
-- ======= 1/ Window =======
-- =========================
-- =========================

helpers.describe("lease memory snapshot: one reading a minute", function()
	helpers.it("skips a failure just inside the minute and reads one at its end", function()
		with_snapshot(function(Snapshot, world)
			world.now_ns = 5
			helpers.assert_eq(Snapshot.note_failure("pong"), true)
			world.now_ns = 5 + 60 * 1000000000 - 1
			helpers.assert_eq(Snapshot.note_failure("ready"), false)
			helpers.assert_eq(world.lines, {
				STARTED,
				"debug: Memory reading for a lease failure (ready) skipped: one ran less than 60 s ago.",
			})
			world.now_ns = 5 + 60 * 1000000000
			helpers.assert_eq(Snapshot.note_failure("mode"), true)
			helpers.assert_eq(#world.tasks, 2)
		end)
	end)

	helpers.it("reads again at once after a reset", function()
		with_snapshot(function(Snapshot, world)
			Snapshot.note_failure("pong")
			Snapshot.reset()
			helpers.assert_eq(Snapshot.note_failure("pong"), true)
			helpers.assert_eq(#world.tasks, 2)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Outcome =======
-- ==========================
-- ==========================

helpers.describe("lease memory snapshot: what became of a reading", function()
	helpers.it("gives the percentage only when the tool succeeded and printed one", function()
		for _, case in ipairs({
			{ 0, "The System-wide memory Free percentage:\t7%", "success: Memory free when the Karabiner lease failed (pong): 7%." },
			{ 1, "free percentage: 7%", "warn: The free memory at a Karabiner lease failure (pong) could not be read: exit 1." },
			{ 0, "free pages: 7", "warn: The free memory at a Karabiner lease failure (pong) could not be read: exit 0." },
			{ 0, nil, "warn: The free memory at a Karabiner lease failure (pong) could not be read: exit 0." },
		}) do
			with_snapshot(function(Snapshot, world)
				Snapshot.note_failure("pong")
				world.tasks[1](case[1], case[2])
				helpers.assert_eq(world.lines, { STARTED, case[3] })
			end)
		end
	end)

	helpers.it("says that the tool did not start", function()
		with_snapshot(function(Snapshot, world)
			world.started = false
			helpers.assert_eq(Snapshot.note_failure("pong"), false)
			helpers.assert_eq(world.lines, { STARTED,
				"warn: The free memory at a Karabiner lease failure (pong) could not be read: the tool did not start." })
		end)
	end)

	helpers.it("parses nothing from an absent output", function()
		with_snapshot(function(Snapshot)
			helpers.assert_eq(table.pack(Snapshot.parse_free_percent(nil)), { nil, n = 1 })
			helpers.assert_eq(Snapshot.parse_free_percent(false), nil)
			helpers.assert_eq(Snapshot.parse_free_percent("free percentage: 100%"), 100)
		end)
	end)
end)
