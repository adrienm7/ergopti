--- tests/unit/ai/engine/api/ollama/test_ollama_interrupted_answers.lua

--- ==============================================================================
--- MODULE: Ollama Interrupted Answers
--- DESCRIPTION:
--- Pins what a caller hears when its request goes stale while the answer is
--- being decoded, parsed or logged, or when its own currency check raises.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_candidates_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_candidates_fixture")

local STALE = "model_list_unavailable"
local OTHER_ORIGIN = "http://127.0.0.1:12000"

--- Sends one agent request and records what its caller hears.
--- @param world table
--- @return table calls { text, fail } recorders.
local function chat(world)
	local calls = { text = World.recorder(), fail = World.recorder() }
	world.api.request_chat({ model = "phi", messages = {} }, calls.text.fn, calls.fail.fn)
	return calls
end

--- Requires one stale refusal and nothing else.
--- @param calls table
--- @param label string
local function assert_stale(calls, label)
	helpers.assert_eq(#calls.text.calls, 0, label)
	helpers.assert_eq({ #calls.fail.calls, calls.fail.calls[1] and calls.fail.calls[1][1] }, { 1, STALE }, label)
end

--- Moves the endpoint at the first log line holding a fragment.
local function move_at_log(world, fragment)
	world.on_log = function(_, text)
		if text:find(fragment, 1, true) then world.origin = OTHER_ORIGIN end
	end
end

--- Moves the endpoint while the answer is decoded.
local function move_at_decode(world)
	world.on_decode = function() world.origin = OTHER_ORIGIN end
end

--- Runs a reaction around the parsing of the next answer.
local function at_parse(world, reaction)
	local parser = package.loaded["ai.engine.api.parser"]
	local strip = parser.strip_thinking
	parser.strip_thinking = function(...)
		parser.strip_thinking = strip
		reaction(world)
		return strip(...)
	end
end

helpers.describe("Ollama request interrupted while its answer is read", function()
	local cases = {
		{ label = "an error decoded after the endpoint moved", answer = { status = 500, body = '{"error":"boom"}' },
			interrupt = move_at_decode, logs = {} },
		{ label = "an error logged while the endpoint moved", answer = { status = 500, body = "boom" },
			interrupt = function(world) move_at_log(world, "failed in") end, logs = { "error: Agent request" } },
		{ label = "an answer whose endpoint came back while it was parsed", answer = World.chat("the answer"),
			interrupt = function(world)
				move_at_decode(world)
				at_parse(world, function() world.origin = World.ORIGIN end)
			end, logs = {} },
		{ label = "an answer whose endpoint moved while it was parsed", answer = World.chat("the answer"),
			interrupt = function(world) at_parse(world, function() world.origin = OTHER_ORIGIN end) end, logs = {} },
		{ label = "an empty answer logged while the endpoint moved", answer = World.chat(""),
			interrupt = function(world) move_at_log(world, "holds no text") end, logs = { "warn: holds no text" } },
		{ label = "an answer logged while the endpoint moved", answer = World.chat("the answer"),
			interrupt = function(world) move_at_log(world, "received in") end, logs = { "info: received in" } },
	}
	for _, case in ipairs(cases) do
		helpers.it("refuses " .. case.label .. " as stale", function()
			World.run(nil, function(world)
				local calls = chat(world)
				world.vision.answer(World.tags("phi"))
				world.logs = {}
				case.interrupt(world)
				world.vision.answer(case.answer)
				assert_stale(calls, case.label)
				world.expect_logs(case.logs)
			end)
		end)
	end

	helpers.it("refuses the listing of a request that a refused newer one replaced", function()
		for _, answer in ipairs({ World.tags("other"), { status = 503, body = "down" } }) do
			World.run(nil, function(world)
				local first = chat(world)
				world.encode_error = "SCRIPTED"
				local second = chat(world)
				world.encode_error = nil
				helpers.assert_eq(second.fail.calls[1][1], "encode_failed")
				world.vision.answer(answer)
				assert_stale(first, "answer " .. answer.status)
				for _, line in ipairs(world.logs) do
					helpers.assert_eq(line.text:find("does not hold model", 1, true), nil, line.text)
				end
			end)
		end
	end)

	helpers.it("reports a body refused while the endpoint moved as stale", function()
		World.run(nil, function(world)
			world.encode_error = "SCRIPTED"
			world.on_encode = function() world.origin = OTHER_ORIGIN end
			assert_stale(chat(world), "encode")
			world.expect_logs({})
		end)
	end)
end)

helpers.describe("Ollama candidates whose currency check raises", function()
	--- An identifier provider that raises on the reads a test chooses.
	local function provider(raises)
		local state = { reads = 0 }
		state.fn = function()
			state.reads = state.reads + 1
			if raises(state) then error("SCRIPTED_PROVIDER") end
			return 1
		end
		return state
	end

	helpers.it("still ends the request when an answer delivered at once could not be handled", function()
		World.run(nil, function(world)
			local id = provider(function(state) return state.failing end)
			world.on_spawn = function(task)
				task.on_start = function()
					id.failing = true
					Fixture.finish(task, "first words")
					id.failing = false
					return true
				end
				return task
			end
			local calls = Fixture.fetch(world, "fetch_parallel", { streaming = true, id = id.fn, partial = "none" })
			helpers.assert_eq({ #calls.fail.calls, #calls.ok.calls }, { 1, 0 })
		end)
	end)

	helpers.it("reports one raise for one unreadable answer", function()
		World.run(nil, function(world)
			local id = provider(function(state) return state.failing end)
			Fixture.fetch(world, "fetch_parallel", { count = 2, id = id.fn })
			world.candidate1.answer(World.chat("same words"))
			world.candidate2.on_send = function(request)
				id.failing = true
				request.callback(World.chat("other words"))
				return true, true
			end
			local raised = 0
			world.on_log = function(_, text)
				if text:find("SCRIPTED_PROVIDER", 1, true) then raised = raised + 1 end
			end
			world.candidate2.answer(World.chat("same words"))
			helpers.assert_eq(raised, 1)
		end)
	end)
end)

return true
