--- tests/unit/ai/engine/api/ollama/test_ollama_candidates.lua

--- ==============================================================================
--- MODULE: Ollama Candidate Strategies
--- DESCRIPTION:
--- Pins the attempt budget, the quick retry, the dedup, the partial rows and
--- the cancellation of the two multi-candidate strategies: every candidate sent
--- at once, and one request after another.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local BASE_TOKENS = 8
local RETRY_TOKENS = BASE_TOKENS + 5
local RETRY_STEP = 0.18

--- Runs one strategy and returns its recorders.
--- @param world table
--- @param strategy string "fetch_parallel" or "fetch_sequential".
--- @param request table|nil Overrides of the default request.
--- @return table calls { ok, fail, partial, ladder } recorders.
local function fetch(world, strategy, request)
	request = request or {}
	local calls = { ok = { calls = {} }, fail = World.recorder(), partial = World.recorder(), ladder = {} }
	-- The results table keeps growing: each delivery is read when it happens
	local function on_success(results, ms, final)
		local texts = {}
		for index, result in ipairs(results) do texts[index] = result.nw end
		calls.ok.calls[#calls.ok.calls + 1] = { texts = texts, ms = ms, final = final }
	end
	local ladder = function(index)
		calls.ladder[#calls.ladder + 1] = index
		if request.temperature then return request.temperature(index) end
		return index / 10
	end
	world.api[strategy]("typed context", "context", "llama3:1b", 0.9, request.tokens or BASE_TOKENS, request.count or 1,
		{ system = "Continue {n}." }, request.silent and "none" or on_success,
		request.silent and "none" or calls.fail.fn, request.id, request.streaming,
		request.partial == nil and calls.partial.fn or request.partial or nil, ladder)
	return calls
end

--- Every buffered request of the world, in sending order per owner.
--- @param client table
--- @return table options List of { temperature, tokens }.
local function sent(client)
	local options = {}
	for index, request in ipairs(client.requests) do
		local body = World.decode(request.body)
		options[index] = { body.options.temperature, body.options.num_predict }
	end
	return options
end

--- Temperature and token budget of one streamed payload.
--- @param world table
--- @param index number
--- @return table
local function streamed(world, index)
	local handle = assert(io.open(world.payload_paths[index], "rb"))
	local body = World.decode(handle:read("*a"))
	handle:close()
	return { body.options.temperature, body.options.num_predict }
end

--- Ends one stream with a whole answer, or a failure when text is nil.
--- @param task table
--- @param text string|nil
local function finish(task, text)
	task.settled = true
	task.on_done(text and 0 or 1, text and World.record(text, true) or "", "")
end





-- ===============================
-- ===============================
-- ======= 1/ Shared rules =======
-- ===============================
-- ===============================

helpers.describe("Ollama candidate strategies", function()
	helpers.it("require the temperature ladder and fill the prompt for one answer", function()
		World.run(nil, function(world)
			for _, strategy in ipairs({ "fetch_parallel", "fetch_sequential" }) do
				local ok, message = pcall(function()
					world.api[strategy]("f", "t", "m", 0.1, 8, 1, {}, nil, nil, nil, false, nil, nil)
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find(strategy .. " needs the candidate temperature ladder", 1, true) ~= nil,
					tostring(message))
				helpers.assert_true(tostring(message):find("test_ollama_candidates.lua:", 1, true) ~= nil,
					"the caller is blamed: " .. tostring(message))
			end
			fetch(world, "fetch_parallel", { count = 2 })
			fetch(world, "fetch_sequential", { count = 2 })
			helpers.assert_eq(world.prompt_counts, { 1, 1 })
			for _, client in ipairs({ world.candidate1, world.candidate2, world.infer }) do
				local body = World.decode(client.requests[1].body)
				helpers.assert_eq(body.messages[1].content, "Continue 1.")
				helpers.assert_eq(#body.options.stop, 13, "one answer is read in line mode")
			end
		end)
	end)

	helpers.it("round the requested count down and never under one", function()
		for _, count in ipairs({ { 0, 1 }, { -3, 1 }, { 2.9, 2 }, { "2", 2 }, { "many", 1 } }) do
			World.run(nil, function(world)
				fetch(world, "fetch_parallel", { count = count[1] })
				helpers.assert_eq(#world.clients - 5, count[2], "candidates for " .. tostring(count[1]))
				world.api.cancel_streaming()
				local calls = fetch(world, "fetch_sequential", { count = count[1] })
				for attempt = 1, count[2] * 2 do
					helpers.assert_eq({ #world.infer.requests, #calls.fail.calls }, { attempt, 0 })
					world.infer.answer({ status = 500 })
				end
				helpers.assert_eq({ #world.infer.requests, #calls.fail.calls }, { count[2] * 2, 1 })
			end)
		end
	end)

	helpers.it("send no retry when the policy grants a single attempt each", function()
		for _, multiplier in ipairs({ 1, 0, 1.5 }) do
			World.run({ configure = function()
				local common = require("ai.engine.api.common")
				common.get_retry_policy = function() return multiplier, 0.5, 7 end
			end }, function(world)
				local sequential = fetch(world, "fetch_sequential")
				world.infer.answer({ status = 500 })
				helpers.assert_eq({ #world.infer.requests, #sequential.fail.calls }, { 1, 1 })
				local parallel = fetch(world, "fetch_parallel")
				world.candidate1.answer({ status = 500 })
				helpers.assert_eq({ #world.candidate1.requests, #parallel.fail.calls }, { 1, 1 })
			end)
		end
		World.run({ configure = function()
			require("ai.engine.api.common").get_retry_policy = function() return 3.9, 0.5, 7 end
		end }, function(world)
			fetch(world, "fetch_sequential")
			fetch(world, "fetch_parallel")
			for _ = 1, 4 do
				if world.infer.active then world.infer.answer({ status = 500 }) end
				if world.candidate1.active then world.candidate1.answer({ status = 500 }) end
			end
			helpers.assert_eq(sent(world.infer), { { 0.1, 8 }, { 0.6, 15 }, { 0.3, 8 } }, "sequential, three attempts")
			helpers.assert_eq(sent(world.candidate1), { { 0.1, 8 }, { 0.6, 15 }, { 0.3, 8 } }, "at once, three attempts")
		end)
	end)

	helpers.it("cap a retry's temperature at 1.30 and give an unreadable one the default", function()
		for _, case in ipairs({ { 1.2, 1.3 }, { 1.0, 1.0 + RETRY_STEP }, { "warm", 0.1 + RETRY_STEP } }) do
			World.run(nil, function(world)
				local temperature = function() return case[1] end
				fetch(world, "fetch_sequential", { temperature = temperature })
				world.infer.answer({ status = 500 })
				helpers.assert_eq(sent(world.infer)[2], { case[2], RETRY_TOKENS })
				fetch(world, "fetch_parallel", { temperature = temperature })
				world.candidate1.answer({ status = 500 })
				helpers.assert_eq(sent(world.candidate1)[2], { case[2], RETRY_TOKENS })
			end)
		end
	end)

	helpers.it("read a text token budget as a number", function()
		World.run(nil, function(world)
			for index, strategy in ipairs({ "fetch_sequential", "fetch_parallel" }) do
				fetch(world, strategy, { tokens = "8" })
				local client = index == 1 and world.infer or world.candidate1
				client.answer({ status = 500 })
				helpers.assert_eq(sent(client), { { 0.1, 8 }, { 0.1 + RETRY_STEP, RETRY_TOKENS } })
			end
		end)
	end)

	helpers.it("stop at a refused credential without a retry or another variant", function()
		for _, strategy in ipairs({ "fetch_sequential", "fetch_parallel" }) do
			World.run({ configure = function()
				require("ai.engine.api.common").is_authentication_failure = function(failure)
					return failure == nil
				end
			end }, function(world)
				local calls = fetch(world, strategy, { count = 2 })
				local first = strategy == "fetch_sequential" and world.infer or world.candidate1
				world.logs = {}
				first.answer({ status = 401 })
				helpers.assert_eq(#first.requests, 1)
				helpers.assert_true(world.logs[3].level == "warn"
					and world.logs[3].text:find("the credential was refused", 1, true) ~= nil, world.logs[3].text)
				if strategy == "fetch_parallel" then
					helpers.assert_eq(#calls.fail.calls, 0, "the other candidate is still in flight")
					world.candidate2.answer(World.chat("kept words"))
					helpers.assert_eq({ #world.candidate1.requests, #world.candidate2.requests }, { 1, 1 })
					helpers.assert_eq({ calls.ok.calls[1].final, calls.ok.calls[2].final, #calls.ok.calls },
						{ false, true, 2 })
				else
					helpers.assert_eq({ #calls.fail.calls, #calls.ok.calls }, { 1, 0 })
				end
			end)
		end
	end)

	helpers.it("run without callbacks", function()
		World.run(nil, function(world)
			for _, strategy in ipairs({ "fetch_sequential", "fetch_parallel" }) do
				for _, streaming in ipairs({ false, true }) do
					local already = #world.tasks
					fetch(world, strategy, { silent = true, partial = false, streaming = streaming })
					local client = strategy == "fetch_sequential" and world.infer or world.candidate1
					if streaming then
						finish(world.tasks[already + 1], "some words")
						fetch(world, strategy, { silent = true, partial = false, streaming = true })
						finish(world.tasks[already + 2], nil)
						client.answer({ status = 500 })
					else
						client.answer(World.chat("some words"))
						fetch(world, strategy, { silent = true, partial = false, streaming = false })
						client.answer({ status = 500 })
						client.answer({ status = 500 })
					end
					helpers.assert_eq(client.active, false)
				end
			end
			for _, line in ipairs(world.logs) do
				helpers.assert_eq(line.text:find("raised", 1, true), nil, line.text)
				helpers.assert_eq(line.text:find("Callback", 1, true), nil, line.text)
			end
		end)
	end)

	helpers.it("stream each candidate as one line-mode answer", function()
		World.run(nil, function(world)
			for index, strategy in ipairs({ "fetch_sequential", "fetch_parallel" }) do
				fetch(world, strategy, { count = 2, streaming = true })
				local handle = assert(io.open(world.payload_paths[#world.payload_paths], "rb"))
				local body = World.decode(handle:read("*a"))
				handle:close()
				helpers.assert_eq({ #world.tasks, body.messages[1].content, #body.options.stop },
					{ index == 1 and 1 or 3, "Continue 1.", 13 }, strategy)
			end
		end)
	end)

	helpers.it("send one attempt each without a readable retry policy", function()
		World.run({ configure = function()
			require("ai.engine.api.common").get_retry_policy = function() return nil, 0.5, 7 end
		end }, function(world)
			local sequential = fetch(world, "fetch_sequential")
			world.infer.answer({ status = 500 })
			local parallel = fetch(world, "fetch_parallel")
			world.candidate1.answer({ status = 500 })
			helpers.assert_eq({ #world.infer.requests, #sequential.fail.calls }, { 1, 1 })
			helpers.assert_eq({ #world.candidate1.requests, #parallel.fail.calls }, { 1, 1 })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ At once =======
-- ==========================
-- ==========================

helpers.describe("Ollama fetch_parallel", function()
	helpers.it("answers each candidate as it comes, then finishes once", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2 })
			helpers.assert_eq({ sent(world.candidate1), sent(world.candidate2), #world.infer.requests },
				{ { { 0.1, 8 } }, { { 0.2, 8 } }, 0 })
			world.expect_logs({ "debug: Sending 2 candidate(s) at once.", "debug: #1 PROMPT", "debug: #2 PROMPT" })
			world.clock = 100.2506
			world.candidate2.answer(World.chat("second words"))
			world.logs = {}
			world.clock = 100.5006
			world.candidate1.answer(World.chat("first words"))
			helpers.assert_eq(calls.ok.calls, {
				{ texts = { " second words" }, ms = 250, final = false },
				{ texts = { " second words", " first words" }, ms = 500, final = false },
				{ texts = { " second words", " first words" }, ms = 500, final = true },
			})
			helpers.assert_eq({ #calls.fail.calls, #calls.partial.calls }, { 0, 0 }, "a buffered candidate has no row")
			world.expect_logs({ "debug: HTTP", "debug: RAW", "debug: PARSED",
				"info: Résumé prédictions [concurrent]: demandées=2" })
		end)
	end)

	helpers.it("retries a failed candidate once, then hands its slot to the next variant", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2 })
			world.logs = {}
			world.candidate1.answer({ status = 500 })
			world.expect_logs({ "debug: HTTP", "error: HTTP_ERROR", "debug: Candidate 1 quick retry: tokens=13 temp=0.28",
				"debug: PROMPT" })
			world.candidate1.answer({ status = 500 })
			helpers.assert_eq(sent(world.candidate1), { { 0.1, 8 }, { 0.1 + RETRY_STEP, 13 }, { 0.4, 8 } })
			helpers.assert_eq(calls.ladder, { 1, 2, 4 })
			world.candidate1.answer({ status = 500 })
			helpers.assert_eq({ #world.candidate1.requests, #calls.fail.calls }, { 3, 0 }, "the budget of four is spent")
			world.candidate2.answer({ status = 500 })
			helpers.assert_eq({ #world.candidate2.requests, #calls.fail.calls, #calls.ok.calls }, { 1, 1, 0 })
			helpers.assert_eq(#calls.partial.calls, 0, "a buffered candidate has no row to withdraw")
		end)
	end)

	helpers.it("replaces a duplicate while attempts remain", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2 })
			world.candidate1.answer(World.chat("same words"))
			world.candidate2.answer(World.chat("same words"))
			helpers.assert_eq({ sent(world.candidate2), #world.candidate1.requests }, { { { 0.2, 8 }, { 0.3, 8 } }, 1 })
			world.candidate2.answer(World.chat("other words"))
			helpers.assert_eq(calls.ok.calls[#calls.ok.calls],
				{ texts = { " same words", " other words" }, ms = 0, final = true })
		end)
	end)

	helpers.it("streams each candidate under its own identity and withdraws a failed row", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2, streaming = true })
			helpers.assert_eq({ #world.tasks, streamed(world, 1), streamed(world, 2) }, { 2, { 0.1, 8 }, { 0.2, 8 } })
			helpers.assert_eq({ world.tasks[1].terminations, world.api.migration_idle() }, { 0, false })
			world.tasks[2].on_chunk(world.tasks[2], World.record("second", false), "")
			world.tasks[1].on_chunk(world.tasks[1], World.record("first", false), "")
			finish(world.tasks[1], nil)
			finish(world.tasks[2], " words")
			local rows = {}
			for index, call in ipairs(calls.partial.calls) do rows[index] = { call[1], call[2] } end
			helpers.assert_eq(rows, {
				{ "second", { concurrent = true, slot = 2 } }, { "first", { concurrent = true, slot = 1 } },
				{ false, { concurrent = true, slot = 1 } }, { "second words", { concurrent = true, slot = 2 } },
				{ true, { concurrent = true, slot = 2 } },
			})
			helpers.assert_true(rows[1][2] == rows[4][2] and rows[4][2] == rows[5][2], "one identity per stream")
			helpers.assert_eq({ sent(world.candidate1), #world.tasks }, { { { 0.1 + RETRY_STEP, 13 } }, 2 },
				"the retry is buffered")
			world.candidate1.answer(World.chat("first words"))
			helpers.assert_eq({ #calls.partial.calls, calls.ok.calls[#calls.ok.calls].final }, { 5, true })
		end)
	end)

	helpers.it("streams without a partial receiver", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { streaming = true, partial = "none" })
			world.tasks[1].on_chunk(world.tasks[1], World.record("first", false), "")
			finish(world.tasks[1], " words")
			helpers.assert_eq(calls.ok.calls[1].texts, { " first words" })
			for _, line in ipairs(world.logs) do
				helpers.assert_eq(line.text:find("on_partial", 1, true), nil, line.text)
			end
		end)
	end)

	helpers.it("silences the whole group once the request identifier changed", function()
		World.run(nil, function(world)
			local id = 1
			local function current() return id end
			local calls = fetch(world, "fetch_parallel", { count = 2, id = current })
			world.candidate1.answer(World.chat("first words"))
			helpers.assert_eq(#calls.ok.calls, 1)
			id = 2
			world.candidate2.answer({ status = 500 })
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, #world.candidate2.requests }, { 1, 0, 1 })
			local late = fetch(world, "fetch_parallel", { id = current })
			id = 3
			world.candidate1.answer(World.chat("late words"))
			helpers.assert_eq({ #late.ok.calls, #late.fail.calls }, { 0, 0 })
			local unnamed = nil
			local free = fetch(world, "fetch_parallel", { id = function() return unnamed end })
			unnamed = 4
			world.candidate1.answer(World.chat("free words"))
			helpers.assert_eq(#free.ok.calls, 2, "a request without an initial identifier is not fenced")
		end)
	end)

	helpers.it("cancels every candidate, streamed or buffered", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2, streaming = true })
			finish(world.tasks[1], nil)
			helpers.assert_eq(world.candidate1.active, true)
			world.logs = {}
			helpers.assert_eq(world.api.cancel_streaming(), true)
			helpers.assert_eq({ world.tasks[2].terminations, world.candidate1.cancels }, { 1, 1 })
			world.expect_logs({ "debug: 1 Ollama candidate stream(s) cancelled." })
			finish(world.tasks[2], "late")
			world.candidate1.answer(World.chat("late"))
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls }, { 0, 0 })
			helpers.assert_eq(world.api.cancel_streaming(), true)
			helpers.assert_eq(world.candidate1.cancels, 1, "an idle owner is left alone")
		end)
	end)

	helpers.it("accepts a pending HTTP revocation and refuses any other", function()
		World.run(nil, function(world)
			fetch(world, "fetch_parallel")
			local outcomes = {
				{ function() return false, "pending" end, true, {} },
				{ function() return false, "busy" end, false, { "error: candidate 1 request cancellation refused: false" } },
				{ function() error("native") end, false, { "error: candidate 1 request cancellation refused: " } },
				{ function() return true end, true, {} },
			}
			for _, outcome in ipairs(outcomes) do
				world.candidate1.active = true
				world.candidate1.on_cancel = outcome[1]
				world.logs = {}
				helpers.assert_eq(world.api.cancel_streaming(), outcome[2])
				world.expect_logs(outcome[3])
			end
		end)
	end)

	helpers.it("sends nothing while a previous candidate cannot be stopped", function()
		World.run(nil, function(world)
			fetch(world, "fetch_parallel", { count = 2, streaming = true })
			world.tasks[1].on_terminate = function() return true, "pending" end
			world.logs = {}
			local calls = fetch(world, "fetch_parallel", { count = 2, streaming = true })
			helpers.assert_eq({ #calls.fail.calls, #world.tasks, #calls.ladder }, { 1, 2, 0 })
			world.expect_logs({ "error: candidate stream cancellation remains unsettled; retained for retry: pending",
				"debug: 2 Ollama candidate stream(s) cancelled.", "error: Cannot send the candidates" })
			helpers.assert_eq(world.tasks[2].terminations, 1)
			fetch(world, "fetch_parallel", { silent = true })
			helpers.assert_eq({ #world.tasks, world.tasks[2].terminations }, { 2, 1 }, "a released candidate is not stopped twice")
			world.logs = {}
			fetch(world, "fetch_sequential", { streaming = true })
			helpers.assert_eq(#world.tasks, 2, "a single stream waits for the candidates too")
			world.tasks[1].on_terminate = nil
			fetch(world, "fetch_sequential", { streaming = true })
			helpers.assert_eq(#world.tasks, 3)
		end)
	end)

	helpers.it("keeps a candidate released by its own completion while others are stopped", function()
		World.run(nil, function(world)
			fetch(world, "fetch_parallel", { count = 2, streaming = true })
			for index, task in ipairs(world.tasks) do
				local other = world.tasks[3 - index]
				task.on_terminate = function()
					finish(other, "x")
					finish(task, "x")
					return false
				end
			end
			world.logs = {}
			helpers.assert_eq(world.api.cancel_streaming(), true)
			helpers.assert_eq(world.tasks[1].terminations + world.tasks[2].terminations, 1)
			world.expect_logs({ "debug: superseded", "debug: superseded", "debug: 2 Ollama candidate stream(s) cancelled." })
		end)
	end)

	helpers.it("fails only the candidate whose start was refused", function()
		for _, settles in ipairs({ true, false }) do
			World.run({ on_spawn = function(task)
				if task.args[#task.args] and not task.spared then
					task.on_start = function() return false end
					if not settles then task.on_terminate = function() return true, "pending" end end
				end
				return task
			end }, function(world)
				local spawn_refused = world.on_spawn
				world.on_spawn = function(task)
					if #world.tasks == 1 then return spawn_refused(task) end
					return task
				end
				local calls = fetch(world, "fetch_parallel", { count = 2, streaming = true })
				helpers.assert_eq({ #world.tasks, world.tasks[1].terminations, world.tasks[2].terminations }, { 2, 1, 0 })
				helpers.assert_eq(world.tasks[1].on_chunk(world.tasks[1], World.record("x", false), ""), false)
				finish(world.tasks[2], "second words")
				helpers.assert_eq(calls.ok.calls[1].texts, { " second words" }, "its sibling still answers")
				helpers.assert_eq(sent(world.candidate1), { { 0.1 + RETRY_STEP, 13 } })
				world.candidate1.answer(World.chat("first words"))
				helpers.assert_eq(calls.ok.calls[#calls.ok.calls].final, true)
				world.candidate1.active = false
				helpers.assert_eq(world.api.migration_idle(), settles)
				if not settles then
					finish(world.tasks[1], "late words")
					helpers.assert_eq({ world.api.migration_idle(), #calls.ok.calls }, { true, 3 })
				end
			end)
		end
	end)

	helpers.it("starts no further candidate once a launch cancelled the group", function()
		World.run(nil, function(world)
			world.on_spawn = function(task)
				task.on_start = function()
					world.api.cancel_streaming()
					return true
				end
				return task
			end
			local calls = fetch(world, "fetch_parallel", { count = 3, streaming = true })
			helpers.assert_eq({ #world.tasks, #calls.ladder, #calls.fail.calls, #calls.ok.calls }, { 1, 1, 0, 0 })
		end)
	end)

	helpers.it("fails a candidate whose temperature read cancelled its group, without spawning", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { streaming = true, temperature = function()
				world.api.cancel_streaming()
				return 0.1
			end })
			helpers.assert_eq({ #world.tasks, #world.payload_paths, #calls.fail.calls }, { 0, 0, 0 })
		end)
	end)

	helpers.it("finishes candidates that all answered during their launch", function()
		World.run(nil, function(world)
			world.on_spawn = function(task)
				task.on_start = function() finish(task, "words " .. #world.tasks); return true end
				return task
			end
			local calls = fetch(world, "fetch_parallel", { count = 2, streaming = true })
			helpers.assert_eq(#calls.ok.calls, 3)
			helpers.assert_eq(calls.ok.calls[3], { texts = { " words 1", " words 2" }, ms = 0, final = true })
			helpers.assert_eq(#world.tasks, 2)
		end)
	end)

	helpers.it("keeps a replaced group silent in front of its successor", function()
		World.run(nil, function(world)
			local first = fetch(world, "fetch_parallel")
			local second = fetch(world, "fetch_parallel")
			world.candidate1.requests[1].callback(World.chat("old words"))
			helpers.assert_eq({ #first.ok.calls, #first.fail.calls, #second.ok.calls }, { 0, 0, 0 })
			world.candidate1.answer(World.chat("new words"))
			helpers.assert_eq({ #first.ok.calls, second.ok.calls[1].texts }, { 0, { " new words" } })
		end)
	end)

	helpers.it("counts a native answer repeated for one attempt once", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 2 })
			local request = world.candidate1.requests[1]
			request.callback(World.chat("first words"))
			request.callback(World.chat("repeated words"))
			request.callback({ status = 500 })
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, #world.candidate1.requests }, { 1, 0, 1 })
			request = world.candidate2.requests[1]
			request.callback({ status = 500 })
			request.callback({ status = 500 })
			request.callback(World.chat("repeated words"))
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls }, { 1, 0 })
			helpers.assert_eq(sent(world.candidate2), { { 0.2, 8 }, { 0.2 + RETRY_STEP, 13 } }, "one retry")
		end)
	end)

	helpers.it("fails when the only candidate meets a refused credential", function()
		World.run({ configure = function()
			require("ai.engine.api.common").is_authentication_failure = function(failure) return failure == nil end
		end }, function(world)
			local calls = fetch(world, "fetch_parallel")
			world.candidate1.answer({ status = 401 })
			helpers.assert_eq({ #calls.fail.calls, #calls.ok.calls, #world.candidate1.requests }, { 1, 0, 1 })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ One after another =======
-- ====================================
-- ====================================

helpers.describe("Ollama fetch_sequential", function()
	helpers.it("sends each variant after the previous answer, then finishes", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { count = 2 })
			helpers.assert_eq(#world.infer.requests, 1)
			world.clock = 100.2506
			world.infer.answer(World.chat("first words"))
			helpers.assert_eq(sent(world.infer), { { 0.1, 8 }, { 0.2, 8 } })
			world.logs = {}
			world.clock = 100.5006
			world.infer.answer(World.chat("second words"))
			helpers.assert_eq(calls.ok.calls, {
				{ texts = { " first words" }, ms = 250, final = false },
				{ texts = { " first words", " second words" }, ms = 500, final = false },
				{ texts = { " first words", " second words" }, ms = 500, final = true },
			})
			helpers.assert_eq({ #calls.fail.calls, #calls.partial.calls }, { 0, 0 })
			world.expect_logs({ "debug: HTTP", "debug: RAW", "debug: PARSED",
				"info: Résumé prédictions [sequential]: demandées=2" })
		end)
	end)

	helpers.it("retries a failed variant once inside the attempt budget", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { count = 2 })
			world.logs = {}
			world.infer.answer({ status = 500 })
			world.expect_logs({ "debug: HTTP", "error: HTTP_ERROR", "debug: Variant 1/4 quick retry: tokens=13 temp=0.28",
				"debug: PROMPT" })
			world.infer.answer({ status = 500 })
			world.infer.answer({ status = 500 })
			world.infer.answer(World.chat("last words"))
			helpers.assert_eq(sent(world.infer), { { 0.1, 8 }, { 0.1 + RETRY_STEP, 13 }, { 0.3, 8 }, { 0.3 + RETRY_STEP, 13 } })
			helpers.assert_eq({ calls.ok.calls[1].final, calls.ok.calls[2].final, #calls.ok.calls, #calls.fail.calls },
				{ false, true, 2, 0 })
		end)
	end)

	helpers.it("sends no retry past the budget", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { count = 2 })
			world.infer.answer({ status = 500 })
			world.infer.answer(World.chat("same words"))
			world.infer.answer(World.chat("same words"))
			world.infer.answer({ status = 500 })
			helpers.assert_eq({ #world.infer.requests, calls.ok.calls[#calls.ok.calls].final }, { 4, true })
			helpers.assert_eq(calls.ok.calls[#calls.ok.calls].texts, { " same words" })
		end)
	end)

	helpers.it("streams each variant under a fresh identity and withdraws a failed one", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { count = 2, streaming = true })
			helpers.assert_eq(#world.tasks, 1)
			world.tasks[1].on_chunk(world.tasks[1], World.record("first", false), "")
			finish(world.tasks[1], " words")
			helpers.assert_eq(#world.tasks, 2)
			world.tasks[2].on_chunk(world.tasks[2], World.record("second", false), "")
			finish(world.tasks[2], nil)
			local rows = calls.partial.calls
			helpers.assert_eq({ rows[1][1], rows[2][1], rows[3][1], rows[4][1], #rows },
				{ "first", "first words", "second", false, 4 })
			helpers.assert_true(type(rows[1][2]) == "table" and rows[1][2] == rows[2][2])
			helpers.assert_true(rows[3][2] ~= rows[1][2] and rows[3][2] == rows[4][2])
			helpers.assert_eq({ #world.tasks, sent(world.infer) }, { 2, { { 0.2 + RETRY_STEP, 13 } } },
				"the retry is buffered")
			world.infer.answer({ status = 500 })
			helpers.assert_eq(#calls.partial.calls, 4, "a buffered retry has no row to withdraw")
		end)
	end)

	helpers.it("streams without a partial receiver", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { streaming = true, partial = "none" })
			finish(world.tasks[1], "some words")
			fetch(world, "fetch_sequential", { streaming = true, partial = "none" })
			finish(world.tasks[2], nil)
			helpers.assert_eq(calls.ok.calls[1].texts, { " some words" })
			for _, line in ipairs(world.logs) do
				helpers.assert_eq(line.text:find("on_partial", 1, true), nil, line.text)
			end
		end)
	end)

	helpers.it("stops once the request identifier changed", function()
		World.run(nil, function(world)
			local id = 1
			local function current() return id end
			local calls = fetch(world, "fetch_sequential", { count = 2, id = current })
			world.logs = {}
			id = 2
			world.infer.answer(World.chat("late words"))
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, #world.infer.requests }, { 0, 0, 1 })
			world.expect_logs({ "debug: HTTP", "debug: RAW", "debug: PARSED",
				"debug: Request batch cancelled: ID changed from 1 to 2 at step 2/4" })
			local failing = fetch(world, "fetch_sequential", { id = current })
			id = 3
			world.infer.answer({ status = 500 })
			helpers.assert_eq({ #failing.fail.calls, #world.infer.requests }, { 0, 2 }, "no retry for a gone request")
			local reads = 0
			local early = fetch(world, "fetch_sequential", { id = function() reads = reads + 1; return reads end })
			helpers.assert_eq({ #world.infer.requests, #early.fail.calls, reads }, { 2, 0, 2 })
			local unnamed = nil
			local free = fetch(world, "fetch_sequential", { id = function() return unnamed end })
			unnamed = 4
			world.infer.answer(World.chat("free words"))
			helpers.assert_eq(#free.ok.calls, 2)
		end)
	end)

	helpers.it("ends a request whose identifier changes between a result and the next variant", function()
		World.run(nil, function(world)
			local id = 1
			local delivered = 0
			world.api.fetch_sequential("typed context", "context", "m", 0.1, 8, 2, { system = "x" },
				function() delivered = delivered + 1; id = 2 end, nil, function() return id end, false, nil,
				function() return 0.1 end)
			world.infer.answer(World.chat("first words"))
			helpers.assert_eq({ delivered, #world.infer.requests }, { 1, 1 })
		end)
	end)

	helpers.it("announces no end for a request replaced by its last result", function()
		World.run(nil, function(world)
			local id, finals = 1, {}
			world.api.fetch_sequential("typed context", "context", "m", 0.1, 8, 1, { system = "x" },
				function(_, _, final) finals[#finals + 1] = final; id = 2 end, nil, function() return id end, false, nil,
				function() return 0.1 end)
			world.infer.answer(World.chat("first words"))
			helpers.assert_eq(finals, { false })
		end)
	end)
end)
