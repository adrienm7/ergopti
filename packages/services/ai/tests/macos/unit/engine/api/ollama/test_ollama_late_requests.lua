--- tests/unit/ai/engine/api/ollama/test_ollama_late_requests.lua

--- ==============================================================================
--- MODULE: Ollama Request Edges
--- DESCRIPTION:
--- Pins the edges of what a request sends and measures: a prompt that opens on
--- its own marker, an unavailable stop list, an absent metrics engine, a long
--- answer time, and who is blamed for a missing temperature ladder.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

-- Seconds of a long answer: exact in binary, so its milliseconds are exact too
local LONG_SECONDS = 20.5
local LONG_MS = 20500

--- Sends one fetch_batch and returns its callbacks.
--- @param world table
--- @param system string|nil The system prompt.
--- @param streaming boolean|nil
--- @return table ok Success recorder.
--- @return table fail Failure recorder.
local function batch(world, system, streaming)
	local ok, fail = World.recorder(), World.recorder()
	world.api.fetch_batch("typed context", "context", "llama3:1b", 0.4, 8, 1, { system = system or "Continue." },
		ok.fn, fail.fn, nil, streaming, nil)
	return ok, fail
end

--- Ends one stream with a whole answer.
--- @param task table
--- @param text string
local function finish(task, text)
	task.settled = true
	task.on_done(0, World.record(text, true), "")
end





-- ==============================
-- ==============================
-- ======= 1/ Sent bodies =======
-- ==============================
-- ==============================

helpers.describe("Ollama request edges", function()
	helpers.it("reads a marker the prompt opens on", function()
		World.run(nil, function(world)
			batch(world, "{context} is what was typed")
			batch(world, "TAIL_CORRECTED then")
			batch(world, "NEXT_WORDS then")
			local bodies = {}
			for index, request in ipairs(world.infer.requests) do bodies[index] = World.decode(request.body) end
			helpers.assert_eq(bodies[1].messages[1].content, " is what was typed")
			helpers.assert_eq({ #bodies[1].options.stop, #bodies[2].options.stop, #bodies[3].options.stop }, { 13, 5, 5 },
				"an advanced prompt answers over several lines")
		end)
	end)

	helpers.it("fills {n} of a raw request for its single answer", function()
		World.run(nil, function(world)
			world.api.request_raw("m", "Give {n}.", "f", "t", 0.2, 9, World.recorder().fn, nil)
			helpers.assert_eq(World.decode(world.infer.requests[1].body).messages[1].content, "Give 1.")
		end)
	end)

	helpers.it("sends no stop when the shared lists cannot be read", function()
		local owners = {
			function() return "\n" end,
			function() error({ "\n" }) end,
			false,
		}
		for index, owner in ipairs(owners) do
			World.run({ configure = function()
				require("ai.engine.api.common").get_stop_sequences = owner or nil
			end }, function(world)
				batch(world)
				helpers.assert_eq(World.decode(world.infer.requests[1].body).options.stop, {}, "owner " .. index)
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Outcomes =======
-- ===========================
-- ===========================

helpers.describe("Ollama request metrics", function()
	helpers.it("answers and fails alike when the metrics engine cannot load", function()
		World.run({ configure = function(loaded)
			local saved = package.preload["metrics.engine"]
			loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function()
				package.preload["metrics.engine"] = saved
				error("metrics engine absent")
			end
		end }, function(world)
			local ok = batch(world)
			world.infer.answer(World.chat("and more"))
			local _, fail = batch(world)
			world.infer.answer({ status = 500 })
			local streamed = batch(world, nil, true)
			finish(world.tasks[1], "and more")
			helpers.assert_eq({ #ok.calls, #fail.calls, #streamed.calls, #world.metrics }, { 1, 1, 1, 0 })
		end)
	end)

	helpers.it("measures a long answer in exact milliseconds", function()
		World.run(nil, function(world)
			local start = world.clock
			local ok = batch(world)
			world.logs = {}
			world.clock = start + LONG_SECONDS
			world.infer.answer(World.chat("and more"))
			helpers.assert_eq(ok.calls[1][2], LONG_MS)
			helpers.assert_true(world.logs[2].text:find("RAW (" .. LONG_MS .. "ms", 1, true) ~= nil, world.logs[2].text)

			world.clock = start
			local streamed = batch(world, nil, true)
			world.logs = {}
			world.clock = start + LONG_SECONDS
			finish(world.tasks[1], "and more")
			helpers.assert_eq(streamed.calls[1][2], LONG_MS)
			helpers.assert_true(world.logs[1].text:find("STREAM_DONE (" .. LONG_MS .. "ms)", 1, true) ~= nil,
				world.logs[1].text)

			world.clock = start
			world.api.request_chat({ model = "phi", messages = {} }, World.recorder().fn, World.recorder().fn)
			world.vision.answer(World.tags("phi"))
			world.clock = start + LONG_SECONDS
			world.vision.answer({ status = 500, body = "boom" })
			helpers.assert_true(world.logs[#world.logs].text:find("failed in " .. LONG_MS .. "ms", 1, true) ~= nil,
				world.logs[#world.logs].text)
		end)
	end)

	helpers.it("measures each strategy's predictions in exact milliseconds", function()
		for _, strategy in ipairs({ "fetch_parallel", "fetch_sequential" }) do
			World.run(nil, function(world)
				local ok = World.recorder()
				world.api[strategy]("typed context", "context", "m", 0.1, 8, 1, { system = "x" }, ok.fn, nil, nil,
					false, nil, function() return 0.1 end)
				world.clock = world.clock + LONG_SECONDS
				local client = strategy == "fetch_parallel" and world.candidate1 or world.infer
				client.answer(World.chat("some words"))
				helpers.assert_eq({ ok.calls[1][2], ok.calls[1][3], ok.calls[2][2], ok.calls[2][3] },
					{ LONG_MS, false, LONG_MS, true }, strategy)
			end)
		end
	end)
end)

helpers.describe("Ollama request attempts and separators", function()
	helpers.it("reads a separator inside a single answer as its text", function()
		World.run(nil, function(world)
			local parsed = {}
			local parser = require("ai.engine.api.parser")
			local process = parser.process_prediction
			parser.process_prediction = function(full, tail, raw)
				parsed[#parsed + 1] = raw
				return process(full, tail, raw)
			end
			local text = "one\n===\ntwo"
			batch(world)
			world.infer.answer(World.chat(text))
			batch(world, nil, true)
			finish(world.tasks[1], text)
			parser.process_prediction = process
			helpers.assert_eq(parsed, { text, text })
		end)
	end)

	helpers.it("counts each candidate of a strategy once in its summary", function()
		for _, strategy in ipairs({ "fetch_parallel", "fetch_sequential" }) do
			for _, streaming in ipairs({ false, true }) do
				World.run(nil, function(world)
					world.api[strategy]("typed context", "context", "m", 0.1, 8, 2, { system = "x" }, World.recorder().fn,
						nil, nil, streaming, nil, function() return 0.1 end)
					for index, text in ipairs({ "first words", "second words" }) do
						if streaming then
							finish(world.tasks[index], text)
						else
							local client = strategy == "fetch_parallel" and world["candidate" .. index] or world.infer
							client.answer(World.chat(text))
						end
					end
					local summary = world.logs[#world.logs].text
					helpers.assert_true(summary:find("demandées=2, candidates=2, doublons=0, retenues=2", 1, true) ~= nil,
						strategy .. ": " .. summary)
				end)
			end
		end
	end)

	helpers.it("sends one attempt per prediction without a retry multiplier", function()
		for _, strategy in ipairs({ "fetch_parallel", "fetch_sequential" }) do
			World.run({ configure = function()
				require("ai.engine.api.common").get_retry_policy = function() return nil, 0.5, 7 end
			end }, function(world)
				local fail = World.recorder()
				world.api[strategy]("typed context", "context", "m", 0.1, 8, 1, { system = "x" }, nil, fail.fn, nil,
					false, nil, function() return 0.1 end)
				local client = strategy == "fetch_parallel" and world.candidate1 or world.infer
				client.answer({ status = 500 })
				helpers.assert_eq({ #client.requests, #fail.calls }, { 1, 1 }, strategy)
			end)
		end
	end)

	helpers.it("blames the caller that gave no temperature ladder", function()
		World.run(nil, function(world)
			for _, strategy in ipairs({ "fetch_parallel", "fetch_sequential" }) do
				local ok, message = pcall(function()
					world.api[strategy]("f", "t", "m", 0.1, 8, 1, {})
					return nil
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find("test_ollama_late_requests.lua:", 1, true) ~= nil,
					"the position is this test's: " .. tostring(message))
			end
		end)
	end)
end)
