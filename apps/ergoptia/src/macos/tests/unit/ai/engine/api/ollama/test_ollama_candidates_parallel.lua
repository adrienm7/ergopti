--- tests/unit/ai/engine/api/ollama/test_ollama_candidates_parallel.lua

--- ==============================================================================
--- MODULE: Ollama Parallel Candidates
--- DESCRIPTION:
--- Pins the partial rows and the cancellation when every candidate is sent at
--- once.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_candidates_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_candidates_fixture")

local fetch = Fixture.fetch
local sent = Fixture.sent
local streamed = Fixture.streamed
local finish = Fixture.finish

local RETRY_STEP = 0.18





-- ==========================
-- ==========================
-- ======= 1/ At once =======
-- ==========================
-- ==========================

helpers.describe("Ollama fetch_parallel delivery and retries", function()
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
end)

helpers.describe("Ollama fetch_parallel cancellation", function()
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
end)

helpers.describe("Ollama fetch_parallel refused stops and starts", function()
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
end)

helpers.describe("Ollama fetch_parallel launch interruptions", function()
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
