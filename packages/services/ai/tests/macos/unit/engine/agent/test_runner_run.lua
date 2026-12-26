--- tests/unit/ai/engine/agent/test_runner_run.lua

--- ==============================================================================
--- MODULE: AI Agent Run Authority and Failures
--- DESCRIPTION:
--- One System 2 run from its request to its answer: when a late answer or
--- failure is still the user's, what a failed request closes and shows, and the
--- consent a missing local model may still ask for afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local record = Fixture.recorder
local REMINDER = 'ACTIONS: [{"type":"reminder","title":"Appeler Paul"}]'

local function paused()
	package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
end

--- Records the download offers; `model_missing` names a missing model.
--- @return table offers One table.pack per offer.
local function watch_offers()
	local offers = {}
	package.loaded["ai.engine.ollama.local_model_offer"] = {
		is_missing = function(reason) return reason == "model_missing" end,
		offer = record(offers, true),
	}
	return offers
end

--- Runs the automatic mode up to its pending System 2 request.
--- @return table request The recorded call { backend, payload, on_raw, on_fail, current }.
local function suggest(world, runner)
	package.loaded["ai.engine.agent.learning"] = { record = function() end, threshold = function() return 0.7 end }
	local triage, system2 = Fixture.type_and_pause(world, runner)
	triage[1][4]({ intent = "reminder", probability = 0.9 })
	helpers.assert_eq(#system2, 1)
	return system2[1]
end

--- Number of tooltip paints of agent candidates.
local function offered(world) return #world.renders end

helpers.describe("AI agent run", function()
	helpers.it("opens no request when its tooltip cannot open", function()
		Fixture.with_world(nil, function(world, runner)
			local _, system2 = Fixture.hold_transports(runner)
			world.engine.open_answer_surface = function() return nil end
			helpers.assert_eq(runner.run_selection(), true)
			helpers.assert_eq(#system2, 0)
			helpers.assert_true(Fixture.line(world, "warn", "Agent stopped") ~= nil)
		end)
	end)

	helpers.it("opens no request without the prediction engine's surface", function()
		Fixture.with_world(nil, function(world, runner)
			local _, system2 = Fixture.hold_transports(runner)
			local list = {}
			package.loaded["ai.engine.agent.connectors"].list_tools = record(list, true)
			helpers.assert_eq(runner.run_selection(), true)
			world.engine.open_answer_surface = nil
			list[1][2]({})
			helpers.assert_eq(#system2, 0)
			helpers.assert_true(Fixture.line(world, "error", "open_answer_surface' is unavailable") ~= nil)
		end)
	end)

	helpers.it("sends nothing for a run superseded while its tools were listed", function()
		Fixture.with_world(nil, function(world, runner)
			local _, system2 = Fixture.hold_transports(runner)
			local list = {}
			package.loaded["ai.engine.agent.connectors"].list_tools = record(list, true)
			runner.run_selection()
			world.selection = "Second selection"
			runner.run_selection()
			list[1][2]({})
			helpers.assert_eq(#system2, 1)
			helpers.assert_true(system2[1][2].text:find("Second selection", 1, true) ~= nil)
			helpers.assert_true(Fixture.line(world, "info", "Agent tools dropped") ~= nil)
		end)
	end)

	helpers.it("logs the request by size and tool count, never its text", function()
		Fixture.with_world(nil, function(world, runner)
			Fixture.select(world, runner)
			local line = Fixture.line(world, "info", "requested (selection")
			helpers.assert_true(line ~= nil)
			helpers.assert_true(line:find("backend 'cerebras', model " .. World.MODEL, 1, true) ~= nil, line)
			helpers.assert_true(line:find(#World.SELECTION .. " byte(s), 1 tool(s)", 1, true) ~= nil, line)
			helpers.assert_nil(line:find("Paul", 1, true))
		end)
	end)

	helpers.it("holds the request's authority only while the run and its surface last", function()
		for label, retire in pairs({
			reset = function(_, runner) runner.reset() end,
			surface = function(world) world.engine.reset() end,
			pause = paused,
		}) do
			Fixture.with_world(nil, function(world, runner)
				local request = Fixture.select(world, runner)
				helpers.assert_eq(request.current(), true, label)
				retire(world, runner)
				helpers.assert_eq(request.current(), false, label)
				request.on_raw(REMINDER)
				request.on_fail("status 500")
				helpers.assert_eq(offered(world), 0, label)
				helpers.assert_eq(#world.notices, 0, label)
				helpers.assert_nil(Fixture.line(world, "warn", "System 2 gave no answer"), label)
			end)
		end
	end)
end)

helpers.describe("AI agent automatic run authority", function()
	helpers.it("survives a tooltip revision change, having opened no surface", function()
		Fixture.with_world(nil, function(world, runner)
			local request = suggest(world, runner)
			world.engine.reset()
			helpers.assert_eq(request[5](), true)
			request[3](REMINDER)
			helpers.assert_eq(offered(world), 1)
		end)
	end)

	helpers.it("says why a suggestion is dropped: typing, a blocker or a superseding run", function()
		local cases = {
			{ function(_, runner) runner.observe_typing("Autre chose entièrement") end, "the user typed since" },
			{ function(world) world.hotstring_visible = true end, "suggestion dropped (hotstring tooltip shown)" },
			{ function(world, runner) runner.run_selection(); World.settle(world) end, "Agent answer dropped" },
		}
		for _, case in ipairs(cases) do
			Fixture.with_world(nil, function(world, runner)
				local request = suggest(world, runner)
				case[1](world, runner)
				request[3](REMINDER)
				helpers.assert_eq(offered(world), 0, case[2])
				helpers.assert_true(Fixture.line(world, "info", case[2]) ~= nil, case[2])
			end)
		end
	end)

	helpers.it("drops the answer when the run is retired while its blockers are read", function()
		Fixture.with_world(nil, function(world, runner)
			local request = suggest(world, runner)
			world.engine.get_live_prompt = function()
				runner.reset()
				return nil
			end
			request[3](REMINDER)
			helpers.assert_eq(offered(world), 0)
		end)
	end)

	helpers.it("fails silently, offering a missing model as a notification only", function()
		for _, reason in ipairs({ "status 500", "model_missing" }) do
			Fixture.with_world(nil, function(world, runner)
				local request = suggest(world, runner)
				local offers = watch_offers()
				request[4](reason, { model = "qwen-local" })
				helpers.assert_eq(#world.notices, 0, reason)
				helpers.assert_eq(#offers, reason == "model_missing" and 1 or 0)
				if offers[1] then
					helpers.assert_eq(offers[1][1], "qwen-local")
					helpers.assert_eq(offers[1][2].automatic, true)
					helpers.assert_nil(offers[1][2].current, "no consent bound to a run the user never asked for")
				end
				helpers.assert_true(Fixture.line(world, "warn", "System 2 gave no answer (" .. reason .. ")") ~= nil)
			end)
		end
	end)
end)

helpers.describe("AI agent manual run failure", function()
	helpers.it("closes its surface and says the run failed", function()
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			local offers = watch_offers()
			local revision = world.engine.current_request_revision()
			local hides = world.hides
			request.on_fail("status 500")
			helpers.assert_true(world.engine.current_request_revision() ~= revision, "the surface is closed")
			helpers.assert_true(world.hides > hides)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1], world.i18n.get("llm.agent.failed"))
			helpers.assert_eq(#offers, 0)
		end)
	end)

	helpers.it("shows nothing when the surface did not close or was taken over while closing", function()
		for label, close in pairs({
			refused = function() return function() return nil end end,
			replaced = function(engine)
				local real = engine.close_answer_surface
				return function(session)
					local revision = real(session)
					engine.open_answer_surface("successor")
					return revision
				end
			end,
		}) do
			Fixture.with_world(nil, function(world, runner)
				local request = Fixture.select(world, runner)
				world.engine.close_answer_surface = close(world.engine)
				request.on_fail("status 500")
				helpers.assert_eq(#world.notices, 0, label)
			end)
		end
	end)

	helpers.it("leaves the surface alone when logging the failure retires the run", function()
		Fixture.with_world(nil, function(world, runner)
			local request = Fixture.select(world, runner)
			local Logger = package.loaded["core.logger.engine.logger"]
			local warn = Logger.warn
			Logger.warn = function(...)
				warn(...)
				runner.reset()
			end
			local revision = world.engine.current_request_revision()
			request.on_fail("status 500")
			helpers.assert_eq(world.engine.current_request_revision(), revision)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("offers a missing model with consent that lasts until anything else happens", function()
		for label, change in pairs({
			surface = function(world) world.engine.open_answer_surface("successor") end,
			reset = function(_, runner) runner.reset() end,
			pause = paused,
		}) do
			Fixture.with_world(nil, function(world, runner)
				local request = Fixture.select(world, runner)
				local offers = watch_offers()
				request.on_fail("model_missing", { model = "qwen-local" })
				helpers.assert_eq(#world.notices, 0, "the offer replaces the vague failure")
				helpers.assert_eq(offers[1][1], "qwen-local")
				helpers.assert_eq(offers[1][2].automatic, false)
				helpers.assert_eq(offers[1][2].current(), true, label)
				change(world, runner)
				helpers.assert_eq(offers[1][2].current(), false, label)
			end)
		end
	end)
end)
