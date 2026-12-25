--- tests/unit/ai/engine/api/ollama/test_ollama_streams.lua

--- ==============================================================================
--- MODULE: Ollama Streamed Requests
--- DESCRIPTION:
--- Pins the curl command a streamed request spawns, how its NDJSON records
--- become predictions, and who owns the task and its payload after a failure.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_streams_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_streams_fixture")

local stream = Fixture.stream
local payload_exists = Fixture.payload_exists
local finish = Fixture.finish
local assert_failed = Fixture.assert_failed





-- ==================================
-- ==================================
-- ======= 1/ Accepted stream =======
-- ==================================
-- ==================================

helpers.describe("Ollama streamed request", function()
	helpers.it("spawns curl on the exact payload file and publishes each token then the answer", function()
		World.run(nil, function(world)
			local calls = stream(world)
			helpers.assert_eq(#world.tasks, 1)
			local task = world.tasks[1]
			local path = world.payload_paths[1]
			helpers.assert_eq(task.program, "/usr/bin/curl")
			helpers.assert_eq(task.args, { "-s", "-N", "-X", "POST", "-H", "Content-Type: application/json",
				"--connect-timeout", tostring(5000 / 1000), "--max-time", tostring(180000 / 1000),
				"--data-binary", "@" .. path, World.ORIGIN .. "/api/chat" })
			local handle = assert(io.open(path, "rb"))
			local payload = World.decode(handle:read("*a"))
			handle:close()
			helpers.assert_eq({ payload.model, payload.stream, payload.think, payload.keep_alive },
				{ "llama3:1b", true, false, "30m" })
			helpers.assert_eq(payload.messages,
				{ { role = "system", content = "Continue." }, { role = "user", content = "typed context" } })
			helpers.assert_eq({ payload.options.temperature, payload.options.num_predict, payload.options.thinking_budget },
				{ 0.4, 8, 0 })
			helpers.assert_eq(#payload.options.stop, 13, "one prediction streams in line mode")
			world.expect_logs({ "debug: [llama3:1b] #1 STREAM_PROMPT (13 chars) -> typed context",
				"debug: STREAM task started" })
			helpers.assert_eq(world.api.migration_idle(), false, "the stream is owned")

			local first = World.record("and ", false)
			helpers.assert_eq(task.on_chunk(task, first:sub(1, 9), ""), true)
			helpers.assert_eq(#calls.partial.calls, 0, "a cut record waits for its end")
			helpers.assert_eq(task.on_chunk(task, first:sub(10) .. "\n" .. World.record("", false), ""), true)
			helpers.assert_eq(task.on_chunk(task, "", ""), true)
			helpers.assert_eq(#calls.partial.calls, 1, "an empty token publishes nothing")
			task.on_chunk(task, World.record("more", false) .. World.record("", true), "")
			helpers.assert_eq({ calls.partial.calls[1][1], calls.partial.calls[2][1], #calls.partial.calls },
				{ "and ", "and more", 2 })
			helpers.assert_eq(payload_exists(world, 1), true)

			world.clock = 102.5006
			finish(task, 0, "", "")
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls }, { 1, 0 })
			local results, ms, final = table.unpack(calls.ok.calls[1], 1, 3)
			helpers.assert_eq({ #results, results[1].nw, ms, final }, { 1, " and more", 2500, true })
			helpers.assert_eq(payload_exists(world, 1), false, "the payload leaves with its curl")
			helpers.assert_eq(world.api.migration_idle(), true)
			helpers.assert_eq(#world.metrics, 1)
			helpers.assert_eq({ world.metrics[1][1], world.metrics[1][2], world.metrics[1][3] == results,
				world.metrics[1][4] }, { "ok", "typed context", true, nil })
			helpers.assert_eq(world.metrics[1][5], { backend = "ollama", model = "llama3:1b",
				system_prompt = "Continue.", user_prompt = "typed context" })
			world.expect_logs({ "debug: STREAM_DONE (2500ms) -> and more", "debug: STREAM: 1 result(s).", "info: [batch]" })
		end)
	end)

	helpers.it("reads the last record from the remaining output, with or without its newline", function()
		World.run(nil, function(world)
			local calls = stream(world)
			world.tasks[1].on_chunk(world.tasks[1], World.record("one", false), "")
			finish(world.tasks[1], 0, World.record(" two", false) .. World.record("", true):sub(1, -2), "")
			helpers.assert_eq(calls.ok.calls[1][1][1].nw, " one two")
			local spaced = stream(world)
			world.tasks[2].on_chunk(world.tasks[2], World.record("one", true), "")
			finish(world.tasks[2], 0, " \t\n  ", "")
			helpers.assert_eq(#spaced.ok.calls, 1, "a blank line is no record")
		end)
	end)

	helpers.it("parses a streamed batch up to its count, without the one-by-one reveal", function()
		World.run(nil, function(world)
			local calls = stream(world, { count = 2, profile = { system = "x", batch = true } })
			world.tasks[1].on_chunk(world.tasks[1], World.record("one\n===\none\n===\ntwo\n===\nthree", true), "")
			finish(world.tasks[1], 0, "", "")
			local results = calls.ok.calls[1][1]
			helpers.assert_eq({ #results, results[1].nw, results[2].nw, #world.reveals }, { 2, " one", " two", 0 })
			helpers.assert_true(world.logs[#world.logs].text:find("demandées=2, candidates=3, doublons=1, retenues=2", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("Ollama streamed request logs and payload", function()
	helpers.it("truncates the logged prompt and answer to 250 bytes", function()
		World.run(nil, function(world)
			local text = string.rep("a", 249) .. "bZ"
			stream(world, { full = text })
			helpers.assert_true(world.logs[1].text:sub(-251) == " " .. string.rep("a", 249) .. "b", world.logs[1].text)
			world.logs = {}
			world.tasks[1].on_chunk(world.tasks[1], World.record(text, true), "")
			finish(world.tasks[1], 0, "", "")
			helpers.assert_true(world.logs[1].text:sub(-251) == " " .. string.rep("a", 249) .. "b", world.logs[1].text)
		end)
	end)

	helpers.it("streams without callbacks or a metrics engine", function()
		World.run({ configure = function(loaded) loaded["metrics.engine"] = {} end }, function(world)
			stream(world, { silent = true })
			world.tasks[1].on_chunk(world.tasks[1], World.record("one", true), "")
			finish(world.tasks[1], 0, "", "")
			helpers.assert_eq(world.api.migration_idle(), true)
			world.expect_logs({ "debug: STREAM_PROMPT", "debug: started", "debug: STREAM_DONE", "debug: 1 result(s)",
				"info: [batch]" })
		end)
	end)

	helpers.it("removes the payload after curl's own ceiling when no completion came", function()
		World.run(nil, function(world)
			stream(world)
			helpers.assert_eq({ #world.timers, world.timers[1].delay }, { 1, 190 })
			world.tasks[1].settled = true
			world.fire()
			helpers.assert_eq(payload_exists(world, 1), false)
		end)
	end)

	helpers.it("reports a cleanup timer that did not commit, and keeps streaming", function()
		for _, refuse in ipairs({ function() return nil, false end, function() error("no timer") end }) do
			World.run({ on_after = refuse }, function(world)
				local calls = stream(world)
				world.expect_logs({ "debug: STREAM_PROMPT", "debug: started", "error: cleanup timer did not commit" })
				world.tasks[1].on_chunk(world.tasks[1], World.record("one", true), "")
				finish(world.tasks[1], 0, "", "")
				helpers.assert_eq(#calls.ok.calls, 1)
			end)
		end
	end)

	helpers.it("keeps the payload of a curl that still runs when the cleanup timer fires", function()
		World.run(nil, function(world)
			stream(world)
			world.fire()
			helpers.assert_eq(payload_exists(world, 1), true, "curl may still read it")
			finish(world.tasks[1], 0, World.record("one", true), "")
			helpers.assert_eq(payload_exists(world, 1), false)
		end)
	end)

	helpers.it("refuses a late chunk of a finished stream once its successor started", function()
		World.run(nil, function(world)
			local first = stream(world)
			finish(world.tasks[1], 0, World.record("one", true), "")
			local published = #first.partial.calls
			local second = stream(world)
			helpers.assert_eq(world.tasks[1].on_chunk(world.tasks[1], World.record("late", false), ""), false)
			helpers.assert_eq({ #first.partial.calls, #second.partial.calls }, { published, 0 })
			helpers.assert_eq(world.tasks[2].on_chunk(world.tasks[2], World.record("two", false), ""), true)
		end)
	end)

	helpers.it("answers when the metrics engine cannot be loaded", function()
		World.run({ configure = function(loaded)
			loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function() error("no metrics engine") end
		end }, function(world)
			package.preload["metrics.engine"] = nil
			local calls = stream(world)
			finish(world.tasks[1], 0, World.record("one", true), "")
			helpers.assert_eq(#calls.ok.calls, 1)
		end)
	end)
end)

helpers.describe("Ollama streamed single prediction", function()
	helpers.it("reads one prediction from a stream of a profile that is not a batch", function()
		World.run(nil, function(world)
			local calls = stream(world, { count = 2 })
			finish(world.tasks[1], 0, World.record("one\n===\ntwo", true), "")
			helpers.assert_eq({ #calls.ok.calls, #calls.ok.calls[1][1] }, { 1, 1 })
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Failed completions =======
-- =====================================
-- =====================================

helpers.describe("Ollama failed stream", function()
	helpers.it("discards partial output on every transport or protocol failure", function()
		local whole = World.record("one", true)
		local protocol = { "warn: provider or protocol failure" }
		local cases = {
			{ name = "exit code", chunks = { whole }, code = 28, stderr = string.rep("e", 200) .. "Z",
				logs = { "error: transport failed (exit=28, stderr=" .. string.rep("e", 200) .. ")" } },
			{ name = "exit code without stderr", chunks = { whole }, code = 1, logs = { "error: (exit=1, stderr=)" } },
			{ name = "undecodable chunk", chunks = { World.record("a", false), false, whole }, logs = protocol, partials = 1 },
			{ name = "undecodable rest", chunks = { whole }, rest = false, logs = protocol, partials = 1 },
			{ name = "no end record", chunks = { World.record("one", false) }, logs = protocol, partials = 1 },
			{ name = "record after the end", chunks = { whole, World.record("two", true) }, logs = protocol, partials = 1 },
			{ name = "error record", chunks = { '{"error":"boom","done":true}\n', whole }, logs = protocol, partials = 0 },
			{ name = "missing done", chunks = { '{"message":{"content":"x"}}\n', whole }, logs = protocol, partials = 0 },
			{ name = "text done", chunks = { '{"message":{"content":"x"},"done":"true"}\n' }, logs = protocol, partials = 0 },
			{ name = "not JSON", chunks = { "garbage\n", whole }, logs = protocol, partials = 0 },
			{ name = "no text", chunks = { '{"done":false}\n{"message":{"content":3},"done":true}\n' },
				logs = { "warn: empty accumulation" }, partials = 0 },
			{ name = "nothing parsed", chunks = { World.record("<think>x</think>", true) },
				logs = { "debug: STREAM_DONE (0ms)", "debug: parse yielded 0 result(s)" }, partials = 1 },
		}
		for _, case in ipairs(cases) do
			for _, silent in ipairs({ false, true }) do
				World.run(nil, function(world)
					local calls = stream(world, { silent = silent })
					world.logs = {}
					local task = world.tasks[1]
					for _, chunk in ipairs(case.chunks) do
						if chunk == false then chunk = nil end
						helpers.assert_eq(task.on_chunk(task, chunk, ""), true, case.name)
					end
					local rest = case.rest == nil and "" or nil
					finish(task, case.code or 0, rest, case.stderr)
					world.expect_logs(case.logs)
					helpers.assert_eq(#world.metrics, 0, case.name)
					if not silent then
						assert_failed(world, calls, case.name)
						if case.partials then helpers.assert_eq(#calls.partial.calls, case.partials, case.name) end
					end
				end)
			end
		end
	end)

	helpers.it("keeps the ownership when a completion precedes the exact settlement", function()
		World.run(nil, function(world)
			local calls = stream(world)
			world.logs = {}
			world.tasks[1].on_done(0, World.record("one", true), "")
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, world.api.migration_idle() }, { 0, 0, false })
			helpers.assert_eq(payload_exists(world, 1), true)
			world.expect_logs({ "error: STREAM completion arrived before exact task settlement" })
		end)
	end)

	helpers.it("silences a cancelled stream but still releases its task and payload", function()
		World.run(nil, function(world)
			local calls = stream(world)
			local task = world.tasks[1]
			task.on_chunk(task, World.record("one", false), "")
			world.logs = {}
			helpers.assert_eq(world.api.cancel_streaming(), true)
			helpers.assert_eq({ task.terminations, world.api.migration_idle() }, { 1, true })
			world.expect_logs({ "debug: Active Ollama stream cancelled." })
			helpers.assert_eq(task.on_chunk(task, World.record(" two", false), ""), false)
			finish(task, 0, World.record(" two", true), "")
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, #calls.partial.calls }, { 0, 0, 1 })
			helpers.assert_eq(payload_exists(world, 1), false)
			world.expect_logs({ "debug: superseded — discarding on_done" })
			helpers.assert_eq(world.api.cancel_streaming(), true)
			world.expect_logs({})
		end)
	end)
end)

helpers.describe("Ollama failed stream termination", function()
	helpers.it("retains a stream whose termination is unsettled, and refuses its successor", function()
		local refusals = {
			{ function() return true, "pending" end, "pending" },
			{ function() return false, nil end, "false" },
			{ function() return true, "settled" end, "settled" },
			{ function() error("native") end, "native" },
		}
		for _, refusal in ipairs(refusals) do
			World.run(nil, function(world)
				stream(world)
				local task = world.tasks[1]
				task.on_terminate = refusal[1]
				world.logs = {}
				helpers.assert_eq(world.api.cancel_streaming(), false)
				helpers.assert_eq(world.api.migration_idle(), false)
				world.expect_logs({ "error: " .. refusal[2] })
				local successor = stream(world)
				helpers.assert_eq({ #world.tasks, #successor.fail.calls, #world.payload_paths }, { 1, 1, 1 })
				world.expect_logs({ "error: remains unsettled; retained for retry", "error: previous task remains owned" })
				stream(world, { silent = true })
				helpers.assert_eq(#world.tasks, 1)
				task.on_terminate = nil
				helpers.assert_eq(world.api.cancel_streaming(), true)
				helpers.assert_eq(world.api.migration_idle(), true)
			end)
		end
	end)

	helpers.it("accepts a completion delivered inside the termination, even one that raises", function()
		for _, raises in ipairs({ false, true }) do
			World.run(nil, function(world)
				stream(world)
				local task = world.tasks[1]
				task.on_terminate = function()
					finish(task, 15, "", "")
					if raises then error("late native fault") end
					return false
				end
				world.logs = {}
				helpers.assert_eq(world.api.cancel_streaming(), true)
				helpers.assert_eq(world.api.migration_idle(), true)
				world.expect_logs({ "debug: superseded" })
			end)
		end
	end)

	helpers.it("refuses to report a commit when a successor took the slot during the termination", function()
		World.run(nil, function(world)
			stream(world)
			local task = world.tasks[1]
			task.on_terminate = function()
				task.on_terminate = nil
				finish(task, 15, "", "")
				stream(world)
				return true, "settled"
			end
			helpers.assert_eq(world.api.cancel_streaming(), false)
			helpers.assert_eq({ #world.tasks, world.tasks[2].terminations }, { 2, 0 })
		end)
	end)

	helpers.it("replaces the previous stream with the next request", function()
		World.run(nil, function(world)
			local first = stream(world)
			local second = stream(world)
			helpers.assert_eq({ world.tasks[1].terminations, #world.tasks }, { 1, 2 })
			finish(world.tasks[1], 0, World.record("old", true), "")
			helpers.assert_eq(world.api.migration_idle(), false, "the late completion leaves the successor owned")
			finish(world.tasks[2], 0, World.record("new", true), "")
			helpers.assert_eq({ #first.ok.calls, #first.fail.calls, #second.ok.calls }, { 0, 0, 1 })
		end)
	end)
end)
