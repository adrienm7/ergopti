--- tests/unit/ai/engine/api/ollama/test_ollama_late_candidates.lua

--- ==============================================================================
--- MODULE: Ollama Candidate Identity
--- DESCRIPTION:
--- Pins that an answer counts once and only for the request that asked it: a
--- repeated native answer, a candidate of a replaced group, a stream whose
--- start was refused, and an answer that arrives inside another one's delivery.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Runs one strategy and returns its recorders.
--- @param world table
--- @param strategy string "fetch_parallel" or "fetch_sequential".
--- @param request table { count, streaming, id, partial } of the request.
--- @return table calls { ok, fail } with the texts of each delivery.
local function fetch(world, strategy, request)
	local calls = { ok = {}, fail = World.recorder() }
	world.api[strategy]("typed context", "context", "llama3:1b", 0.9, 8, request.count, { system = "Give {n}." },
		function(results, _, final)
			local texts = {}
			for index, result in ipairs(results) do texts[index] = result.nw end
			calls.ok[#calls.ok + 1] = { texts = texts, final = final }
		end, calls.fail.fn, request.id, request.streaming, request.partial, function(index) return index / 10 end)
	return calls
end

--- Ends one stream with a whole answer.
--- @param task table
--- @param text string
local function finish(task, text)
	task.settled = true
	task.on_done(0, World.record(text, true), "")
end





-- ===================================
-- ===================================
-- ======= 1/ Repeated answers =======
-- ===================================
-- ===================================

helpers.describe("Ollama repeated answers", function()
	helpers.it("count one candidate once, answered or failed", function()
		for _, answer in ipairs({ World.chat("first words"), { status = 500 } }) do
			World.run(nil, function(world)
				local calls = fetch(world, "fetch_parallel", { count = 2 })
				world.candidate1.answer(answer, 1)
				local delivered, sent = #calls.ok, #world.candidate1.requests
				world.candidate1.answer(answer, 1)
				helpers.assert_eq({ #calls.ok, #world.candidate1.requests, #calls.fail.calls }, { delivered, sent, 0 },
					"the other candidate is still in flight")
				world.candidate2.answer(World.chat("second words"))
				if delivered == 1 then
					helpers.assert_eq(calls.ok[#calls.ok], { texts = { " first words", " second words" }, final = true })
				end
			end)
		end
	end)

	helpers.it("never exceed the requested count of a sequence", function()
		World.run(nil, function(world)
			local calls = fetch(world, "fetch_sequential", { count = 1 })
			world.infer.answer(World.chat("first words"), 1)
			world.infer.answer(World.chat("other words"), 1)
			for _, delivery in ipairs(calls.ok) do
				helpers.assert_eq(delivery.texts, { " first words" })
			end
			helpers.assert_eq(#world.infer.requests, 1)
		end)
	end)

	helpers.it("never exceed the requested count when an answer arrives inside another", function()
		World.run(nil, function(world)
			local calls
			local nested = false
			calls = fetch(world, "fetch_parallel", { count = 2, streaming = true, partial = function(text)
				if text == true and not nested then
					nested = true
					finish(world.tasks[2], "second words")
				end
			end })
			finish(world.tasks[1], "first words")
			helpers.assert_eq({ nested, #world.tasks }, { true, 3 }, "the free slot already asked its next variant")
			finish(world.tasks[3], "third words")
			helpers.assert_eq(calls.ok[#calls.ok], { texts = { " second words", " first words" }, final = true })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Replaced requests =======
-- ====================================
-- ====================================

helpers.describe("Ollama replaced requests", function()
	helpers.it("keeps a replaced group silent, buffered or streamed", function()
		for _, streaming in ipairs({ false, true }) do
			World.run(nil, function(world)
				local first = fetch(world, "fetch_parallel", { count = 1, streaming = streaming })
				local second = fetch(world, "fetch_parallel", { count = 1, streaming = streaming })
				if streaming then
					helpers.assert_eq(world.tasks[1].on_chunk(world.tasks[1], World.record("x", false), ""), false)
					finish(world.tasks[1], "old words")
					finish(world.tasks[2], "new words")
				else
					world.candidate1.answer(World.chat("old words"), 1)
					world.candidate1.answer(World.chat("new words"), 2)
				end
				helpers.assert_eq({ #first.ok, #first.fail.calls }, { 0, 0 })
				helpers.assert_eq(second.ok[#second.ok], { texts = { " new words" }, final = true })
			end)
		end
	end)

	helpers.it("keeps a stream silent after its refused start, settled or not", function()
		for _, settled in ipairs({ true, false }) do
			World.run(nil, function(world)
				world.on_spawn = function(task)
					world.on_spawn = nil
					task.on_start = function() task.settled = settled; return false end
					return task
				end
				local calls = { ok = World.recorder(), fail = World.recorder(), partial = World.recorder() }
				local function stream()
					world.api.fetch_batch("typed context", "context", "m", 0.4, 8, 1, { system = "x" }, calls.ok.fn,
						calls.fail.fn, nil, true, calls.partial.fn)
				end
				stream()
				helpers.assert_eq(#calls.fail.calls, 1)
				local refused = world.tasks[1]
				local line = World.record("ghost", false)
				helpers.assert_eq(refused.on_chunk(refused, line, ""), false, "after the refusal")
				stream()
				helpers.assert_eq(#world.tasks, 2)
				helpers.assert_eq(refused.on_chunk(refused, line, ""), false, "after its successor")
				helpers.assert_eq(#calls.partial.calls, 0)
			end)
		end
	end)

	helpers.it("leaves the stream started inside a refused start alone", function()
		World.run(nil, function(world)
			local ok, partial = World.recorder(), World.recorder()
			local function stream()
				world.api.fetch_batch("typed context", "context", "m", 0.4, 8, 1, { system = "x" }, ok.fn, nil, nil, true,
					partial.fn)
			end
			world.on_spawn = function(task)
				world.on_spawn = nil
				task.on_start = function() stream(); return false end
				return task
			end
			stream()
			helpers.assert_eq({ #world.tasks, world.tasks[2].terminations, world.api.migration_idle() }, { 2, 0, false })
			helpers.assert_eq(world.tasks[2].on_chunk(world.tasks[2], World.record("new ", false), ""), true)
			finish(world.tasks[2], "words")
			helpers.assert_eq({ #ok.calls, partial.calls[1][1], partial.calls[2][1] }, { 1, "new ", "new words" })
		end)
	end)
end)

helpers.describe("Ollama silenced and refused candidates", function()
	helpers.it("silences a finished stream and a group in flight once a single stream starts", function()
		World.run(nil, function(world)
			local partial = World.recorder()
			local function stream()
				world.api.fetch_batch("typed context", "context", "m", 0.4, 8, 1, { system = "x" }, nil, nil, nil, true,
					partial.fn)
			end
			stream()
			finish(world.tasks[1], "old words")
			local group = fetch(world, "fetch_parallel", { count = 1 })
			stream()
			helpers.assert_eq(world.tasks[1].on_chunk(world.tasks[1], World.record("late", false), ""), false)
			world.candidate1.answer(World.chat("late words"))
			helpers.assert_eq({ #group.ok, #group.fail.calls, #partial.calls }, { 0, 0, 1 })
			finish(world.tasks[2], "new words")
			stream()
			helpers.assert_eq(world.tasks[2].on_chunk(world.tasks[2], World.record("late", false), ""), false)
		end)
	end)

	helpers.it("reports no row for a buffered candidate that failed", function()
		World.run(nil, function(world)
			local partial = World.recorder()
			local calls = fetch(world, "fetch_parallel", { count = 1, partial = partial.fn })
			world.candidate1.answer({ status = 500 })
			world.candidate1.answer({ status = 500 })
			helpers.assert_eq({ #partial.calls, #calls.fail.calls }, { 0, 1 })
		end)
	end)

	helpers.it("streams a candidate for a single answer in line mode", function()
		World.run(nil, function(world)
			fetch(world, "fetch_parallel", { count = 2, streaming = true })
			for _, path in ipairs(world.payload_paths) do
				local handle = assert(io.open(path, "rb"))
				local body = World.decode(handle:read("*a"))
				handle:close()
				helpers.assert_eq({ body.messages[1].content, #body.options.stop }, { "Give 1.", 13 })
			end
		end)
	end)

	helpers.it("fails a lone candidate at once when its credential is refused", function()
		World.run({ configure = function()
			require("ai.engine.api.common").is_authentication_failure = function(failure) return failure == nil end
		end }, function(world)
			local calls = fetch(world, "fetch_parallel", { count = 1 })
			world.candidate1.answer({ status = 401 })
			helpers.assert_eq({ #calls.ok, #calls.fail.calls, #world.candidate1.requests }, { 0, 1, 1 })
		end)
	end)

	helpers.it("names the step past the budget when a refused credential is also outdated", function()
		World.run({ configure = function()
			require("ai.engine.api.common").is_authentication_failure = function(failure) return failure == nil end
		end }, function(world)
			local id = 1
			local calls = fetch(world, "fetch_sequential", { count = 2, id = function() return id end })
			world.logs = {}
			id = 2
			world.infer.answer({ status = 401 })
			world.expect_logs({ "debug: HTTP", "error: HTTP_ERROR", "warn: Variant 1/4 stopped: the credential was refused",
				"debug: Request batch cancelled: ID changed from 1 to 2 at step 5/4" })
			helpers.assert_eq({ #calls.ok, #calls.fail.calls, #world.infer.requests }, { 0, 0, 1 })
		end)
	end)
end)
