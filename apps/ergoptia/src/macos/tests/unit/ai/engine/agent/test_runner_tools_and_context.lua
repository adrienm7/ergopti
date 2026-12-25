--- tests/unit/ai/engine/agent/test_runner_tools_and_context.lua

--- ==============================================================================
--- MODULE: AI Agent Shortcuts List and Prompt Context
--- DESCRIPTION:
--- The user's Shortcuts are listed once for all callers, kept for ten minutes
--- and survive a failed listing; the System 2 prompt names the moment, time
--- zone, application, window and tools of the request.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local Agent = require("ai.engine.agent.agent")

local CONFIG = World.CONFIG

--- Holds the native Shortcuts listing and the wall clock.
--- @param scenario function Receives (runner, port, world).
local function with_listing(scenario)
	Fixture.with_world(nil, function(world, runner)
		local port = { requests = {}, time = 1000 }
		package.loaded["ai.engine.agent.connectors"].list_tools = Fixture.recorder(port.requests, true)
		require("core.events.timer_scheduler").now = function() return port.time end
		--- Settles the latest listing.
		function port.answer(names) port.requests[#port.requests][2](names) end
		--- Asks for the tools and records what the caller receives.
		function port.ask(force)
			local got = {}
			runner.refresh_tools(force, Fixture.recorder(got))
			return got
		end
		scenario(runner, port, world)
	end)
end

helpers.describe("AI agent Shortcuts list", function()
	helpers.it("lists once, bounded by max_tools, and serves every caller waiting meanwhile", function()
		with_listing(function(runner, port)
			local first = port.ask()
			runner.refresh_tools(false, nil)
			local second = port.ask(true)
			helpers.assert_eq(#port.requests, 1, "one listing while one is pending")
			helpers.assert_eq(port.requests[1][1], CONFIG.max_tools)
			helpers.assert_eq(#first + #second, 0, "nobody is served before the list")
			local names = { "Mode focus" }
			port.answer(names)
			helpers.assert_eq(first[1][1], names)
			helpers.assert_eq(second[1][1], names)
			helpers.assert_eq(#first, 1)
			helpers.assert_eq(#second, 1)
		end)
	end)

	helpers.it("reuses the list for ten minutes, then reads it again", function()
		with_listing(function(runner, port)
			helpers.assert_eq(runner.TOOLS_MAX_AGE_SEC, 600)
			port.ask()
			port.answer({ "A" })
			port.time = 1599
			helpers.assert_eq(port.ask()[1][1][1], "A", "served at once")
			runner.refresh_tools(false, nil)
			helpers.assert_eq(#port.requests, 1)
			port.time = 1600
			local late = port.ask()
			helpers.assert_eq(#port.requests, 2, "ten minutes old is stale")
			helpers.assert_eq(#late, 0)
			port.answer({ "B" })
			helpers.assert_eq(late[1][1][1], "B")
		end)
	end)

	helpers.it("reads a fresh list again only when forced with true", function()
		with_listing(function(_, port)
			port.ask()
			port.answer({ "A" })
			port.ask("yes")
			helpers.assert_eq(#port.requests, 1)
			port.ask(true)
			helpers.assert_eq(#port.requests, 2)
		end)
	end)
end)

helpers.describe("AI agent Shortcuts list failures and reset", function()
	helpers.it("keeps the previous list, or none, when the listing fails", function()
		with_listing(function(_, port, world)
			local first = port.ask()
			port.answer(nil)
			helpers.assert_eq(#first[1][1], 0, "no tool before a first successful listing")
			helpers.assert_true(Fixture.line(world, "warn", "keeping 0 tool(s)") ~= nil)
			port.ask()
			helpers.assert_eq(#port.requests, 1, "a failed listing is not retried at once")

			port.ask(true)
			port.answer({ "A", "B" })
			port.time = 2000
			local kept = port.ask()
			port.answer(nil)
			helpers.assert_eq(table.concat(kept[1][1], ","), "A,B")
			helpers.assert_true(Fixture.line(world, "warn", "keeping 2 tool(s)") ~= nil)
			port.time = 2599
			port.ask()
			helpers.assert_eq(#port.requests, 3, "the failure restarts the ten minutes")
		end)
	end)

	helpers.it("serves the remaining callers when one of them raises", function()
		with_listing(function(runner, port, world)
			runner.refresh_tools(false, function() error("consumer broke") end)
			local second = port.ask()
			port.answer({ "A" })
			helpers.assert_eq(#second, 1)
			helpers.assert_true(Fixture.line(world, "error", "consumer broke") ~= nil)
			port.ask(true)
			helpers.assert_eq(#port.requests, 2, "the listing is over: a new one starts")
		end)
	end)

	helpers.it("forgets the list and its pending callers on reset", function()
		with_listing(function(runner, port)
			port.ask()
			runner.reset()
			port.ask()
			helpers.assert_eq(#port.requests, 2, "the pending listing is not joined")
			port.answer({ "A" })
			runner.reset()
			port.ask()
			helpers.assert_eq(#port.requests, 3, "nor is the previous list served")
		end)
	end)
end)

--- Runs the selection and returns the System 2 prompt it sends.
--- @param setup function Receives (world, runner) before the action.
--- @param expected table Overrides of the expected context.
local function prompt_is(setup, expected)
	Fixture.with_world(nil, function(world, runner)
		setup(world, runner)
		local request = Fixture.select(world, runner)
		local ctx = {
			source = "selection", app = "Notes", window = "Réunion devis",
			now = os.date("%Y-%m-%dT%H:%M", World.NOW), weekday = "Tuesday", timezone = "Europe/Paris",
			language = "fr", tools = { "Mode focus" },
		}
		for key, value in pairs(expected) do ctx[key] = value end
		helpers.assert_eq(request.payload.system, Agent.system2_prompt(CONFIG, ctx))
		helpers.assert_eq(request.payload.text, Agent.system2_user_text(CONFIG, World.SELECTION))
		helpers.assert_eq(request.payload.max_tokens, CONFIG.system2.max_tokens)
		helpers.assert_eq(request.backend.provider, "cerebras")
	end)
end

helpers.describe("AI agent prompt context", function()
	helpers.it("names the moment, time zone, application, window and tools", function()
		prompt_is(function() end, {})
	end)

	helpers.it("names each day of the week from the injected clock", function()
		local names = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
		for offset, name in ipairs(names) do
			-- 27 September 2026 is a Sunday
			local now = os.time({ year = 2026, month = 9, day = 26 + offset, hour = 12 })
			prompt_is(function(_, runner) runner.set_clock(function() return now end) end,
				{ now = os.date("%Y-%m-%dT%H:%M", now), weekday = name })
		end
	end)

	helpers.it("falls back to the numeric offset when the system names no time zone", function()
		prompt_is(function()
			require("platform.system.info").time_zone = function() return nil end
		end, { timezone = os.date("%z", World.NOW) })
	end)

	helpers.it("leaves an unknown application and window empty", function()
		prompt_is(function()
			require("platform.focus.window_info").getFocused = function() return {} end
		end, { app = "", window = "" })
	end)

	helpers.it("reads the machine clock again once the injected one is removed, and refuses a non-function", function()
		Fixture.with_world(nil, function(world, runner)
			helpers.assert_eq(pcall(runner.set_clock, 12), false)
			runner.set_clock(nil)
			local before = os.time()
			local request = Fixture.select(world, runner)
			local after = os.time()
			local prompt = request.payload.system
			helpers.assert_true(prompt:find(os.date("%Y-%m-%dT%H:%M", before), 1, true) ~= nil
				or prompt:find(os.date("%Y-%m-%dT%H:%M", after), 1, true) ~= nil, "the current time")
		end)
	end)
end)
