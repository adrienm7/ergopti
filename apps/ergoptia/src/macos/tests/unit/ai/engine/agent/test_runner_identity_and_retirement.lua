--- tests/unit/ai/engine/agent/test_runner_identity_and_retirement.lua

--- ==============================================================================
--- MODULE: AI Agent Identity and Retirement
--- DESCRIPTION:
--- What the agent is called in the logs and on the tooltip surface, the modes it
--- publishes, and the guarantee that no retiring event ever hands an earlier
--- run its authority back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder

--- Holds the Shortcuts listing.
--- @return table listings One table.pack of the arguments per listing.
local function hold_listing()
	local listings = {}
	package.loaded["ai.engine.agent.connectors"].list_tools = record(listings, true)
	return listings
end

helpers.describe("AI agent identity", function()
	helpers.it("publishes the three modes under their setting values", function()
		Fixture.with_world(nil, function(_, runner)
			helpers.assert_eq(runner.MODE_OFF, "off")
			helpers.assert_eq(runner.MODE_ACTION, "action")
			helpers.assert_eq(runner.MODE_AUTO, "auto")
		end)
	end)

	helpers.it("logs under its own component name", function()
		Fixture.with_world(nil, function(_, runner)
			local components = {}
			package.loaded["core.logger.engine.logger"].info = function(component)
				components[#components + 1] = component
			end
			Fixture.hold_transports(runner)
			runner.run_selection()
			helpers.assert_true(#components > 0)
			for _, component in ipairs(components) do helpers.assert_eq(component, "llm.agent_runner") end
		end)
	end)

	helpers.it("opens its tooltip surface as the AI agent", function()
		Fixture.with_world(nil, function(world, runner)
			local opened = {}
			world.engine.open_answer_surface = record(opened, 1)
			Fixture.hold_transports(runner)
			runner.run_selection()
			helpers.assert_eq(opened[1][1], "AI agent")
		end)
	end)

	helpers.it("says which clock it refuses", function()
		Fixture.with_world(nil, function(_, runner)
			local _, err = pcall(runner.set_clock, "noon")
			helpers.assert_true(tostring(err):find("set_clock: a function or nil is required", 1, true) ~= nil,
				tostring(err))
		end)
	end)

	helpers.it("lists the Shortcuts once for runs made in quick succession", function()
		Fixture.with_world(nil, function(world, runner)
			local listings = hold_listing()
			Fixture.hold_transports(runner)
			runner.run_selection()
			listings[1][2]({ "A" })
			runner.run_selection()
			helpers.assert_eq(#listings, 1)
			world.engine.reset()
			Fixture.type_and_pause(world, runner)
			helpers.assert_eq(#listings, 1, "nor for a typing pause")
		end)
	end)

	helpers.it("reports a persister failure only when the persister raised", function()
		Fixture.with_world({ system1 = "cerebras" }, function(world, runner)
			runner.set_mode_persister(function() return false end)
			helpers.assert_eq(runner.toggle_auto(), false)
			helpers.assert_nil(Fixture.line(world, "error", "persister raised"))
		end)
	end)
end)

helpers.describe("AI agent retirement", function()
	--- Leaves two runs waiting for the Shortcuts list, retires them, then lists.
	--- @return number requests System 2 requests sent.
	local function requests_after(retire)
		local requests
		Fixture.with_world(nil, function(world, runner)
			local listings = hold_listing()
			local _, system2 = Fixture.hold_transports(runner)
			runner.run_selection()
			runner.run_selection()
			retire(runner, world)
			listings[#listings][2]({})
			requests = #system2
		end)
		return requests
	end

	helpers.it("never gives an earlier run its authority back", function()
		for label, retire in pairs({
			reset = function(runner) runner.reset() end,
			["mode off"] = function(runner) runner.set_mode("off") end,
			["System 2"] = function(runner) runner.set_system2("cerebras|other") end,
			["AI off"] = function(_, world)
				world.engine.set_llm_enabled(false)
				world.engine.set_llm_enabled(true)
			end,
		}) do
			-- A reset drops the pending listing, so no run is served at all
			helpers.assert_eq(requests_after(retire), 0, label)
		end
	end)

	--- Runs once, retires, runs again and returns the run numbers logged.
	local function run_numbers(retire)
		local numbers = {}
		Fixture.with_world(nil, function(world, runner)
			Fixture.hold_transports(runner)
			runner.run_selection()
			retire(runner)
			runner.run_selection()
			World.settle(world)
			for _, line in ipairs(world.logs) do
				local number = line.text:match("^Agent run (%d+) started")
				if number then numbers[#numbers + 1] = tonumber(number) end
			end
		end)
		return numbers
	end

	helpers.it("numbers the runs forward, one step per retiring event", function()
		local plain = run_numbers(function() end)
		helpers.assert_eq(plain[2], plain[1] + 1)
		local retired = run_numbers(function(runner) runner.set_system2("cerebras|other") end)
		helpers.assert_eq(retired[2], retired[1] + 2)
	end)
end)
