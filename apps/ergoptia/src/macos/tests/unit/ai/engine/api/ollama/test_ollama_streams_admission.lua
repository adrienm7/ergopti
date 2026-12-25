--- tests/unit/ai/engine/api/ollama/test_ollama_streams_admission.lua

--- ==============================================================================
--- MODULE: Ollama Stream Admission
--- DESCRIPTION:
--- Pins who owns the task and its payload file when a stream cannot be spawned,
--- started or observed.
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





-- =================================
-- =================================
-- ======= 1/ Refused starts =======
-- =================================
-- =================================

helpers.describe("Ollama stream admission", function()
	helpers.it("spawns nothing without an encoded body or a private file", function()
		local allocations = {
			{ nil, "disk full" }, { "", "empty" }, { "/x", "no identity" }, { "/x", "dev", { ino = 1 } },
			{ "/x", "ino", { dev = 1 } }, { "/x", "dev", { dev = 1.5, ino = 1 } }, { "/x", "ino", { dev = 1, ino = 1.5 } },
			{ 7, "number", { dev = 1, ino = 1 } }, { "/x", "text", { dev = "1", ino = 1 } }, { "/x", "text", { dev = 1, ino = "1" } },
		}
		for _, allocation in ipairs(allocations) do
			World.run({ allocation = allocation }, function(world)
				local calls = stream(world)
				assert_failed(world, calls, allocation[2])
				helpers.assert_eq(#world.tasks, 0)
				world.expect_logs({ "debug: STREAM_PROMPT",
					"error: Failed to allocate a private Ollama streaming payload: " .. allocation[2] })
				stream(world, { silent = true })
				world.expect_logs({ "debug: STREAM_PROMPT", "error: Failed to allocate" })
			end)
		end
		World.run({ encode_error = "not a string" }, function(world)
			assert_failed(world, stream(world), "encode")
			helpers.assert_eq({ #world.tasks, #world.payload_paths }, { 0, 0 })
			world.expect_logs({ "debug: STREAM_PROMPT",
				"error: Failed to encode Ollama streaming payload — not a string" })
			stream(world, { silent = true })
			world.expect_logs({ "debug: STREAM_PROMPT", "error: Failed to encode" })
		end)
	end)

	helpers.it("spawns nothing when the payload cannot be written", function()
		local missing = helpers.temp_dir() .. "/ergopti-absent-folder/payload"
		World.run({ allocation = { missing, nil, { dev = 1, ino = 1 } } }, function(world)
			assert_failed(world, stream(world), "write")
			helpers.assert_eq(#world.tasks, 0)
			world.expect_logs({ "debug: STREAM_PROMPT", "error: Failed to write temp file '" .. missing .. "'" })
			stream(world, { silent = true })
			world.expect_logs({ "debug: STREAM_PROMPT", "error: Failed to write" })
		end)
	end)

	helpers.it("fails a spawn that returned no startable task, and removes its payload", function()
		local spawns = { function() return nil, "refused" end, function() return "task" end, function() return {} end,
			function() error("native spawn") end }
		for index, on_spawn in ipairs(spawns) do
			World.run({ on_spawn = on_spawn }, function(world)
				assert_failed(world, stream(world), "spawn " .. index)
				world.expect_logs({ "debug: STREAM_PROMPT", "error: STREAM task creation did not commit" })
				stream(world, { silent = true })
				world.expect_logs({ "debug: STREAM_PROMPT", "error: STREAM task creation did not commit" })
			end)
		end
	end)

	helpers.it("fails a refused start whose task is already settled", function()
		for _, raises in ipairs({ false, true }) do
			World.run({ on_spawn = function(task)
				task.on_start = function()
					task.settled = true
					if raises then error("native start") end
					return false
				end
				return task
			end }, function(world)
				assert_failed(world, stream(world), "start")
				helpers.assert_eq({ world.tasks[1].terminations, #world.tasks[1].observers }, { 0, 0 })
				world.expect_logs({ "debug: STREAM_PROMPT",
					"error: STREAM task start did not commit (result: " .. (raises and "" or "false") })
				helpers.assert_eq(world.tasks[1].on_chunk(world.tasks[1], World.record("x", false), ""), false,
					"a refused start publishes no later chunk")
				stream(world, { silent = true })
				world.expect_logs({ "debug: STREAM_PROMPT", "error: STREAM task start did not commit" })
			end)
		end
	end)
end)

helpers.describe("Ollama stream refused start", function()
	helpers.it("retains a refused start until its exact settlement", function()
		World.run({ on_spawn = function(task)
			task.on_start = function() return false end
			task.on_terminate = function() return true, "pending" end
			return task
		end }, function(world)
			local calls = stream(world)
			local task = world.tasks[1]
			helpers.assert_eq({ #calls.fail.calls, task.terminations, #task.observers }, { 1, 1, 1 })
			helpers.assert_eq({ world.api.migration_idle(), payload_exists(world, 1) }, { false, true })
			world.expect_logs({ "debug: STREAM_PROMPT", "error: cancellation remains unsettled",
				"error: start did not commit" })
			helpers.assert_eq(task.on_chunk(task, World.record("late", false), ""), false,
				"a retained start publishes no later chunk")
			helpers.assert_eq(#calls.partial.calls, 0)
			task.settle()
			helpers.assert_eq({ world.api.migration_idle(), payload_exists(world, 1) }, { true, false })
			helpers.assert_eq({ #calls.fail.calls, #calls.ok.calls }, { 1, 0 })
		end)
	end)

	helpers.it("releases a refused start its own termination settles", function()
		World.run({ on_spawn = function(task)
			task.on_start = function() return false end
			return task
		end }, function(world)
			assert_failed(world, stream(world), "terminated start")
			helpers.assert_eq(world.tasks[1].terminations, 1)
		end)
	end)

	helpers.it("reports an observer the refused start would not register", function()
		for _, register in ipairs({ function() return false end, function() error("observer") end }) do
			World.run({ on_spawn = function(task)
				task.on_start = function() return false end
				task.on_terminate = function() return true, "pending" end
				task.onSettled = register
				return task
			end }, function(world)
				local calls = stream(world)
				helpers.assert_eq({ #calls.fail.calls, world.api.migration_idle() }, { 1, false })
				world.expect_logs({ "debug: STREAM_PROMPT", "error: settlement observer refused",
					"error: cancellation remains unsettled", "error: start did not commit" })
			end)
		end
	end)

	helpers.it("arms no cleanup for a stream that completed inside its start", function()
		World.run({ on_spawn = function(task)
			task.on_start = function()
				finish(task, 0, World.record("one", true), "")
				return true
			end
			return task
		end }, function(world)
			local calls = stream(world)
			helpers.assert_eq({ #calls.ok.calls, #calls.fail.calls, #world.timers }, { 1, 0, 0 })
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("sends no stream while an earlier payload cannot be removed", function()
		World.run(nil, function(world)
			stream(world)
			world.refuse_unlink = true
			finish(world.tasks[1], 0, World.record("one", true), "")
			world.logs = {}
			local calls = stream(world)
			helpers.assert_eq({ #world.tasks, #calls.fail.calls, #world.payload_paths }, { 1, 1, 1 })
			world.expect_logs({ "error: earlier payload cleanup remains owned" })
			stream(world, { silent = true })
			world.expect_logs({ "error: earlier payload cleanup remains owned" })
			world.refuse_unlink = nil
			stream(world)
			helpers.assert_eq({ #world.tasks, payload_exists(world, 1) }, { 2, false })
		end)
	end)
end)

helpers.describe("Ollama stream unreadable settlement", function()
	helpers.it("treats an unreadable settlement as unsettled", function()
		for _, probe in ipairs({ function() error("native") end, function() return "yes" end }) do
			World.run(nil, function(world)
				local calls = stream(world)
				world.tasks[1].isSettled = probe
				world.tasks[1].on_done(0, World.record("one", true), "")
				helpers.assert_eq({ #calls.ok.calls, world.api.cancel_streaming() }, { 0, false })
			end)
		end
	end)

	helpers.it("leaves a successor started inside a refused start alone", function()
		World.run(nil, function(world)
			local successor
			world.on_spawn = function(task)
				world.on_spawn = nil
				task.on_start = function()
					successor = stream(world)
					return false
				end
				return task
			end
			local refused = stream(world)
			helpers.assert_eq({ #refused.fail.calls, #world.tasks, world.tasks[2].terminations }, { 1, 2, 0 })
			helpers.assert_eq(world.api.migration_idle(), false, "the successor stays owned")
			finish(world.tasks[2], 0, World.record("one", true), "")
			helpers.assert_eq({ #successor.ok.calls, #successor.fail.calls, #refused.ok.calls }, { 1, 0, 0 })
		end)
	end)
end)
