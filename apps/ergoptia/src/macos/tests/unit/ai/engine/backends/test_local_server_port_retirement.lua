--- tests/unit/ai/engine/backends/test_local_server_port_retirement.lua

--- ==============================================================================
--- MODULE: Local Server Port Scan Retirement (macOS)
--- DESCRIPTION:
--- A command past its deadline may refuse to end. It is asked again by the next
--- scan, blocks it until its process is really gone, and is left alone as soon
--- as it says so; a deadline that could not be armed leaves no timer behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local PORTS = "ai.engine.local_servers.ports"

--- One catalogue server, as the detection hands it to the scan.
local ENTRIES = helpers.with_fresh_modules({ "ai.engine.local_servers.local_servers" }, function()
	local Servers = require("ai.engine.local_servers.local_servers")
	local id = Servers.ORDER[1]
	return { { id = id, descriptor = Servers.DISCOVERY[id], base_url = Servers.SERVERS[id].base_url } }
end)

--- Runs a scenario over a fresh scanner whose commands the test ends itself.
--- @param scenario function Receives (world); world.scan() starts a sweep.
local function with_scanner(scenario)
	helpers.with_fresh_modules({ PORTS, "core.events.timer_scheduler", "core.logger.engine.logger" }, function()
		local world = { runs = {}, timers = {}, results = 0 }
		local logger
		logger, world.logs = LogFixture.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(_, fn)
				local timer = { fn = fn }
				world.timers[#world.timers + 1] = timer
				if world.no_timer then return nil, true end
				return timer, not world.refuse_timer
			end,
			cancel = function(timer) if timer then timer.cancelled = true end return true end,
		}
		local Scanner = require(PORTS)
		Scanner._home = function() return "/Users/u" end
		Scanner._read_file = function() return nil end
		Scanner._run = function(executable, args, on_done)
			local run = { executable = executable, args = args, on_done = on_done, asked = 0 }
			world.runs[#world.runs + 1] = run
			return true, { isSettled = function() return run.settled == true end,
				terminate = function() run.asked = run.asked + 1; run.settled = world.obeys end }
		end
		function world.scan() Scanner.scan(ENTRIES, function() world.results = world.results + 1 end) end
		scenario(world)
	end)
end

helpers.describe("Local server port command past its deadline", function()
	helpers.it("frees the next scan once it obeys", function()
		with_scanner(function(world)
			world.obeys = true
			world.scan()
			world.timers[1].fn()
			world.runs[2].on_done(1, "")
			helpers.assert_eq(world.results, 1)
			world.scan()
			helpers.assert_eq({ #world.runs, world.runs[1].asked }, { 3, 1 })
		end)
	end)

	helpers.it("frees the next scan by ending, or by saying it has ended, unasked again", function()
		for _, finish in ipairs({
			function(run) run.on_done(0, "") end,
			function(run) run.settled = true end,
		}) do
			with_scanner(function(world)
				world.scan()
				world.timers[1].fn()
				local before, asked = #world.runs, world.runs[1].asked
				helpers.assert_true(asked >= 1)
				finish(world.runs[1])
				world.scan()
				helpers.assert_eq({ #world.runs, world.runs[1].asked }, { before + 1, asked })
			end)
		end
	end)

	helpers.it("frees the very scan that asks it again when it obeys at last", function()
		with_scanner(function(world)
			world.scan()
			world.timers[1].fn()
			local before, asked = #world.runs, world.runs[1].asked
			world.obeys = true
			world.scan()
			helpers.assert_eq({ #world.runs, world.runs[1].asked }, { before + 1, asked + 1 })
			helpers.assert_eq(world.runs[before + 1].args, world.runs[1].args, "that scan skips no listing")
		end)
	end)
end)

helpers.describe("Local server port deadline", function()
	helpers.it("leaves no timer behind when it could not be armed", function()
		with_scanner(function(world)
			world.refuse_timer = true
			world.scan()
			helpers.assert_eq(world.timers[1].cancelled, true)
		end)
	end)

	helpers.it("ends the command when no timer came back", function()
		with_scanner(function(world)
			world.no_timer = true
			world.scan()
			helpers.assert_true(world.runs[1].asked >= 1)
		end)
	end)

	helpers.it("logs each failed listing by its command", function()
		with_scanner(function(world)
			world.scan()
			world.runs[1].on_done(2, "")
			world.runs[2].on_done(3, "")
			local line = LogFixture.find(world.logs, "warn", "lsof failed (exit 3)")
			helpers.assert_eq(line and line.tag, "ai.engine.local_servers.ports_core")
		end)
		with_scanner(function(world)
			world.scan()
			world.runs[1].on_done(2, "")
			world.runs[2].on_done(0, "p77\nn127.0.0.1:8181\n")
			world.runs[3].on_done(4, "")
			helpers.assert_not_nil(LogFixture.find(world.logs, "warn", "ps failed (exit 4)"))
		end)
	end)
end)
