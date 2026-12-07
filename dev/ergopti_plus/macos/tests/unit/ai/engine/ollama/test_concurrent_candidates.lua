--- tests/unit/ai/engine/ollama/test_concurrent_candidates.lua

--- ==============================================================================
--- MODULE: Concurrent Ollama Candidates (macOS)
--- DESCRIPTION:
--- The candidates of one prediction reach Ollama at once
--- (_shared/ai/data/inference.json candidates): the real Ollama transport runs,
--- only its curl spawns and HTTP owners are scripted. Each candidate has its own
--- curl task (or HTTP owner when not streamed) and its own ladder temperature,
--- streams under its own concurrent identity, and every cancellation terminates
--- all of them, so the server stops decoding sequences nobody reads.
---
--- ROOT CAUSE ENCODED:
--- fetch_parallel forwarded to fetch_sequential, which sends the next candidate
--- only after the previous one answered, and the streaming transport owned a
--- single curl task that every new stream cancelled: three candidates cost three
--- full latencies in a row.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.modules.llm.ollama.api_ollama_fixture"] = nil
local Fixture = require("tests.support.modules.llm.ollama.api_ollama_fixture")
local ApiOllama = Fixture.ApiOllama
local get_upvalue = Fixture.get_upvalue
local set_upvalue = Fixture.set_upvalue

local LADDER = { 0.1, 0.44, 0.68 }
local ANSWERS = { "que tout aille bien", "et la journée soit belle", "avec toute l'équipe" }





-- ===========================
-- ===========================
-- ======= 1/ Harness ========
-- ===========================
-- ===========================

local streaming_impl = get_upvalue(ApiOllama.fetch_batch, "post_and_parse_streaming")
local plain_impl = get_upvalue(ApiOllama.fetch_batch, "post_and_parse")

--- One NDJSON record of an Ollama chat stream.
--- @param content string The token text.
--- @param done boolean Whether the generation ended.
--- @return string line
local function record(content, done)
	return string.format('{"message":{"content":"%s"},"done":%s}\n', content, done and "true" or "false")
end

--- Runs body over scripted curl spawns and a recording temperature probe.
--- @param body function Receives the world: tasks, temps, events.
local function with_world(body)
	local runner = get_upvalue(streaming_impl, "ShellRunner")
	local parser = get_upvalue(streaming_impl, "Parser")
	local original_spawn, original_process = runner.spawn, parser.process_prediction
	local original_options = get_upvalue(streaming_impl, "build_options")
	local world = { tasks = {}, temps = {}, successes = {}, failures = 0, partials = {} }
	helpers.assert_true(set_upvalue(streaming_impl, "_active_stream_task", nil))
	helpers.assert_true(set_upvalue(ApiOllama.cancel_streaming, "_candidate_tasks", {}))
	runner.spawn = function(_, _, on_done, on_chunk)
		local task = { settled = false, terminations = 0, on_done = on_done, on_chunk = on_chunk }
		task.handle = {
			start = function() return true end,
			terminate = function()
				task.terminations = task.terminations + 1
				task.settled = true
				return true, "settled"
			end,
			isSettled = function() return task.settled end,
			onSettled = function() return true end,
		}
		world.tasks[#world.tasks + 1] = task
		return task.handle
	end
	parser.process_prediction = function(_, _, raw) return { to_type = raw, deletes = 0, chunks = {}, nw = raw } end
	local probe = function(temperature, ...)
		world.temps[#world.temps + 1] = temperature
		return original_options(temperature, ...)
	end
	helpers.assert_true(set_upvalue(streaming_impl, "build_options", probe))
	helpers.assert_true(set_upvalue(plain_impl, "build_options", probe))

	--- Answers one candidate's stream: a token, then its end, then curl's exit.
	--- @param index number The task, in spawn order.
	--- @param text string The answer.
	function world.answer(index, text)
		local task = world.tasks[index]
		task.on_chunk(task.handle, record(text, false), "")
		task.on_chunk(task.handle, record("", true), "")
		task.settled = true
		task.on_done(0, "", "")
	end

	--- Starts one request of three candidates with the given strategy.
	--- @param strategy string "fetch_parallel" or "fetch_sequential".
	--- @param streaming boolean Whether the candidates stream.
	function world.request(strategy, streaming)
		ApiOllama[strategy]("typed context", "", "fixture-model", 0.1, 8, 3, {},
			function(results, _, is_final)
				world.successes[#world.successes + 1] = { count = #results, final = is_final }
			end,
			function() world.failures = world.failures + 1 end,
			function() return 1 end, streaming,
			function(raw, identity) world.partials[#world.partials + 1] = { raw = raw, identity = identity } end,
			function(index) return LADDER[index] end)
	end

	local ok, err = pcall(body, world)
	runner.spawn, parser.process_prediction = original_spawn, original_process
	set_upvalue(streaming_impl, "build_options", original_options)
	set_upvalue(plain_impl, "build_options", original_options)
	ApiOllama.cancel_streaming()
	if not ok then error(err, 0) end
end





-- ============================
-- ============================
-- ======= 2/ Scenarios =======
-- ============================
-- ============================

helpers.describe("Ollama candidates at once (concurrent-candidates)", function()
	helpers.it("sends the three candidates before any answers, each at its ladder temperature", function()
		helpers.assert_not_nil(streaming_impl, "the test must drive the real streaming transport")
		with_world(function(world)
			world.request("fetch_parallel", true)
			helpers.assert_eq(#world.tasks, 3, "every candidate leaves before the first answer")
			helpers.assert_eq(#world.successes, 0)
			helpers.assert_eq(world.temps[1], LADDER[1])
			helpers.assert_eq(world.temps[2], LADDER[2])
			helpers.assert_eq(world.temps[3], LADDER[3])
		end)
	end)

	helpers.it("streams each candidate under its own identity and finishes once all settled", function()
		with_world(function(world)
			world.request("fetch_parallel", true)
			world.answer(2, ANSWERS[2])
			helpers.assert_eq(#world.successes, 1, "the first candidate to answer shows at once")
			helpers.assert_eq(world.successes[1].final, false, "the others are still in flight")
			world.answer(1, ANSWERS[1])
			world.answer(3, ANSWERS[3])
			-- One progressive answer per candidate, then the final one.
			helpers.assert_eq(#world.successes, 4)
			helpers.assert_eq(world.successes[3].final, false)
			helpers.assert_eq(world.successes[4].count, 3)
			helpers.assert_eq(world.successes[4].final, true, "the request finishes with its last candidate")
			local identities = {}
			for _, partial in ipairs(world.partials) do
				if type(partial.raw) == "string" then
					helpers.assert_true(partial.identity.concurrent == true, "a candidate row, not a sequential one")
					identities[partial.identity] = true
				end
			end
			local count = 0
			for _ in pairs(identities) do count = count + 1 end
			helpers.assert_eq(count, 3, "one stream identity per candidate")
		end)
	end)

	helpers.it("a cancellation terminates every candidate's curl task, and their late answers stay inert", function()
		with_world(function(world)
			world.request("fetch_parallel", true)
			helpers.assert_eq(ApiOllama.cancel_streaming(), true)
			for index, task in ipairs(world.tasks) do
				helpers.assert_eq(task.terminations, 1, "candidate " .. index .. " is terminated")
			end
			local partials = #world.partials
			for index = 1, 3 do
				local task = world.tasks[index]
				helpers.assert_eq(task.on_chunk(task.handle, record(ANSWERS[index], false), ""), false,
					"a cancelled candidate's chunk stops its reader")
				task.on_done(0, record(ANSWERS[index], true), "")
			end
			helpers.assert_eq(#world.successes, 0, "a late answer of a cancelled candidate never paints")
			helpers.assert_eq(#world.partials, partials)
			helpers.assert_eq(world.failures, 0)
		end)
	end)

	helpers.it("a failed candidate is retried once without streaming, in its own slot", function()
		with_world(function(world)
			local client_posts = {}
			local clients = {}
			for slot = 1, 3 do
				clients[slot] = {
					post = function(_, _, _, done) client_posts[#client_posts + 1] = { slot = slot, done = done } end,
					cancel = function() return true end,
					isActive = function() return false end,
					isSettled = function() return true end,
				}
			end
			helpers.assert_true(set_upvalue(ApiOllama.cancel_streaming, "_candidate_clients", clients))
			local ok, err = pcall(function()
				world.request("fetch_parallel", true)
				local task = world.tasks[1]
				task.settled = true
				task.on_done(7, "", "connection refused")
				helpers.assert_eq(#client_posts, 1, "the retry leaves at once, beside the two streams")
				helpers.assert_eq(client_posts[1].slot, 1)
				helpers.assert_eq(world.partials[#world.partials].raw, false, "the failed row is withdrawn")
			end)
			set_upvalue(ApiOllama.cancel_streaming, "_candidate_clients", {})
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("sends unstreamed candidates on three HTTP owners at once and cancels each", function()
		with_world(function(world)
			local client_posts, cancels = {}, {}
			local clients = {}
			for slot = 1, 3 do
				local active = false
				clients[slot] = {
					post = function(_, _, _, done)
						active = true
						client_posts[#client_posts + 1] = { slot = slot, done = done }
					end,
					cancel = function() active = false; cancels[slot] = true; return true end,
					isActive = function() return active end,
					isSettled = function() return not active end,
				}
			end
			helpers.assert_true(set_upvalue(ApiOllama.cancel_streaming, "_candidate_clients", clients))
			local ok, err = pcall(function()
				world.request("fetch_parallel", false)
				helpers.assert_eq(#client_posts, 3, "every candidate leaves before the first answer")
				helpers.assert_eq(#world.tasks, 0, "nothing streams")
				helpers.assert_true(client_posts[1].slot ~= client_posts[2].slot
					and client_posts[2].slot ~= client_posts[3].slot, "one HTTP owner per candidate")
				helpers.assert_eq(world.temps[3], LADDER[3])
				helpers.assert_eq(ApiOllama.cancel_streaming(), true)
				helpers.assert_true(cancels[1] and cancels[2] and cancels[3], "each candidate request is revoked")
			end)
			set_upvalue(ApiOllama.cancel_streaming, "_candidate_clients", {})
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("positive control: the sequential path still sends one candidate at a time", function()
		with_world(function(world)
			world.request("fetch_sequential", true)
			helpers.assert_eq(#world.tasks, 1, "the next candidate waits for this one's answer")
			world.answer(1, ANSWERS[1])
			helpers.assert_eq(#world.tasks, 2)
		end)
	end)
end)

return true
