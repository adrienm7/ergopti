--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_commands.lua

--- ==============================================================================
--- MODULE: Field Check Ports Commands (macOS)
--- DESCRIPTION:
--- How diagnostics/adapters/field_check_ports.lua settles and retires a bounded
--- command, and what its key counter answers. Every neighbour is a recording fake.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")
local swapped = require("tests.support.diagnostics.swapped_fields")

local with_ports = Fixture.with_ports





-- ===================================
-- ===================================
-- ======= 1/ Bounded Commands =======
-- ===================================
-- ===================================

--- Runs exec over a scripted handle.
--- @param options table { settled_at_spawn, started, settled_after_start, observed, terminated, sync_observer }.
--- @param body function fn(world, results, handle_state).
local function run_exec(options, body)
	local handle_state = { terminations = 0, observer = nil, done = nil, starts = 0 }
	local fakes = { ["core.process.adapters.shell_runner"] = { spawn = function(executable, args, done, _, environment)
		handle_state.done, handle_state.executable, handle_state.args = done, executable, args
		handle_state.environment = environment
		return {
			isSettled = function()
				if handle_state.starts > 0 then return options.settled_after_start == true end
				return options.settled_at_spawn == true
			end,
			start = function() handle_state.starts = handle_state.starts + 1; return options.started ~= false end,
			onSettled = function(fn)
				handle_state.observer = fn
				if options.sync_observer then fn() end
				if options.observed == "throw" then error("no observer") end
				return options.observed ~= false
			end,
			terminate = function()
				handle_state.terminations = handle_state.terminations + 1
				if options.terminated == "throw" then error("no signal") end
				return options.terminated ~= false
			end,
		}
	end } }
	with_ports(fakes, function(module, world)
		local results = {}
		module.exec("/usr/bin/tool", { "-x" }, 7, function(code, stdout, stderr)
			results[#results + 1] = { code = code, stdout = stdout, stderr = stderr }
		end, { KEY = "value" })
		body(world, results, handle_state)
	end)
end

helpers.describe("field check ports: command settlement", function()
	helpers.it("spawns exactly the given command and arms the given deadline", function()
		run_exec({}, function(world, results, state)
			helpers.assert_eq(state.executable, "/usr/bin/tool")
			helpers.assert_eq(state.args, { "-x" })
			helpers.assert_eq(state.environment, { KEY = "value" })
			helpers.assert_eq(state.starts, 1)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].seconds, 7)
			helpers.assert_eq(#results, 0)
		end)
	end)

	helpers.it("settles once with the child's answer and cancels the deadline", function()
		run_exec({}, function(world, results, state)
			state.done(3, "out", "err")
			state.done(4, "again", "again")
			helpers.assert_eq(results, { { code = 3, stdout = "out", stderr = "err" } })
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(rawequal(world.cancelled[1], world.timers[1]))
			world.timers[1].fire()
			helpers.assert_eq(state.terminations, 0, "a settled command is never retired")
			helpers.assert_nil(state.observer, "nor observed")
		end)
	end)

	helpers.it("hands an empty stderr when the child gives none", function()
		run_exec({}, function(_, results, state)
			state.done(0, "out", nil)
			helpers.assert_eq(results[1].stderr, "")
		end)
	end)

	helpers.it("answers nil for a child that settled at spawn and names the program only", function()
		run_exec({ settled_at_spawn = true }, function(world, results, state)
			helpers.assert_eq(results, { { code = nil, stdout = "", stderr = "" } })
			helpers.assert_eq(world.warnings, { "Could not start tool." })
			helpers.assert_eq(state.starts, 0)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("answers nil at once when a refused start left no child", function()
		run_exec({ started = false, settled_after_start = true }, function(world, results, state)
			helpers.assert_eq(results, { { code = nil, stdout = "", stderr = "" } })
			helpers.assert_eq(world.warnings, { "Could not start tool." })
			helpers.assert_eq(state.terminations, 0)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)

helpers.describe("field check ports: command retirement", function()
	helpers.it("discards the output of a retired child and names the retirement reason", function()
		run_exec({}, function(world, results, state)
			world.timers[1].fire()
			world.timers[1].fire()
			helpers.assert_eq(state.terminations, 1, "a pending retirement is not repeated")
			state.done(0, "late", "")
			helpers.assert_eq(#results, 0, "the late answer of a retired child is ignored")
			state.observer()
			helpers.assert_eq(results, { { code = nil, stdout = "", stderr = "deadline expired" } })
			helpers.assert_eq(world.errors, {})
			helpers.assert_eq(world.cancelled, {}, "a fired deadline is not cancelled")
		end)
	end)

	helpers.it("names a refused start as its reason", function()
		run_exec({ started = false }, function(_, results, state)
			state.observer()
			helpers.assert_eq(results[1].stderr, "start refused")
		end)
	end)

	helpers.it("logs an unobservable and an unterminable child", function()
		for _, mode in ipairs({ false, "throw" }) do
			run_exec({ observed = mode }, function(world, _, state)
				world.timers[1].fire()
				helpers.assert_eq(world.errors, { "Could not observe the child after deadline expired." })
				helpers.assert_eq(state.terminations, 1)
			end)
			run_exec({ terminated = mode }, function(world)
				world.timers[1].fire()
				helpers.assert_eq(world.errors, { "Could not terminate the child after deadline expired." })
			end)
		end
	end)

	helpers.it("does not signal a child whose observer settled inline", function()
		run_exec({ sync_observer = true }, function(world, results, state)
			world.timers[1].fire()
			helpers.assert_eq(state.terminations, 0)
			helpers.assert_eq(results, { { code = nil, stdout = "", stderr = "deadline expired" } })
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Key Counter =======
-- ==============================
-- ==============================

--- Runs the counter over a modelled tap.
--- @param options table { start_result, enabled }.
--- @param drive function|nil fn(handler).
--- @return table counts, table seen
local function count(options, drive)
	local seen = { stops = 0 }
	local counts
	with_ports({ ["diagnostics.adapters.event_provenance"] = {
		STATUS_OWNED = "owned", STATUS_UNREADABLE = "unreadable",
		classify = function(event) return event.metadata, event.status end,
	} }, function(module, world)
		swapped(hs.eventtap, { new = function(types, handler)
			seen.types, seen.handler = types, handler
			return {
				start = function(self) if options.start_result == false then return nil end; return self end,
				isEnabled = function() return options.enabled ~= false end,
				stop = function() seen.stops = seen.stops + 1 end,
			}
		end }, function()
			module.count_keys(9, function(result) counts = result end)
			if drive then drive(seen.handler) end
			seen.seconds = world.timers[1].seconds
			seen.early = counts
			world.timers[1].fire()
		end)
	end)
	return counts, seen
end

helpers.describe("field check ports: key counter", function()
	helpers.it("watches key-downs for the given time, then stops and answers zero counts", function()
		local counts, seen = count({})
		helpers.assert_eq(seen.types, { hs.eventtap.event.types.keyDown })
		helpers.assert_eq(seen.seconds, 9)
		helpers.assert_nil(seen.early)
		helpers.assert_eq(seen.stops, 1)
		helpers.assert_eq(counts, { presses = 0, autorepeats = 0, selftest = 0, selftest_distinct = 0, owned = 0,
			foreign = 0, unreadable = 0, tap_running = true })
	end)

	helpers.it("reports a tap that did not start or is not enabled as not running", function()
		helpers.assert_eq(count({ start_result = false }).tap_running, false)
		helpers.assert_eq(count({ enabled = false }).tap_running, false)
	end)

	helpers.it("counts a press whose repeat flag is unreadable or absent", function()
		local counts = count({}, function(handler)
			handler({ status = "foreign", getProperty = function() error("gone") end })
			handler({ status = "foreign", getProperty = function() return nil end })
		end)
		helpers.assert_eq(counts.presses, 2)
		helpers.assert_eq(counts.autorepeats, 0)
		helpers.assert_eq(counts.foreign, 2)
	end)
end)
