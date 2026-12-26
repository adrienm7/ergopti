--- tests/unit/ai/engine/agent/test_runner_transports.lua

--- ==============================================================================
--- MODULE: AI Agent Transports
--- DESCRIPTION:
--- The two transports of the agent over replaced network ports: which port each
--- kind of backend reaches, with which arguments, provider use and authority,
--- and what each failure or unreadable answer gives back to the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local World = require("tests.support.ai.agent_world")
local Fixture = require("tests.support.ai.agent_runner_fixture")

local Agent = require("ai.engine.agent.agent")

local CONFIG = World.CONFIG
local record = Fixture.recorder

--- A current-request predicate whose identity the ports must receive.
local function current() return true end

--- Replaces the network ports with recorders and runs the case.
--- @param scenario function Receives (runner, calls, world).
local function with_ports(scenario)
	Fixture.with_world(nil, function(world, runner)
		local calls = { backboard = {}, decisions = {}, chat = {}, ollama = {}, think = {}, offers = {} }
		package.loaded["ai.engine.api.remote"] = {
			request_backboard = record(calls.backboard),
			request_decisions = record(calls.decisions),
			request_chat = record(calls.chat),
		}
		package.loaded["ai.engine.api.ollama"] = { request_chat = record(calls.ollama) }
		package.loaded["ai.engine.api.thinking_families"] = { ollama_think = record(calls.think, false) }
		package.loaded["ai.engine.ollama.local_model_offer"] = {
			is_missing = function(reason) return reason == "model_missing" end,
			offer = record(calls.offers, true),
		}
		scenario(runner, calls, world)
	end)
end

--- Runs a System 2 request and collects what it gives back.
local function system2(runner, backend)
	local got = { raw = {}, failed = {} }
	runner.system2_transport(backend, { system = "S", text = "T", max_tokens = 7 },
		record(got.raw), record(got.failed), current)
	return got
end

--- Runs a System 1 request and collects each triage, nil ones included.
local function system1(runner, backend, ctx)
	local triages = {}
	runner.system1_transport(backend, "Sentence here", ctx or { app = "Notes", tools = { "Mode focus" } },
		record(triages), current)
	return triages
end

local BACKBOARD = { kind = "remote", provider = "backboard", format = "backboard", model = "openai/gpt" }
local JEV_BB = { kind = "remote", provider = "backboard", format = "backboard", model = "typesafe/jev-1.13" }
local JEV = { kind = "remote", provider = "typesafe", format = "decisions", model = "jev-latest" }
local OPENAI = { kind = "remote", provider = "cerebras", format = "openai", model = "gpt-x" }
local LOCAL = { kind = "local", format = "ollama", model = "qwen-local" }

local ANSWERS = { intent = { type = "choice", choice = "reminder", probabilities = { reminder = 0.9 } } }

helpers.describe("AI agent System 2 transport", function()
	helpers.it("sends Backboard a plain message and hands back its text", function()
		with_ports(function(runner, calls)
			local got = system2(runner, BACKBOARD)
			local call = calls.backboard[1]
			helpers.assert_eq(call[1], "backboard")
			helpers.assert_eq(call[2].model, "openai/gpt")
			helpers.assert_eq(call[2].system, "S")
			helpers.assert_eq(call[2].text, "T")
			helpers.assert_nil(call[2].questions)
			helpers.assert_eq(call[5], "system2")
			helpers.assert_eq(call[6], current)
			call[3]({ content = "ACTIONS: []" })
			helpers.assert_eq(got.raw[1][1], "ACTIONS: []")
			call[4]("timeout")
			helpers.assert_eq(got.failed[1][1], "timeout")
		end)
	end)

	helpers.it("reports a Backboard reply without text as an empty answer", function()
		with_ports(function(runner, calls)
			for _, reply in ipairs({ { content = "" }, { content = 12 }, {} }) do
				local got = system2(runner, BACKBOARD)
				calls.backboard[#calls.backboard][3](reply)
				helpers.assert_eq(got.failed[1][1], "empty_answer")
				helpers.assert_eq(#got.raw, 0)
			end
		end)
	end)

	helpers.it("sends a chat provider a chat body under the System 2 use", function()
		with_ports(function(runner, calls)
			local got = system2(runner, OPENAI)
			local call = calls.chat[1]
			helpers.assert_eq(call[1], "cerebras")
			helpers.assert_eq(call[2], "gpt-x")
			helpers.assert_eq(call[3].model, "gpt-x")
			helpers.assert_eq(call[3].messages[1].content, "S")
			helpers.assert_eq(call[3].messages[2].content, "T")
			helpers.assert_eq(call[3].max_tokens, 7)
			helpers.assert_eq(call[6], "system2")
			helpers.assert_eq(call[7], current)
			call[4]("answer")
			call[5]("status 500")
			helpers.assert_eq(got.raw[1][1], "answer")
			helpers.assert_eq(got.failed[1][1], "status 500")
			helpers.assert_eq(#calls.think, 0, "thinking is a local setting")
			helpers.assert_eq(#calls.ollama + #calls.backboard, 0)
		end)
	end)
end)

helpers.describe("AI agent System 2 transport, local and unavailable", function()
	helpers.it("sends the local server a chat body with the model's thinking setting", function()
		with_ports(function(runner, calls)
			local got = system2(runner, LOCAL)
			helpers.assert_eq(calls.think[1][1], "qwen-local")
			local call = calls.ollama[1]
			helpers.assert_eq(call[1].model, "qwen-local")
			helpers.assert_eq(call[1].think, false)
			helpers.assert_eq(call[1].messages[2].content, "T")
			helpers.assert_eq(call[1].options.num_predict, 7)
			helpers.assert_eq(call[4], current)
			call[2]("answer")
			call[3]("refused")
			helpers.assert_eq(got.raw[1][1], "answer")
			helpers.assert_eq(got.failed[1][1], "refused")
			helpers.assert_eq(#calls.chat, 0)
		end)
	end)

	helpers.it("refuses a provider that only triages, sending nothing", function()
		with_ports(function(runner, calls)
			local got = system2(runner, JEV)
			helpers.assert_eq(got.failed[1][1], "a decisions provider is not a chat model")
			helpers.assert_eq(#calls.chat + #calls.decisions + #calls.backboard + #calls.ollama, 0)
		end)
	end)

	helpers.it("fails with the missing side when a transport module is unavailable", function()
		local cases = {
			{ "ai.engine.api.remote", BACKBOARD, "the remote backend is unavailable" },
			{ "ai.engine.api.remote", OPENAI, "the remote backend is unavailable" },
			{ "ai.engine.api.ollama", LOCAL, "the local backend is unavailable" },
			{ "ai.engine.api.thinking_families", LOCAL, "the local backend is unavailable" },
		}
		for _, case in ipairs(cases) do
			with_ports(function(runner, calls)
				package.loaded[case[1]] = {}
				local got = system2(runner, case[2])
				helpers.assert_eq(#got.failed, 1, case[1])
				helpers.assert_eq(got.failed[1][1], case[3], case[1])
				helpers.assert_eq(#calls.chat + #calls.ollama + #calls.backboard, 0)
			end)
		end
	end)
end)

helpers.describe("AI agent System 1 transport, chat models", function()
	helpers.it("asks the triage prompt under the System 1 use and parses the answer", function()
		with_ports(function(runner, calls)
			local ctx = { app = "Notes", tools = { "Mode focus" } }
			local triages = system1(runner, OPENAI, ctx)
			local call = calls.chat[1]
			helpers.assert_eq(call[3].messages[1].content, Agent.system1_prompt(CONFIG, ctx))
			helpers.assert_eq(call[3].messages[2].content, "Sentence here")
			helpers.assert_eq(call[3].max_tokens, CONFIG.system1.max_tokens)
			helpers.assert_eq(call[6], "system1")
			helpers.assert_eq(call[7], current)
			call[4]("INTENT: mail\nPROBABILITY: 0.4")
			helpers.assert_eq(triages[1][1].intent, "mail")
			helpers.assert_eq(triages[1][1].probability, 0.4)
		end)
	end)

	helpers.it("answers nil and warns when the request fails", function()
		with_ports(function(runner, calls, world)
			local triages = system1(runner, OPENAI)
			calls.chat[1][5]("status 401")
			helpers.assert_eq(#triages, 1)
			helpers.assert_eq(triages[1].n, 1)
			helpers.assert_nil(triages[1][1])
			helpers.assert_true(Fixture.line(world, "warn", "System 1 gave no answer (status 401)") ~= nil)
			helpers.assert_eq(#calls.offers, 0, "an ordinary failure offers no download")
		end)
	end)

	helpers.it("offers the download of a missing local model as an automatic request", function()
		with_ports(function(runner, calls)
			local triages = system1(runner, LOCAL)
			calls.ollama[1][3]("model_missing", { model = "qwen-local" })
			helpers.assert_eq(#calls.offers, 1)
			helpers.assert_eq(calls.offers[1][1], "qwen-local")
			helpers.assert_eq(calls.offers[1][2].automatic, true)
			helpers.assert_eq(#triages, 1)
		end)
	end)
end)

helpers.describe("AI agent System 1 transport, Jev", function()
	helpers.it("asks a decisions provider the question about the application and sentence", function()
		with_ports(function(runner, calls)
			local triages = system1(runner, JEV)
			local call = calls.decisions[1]
			helpers.assert_eq(call[1], "typesafe")
			helpers.assert_eq(call[2], "jev-latest")
			helpers.assert_eq(call[3], "App: Notes\nText: Sentence here")
			helpers.assert_eq(json.encode(call[4]), json.encode(Agent.jev_questions(CONFIG)))
			helpers.assert_eq(call[7], current)
			call[5](ANSWERS)
			helpers.assert_eq(triages[1][1].intent, "reminder")
			helpers.assert_eq(#calls.chat + #calls.backboard, 0)
		end)
	end)

	helpers.it("names an unknown application as empty", function()
		with_ports(function(runner, calls)
			system1(runner, JEV, {})
			helpers.assert_eq(calls.decisions[1][3], "App: \nText: Sentence here")
		end)
	end)

	helpers.it("sends Backboard the questions in an otherwise promptless message", function()
		with_ports(function(runner, calls)
			system1(runner, JEV_BB)
			local call = calls.backboard[1]
			helpers.assert_eq(call[1], "backboard")
			helpers.assert_eq(call[2].model, "typesafe/jev-1.13")
			helpers.assert_eq(call[2].system, "")
			helpers.assert_eq(call[2].text, "App: Notes\nText: Sentence here")
			helpers.assert_eq(json.encode(call[2].questions), json.encode(Agent.jev_questions(CONFIG)))
			helpers.assert_eq(call[5], "system1")
			helpers.assert_eq(call[6], current)
		end)
	end)

	helpers.it("answers nil and warns when either Jev route fails", function()
		for _, case in ipairs({ { JEV, "decisions", 6 }, { JEV_BB, "backboard", 4 } }) do
			with_ports(function(runner, calls, world)
				local triages = system1(runner, case[1])
				calls[case[2]][1][case[3]]("status 429")
				helpers.assert_eq(#triages, 1, case[2])
				helpers.assert_nil(triages[1][1])
				helpers.assert_true(Fixture.line(world, "warn", "System 1 (Jev) gave no answer (status 429)") ~= nil)
			end)
		end
	end)

	helpers.it("answers nil once when the remote backend is unavailable", function()
		for _, backend in ipairs({ JEV, JEV_BB }) do
			with_ports(function(runner, _, world)
				package.loaded["ai.engine.api.remote"] = {}
				local triages = system1(runner, backend)
				helpers.assert_eq(#triages, 1)
				helpers.assert_nil(triages[1][1])
				helpers.assert_true(Fixture.line(world, "warn", "the remote backend is unavailable") ~= nil)
			end)
		end
	end)
end)

helpers.describe("AI agent Jev replies through Backboard", function()
	--- Answers the Backboard request of a Jev triage.
	local function backboard_reply(reply, check)
		with_ports(function(runner, calls, world)
			local triages = system1(runner, JEV_BB)
			calls.backboard[1][3](reply)
			helpers.assert_eq(#triages, 1)
			check(triages[1][1], world)
		end)
	end

	helpers.it("reads answers written as JSON text after leading blank space", function()
		backboard_reply({ content = "\n  " .. json.encode({ answers = ANSWERS }) }, function(triage, world)
			helpers.assert_eq(triage.intent, "reminder")
			helpers.assert_eq(triage.probability, 0.9)
			helpers.assert_true(Fixture.line(world, "info", "answers read from 'content'") ~= nil)
		end)
	end)

	helpers.it("never hands a plain text reply to the JSON codec", function()
		backboard_reply({ content = "I cannot say." }, function(triage, world)
			helpers.assert_nil(triage)
			helpers.assert_eq(#world.logs > 0, true)
			helpers.assert_nil(Fixture.line(world, "error", "decode() failed"), "no codec error for plain text")
		end)
	end)

	helpers.it("names the sorted top-level keys, or the type, of a reply without answers", function()
		backboard_reply({ zeta = 1, alpha = 2, mu = 3, beta = 4 }, function(triage, world)
			helpers.assert_nil(triage)
			helpers.assert_true(Fixture.line(world, "warn", "(top-level keys: alpha, beta, mu, zeta)") ~= nil)
		end)
		backboard_reply("private words", function(triage, world)
			helpers.assert_nil(triage)
			helpers.assert_true(Fixture.line(world, "warn", "(top-level keys: string)") ~= nil)
			helpers.assert_nil(Fixture.line(world, "warn", "private words"))
		end)
	end)
end)
