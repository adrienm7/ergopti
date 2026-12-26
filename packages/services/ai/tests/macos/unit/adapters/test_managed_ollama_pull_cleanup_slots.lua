--- tests/unit/ai/adapters/test_managed_ollama_pull_cleanup_slots.lua

--- ==============================================================================
--- MODULE: Explicit Cleanup Worker Slots
--- DESCRIPTION:
--- One pull runs one cleanup worker: a spent handle binds no other task, one
--- task serves one request, closing an idle request leaves the running worker
--- alone, and nothing is released on proofs that can no longer be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local OPERATION = Pull.OPERATION
local digest = Pull.digest
local with_pull = Pull.with_pull
local task = Pull.task
local refused = Pull.refused

--- Leaves one pull pending with status 78 behind a sealed anchor.
local function pending_pull(adapter, world)
	local pull = Pull.dispatched(adapter, world)
	pull.seal()
	pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
	helpers.assert_eq(adapter.retire(pull.task, 78), false)
	return pull
end

local function pending(body)
	with_pull(function(adapter, world) body(adapter, world, pending_pull(adapter, world)) end)
end

--- Writes the answer of one cleanup request into its receipt.
local function answer(world, pull, handle, state, status)
	local input = Json.decode(handle.input)
	local value = { version = 1, state = state, worker_status = status, nonce = input.nonce,
		daemon_operation_retired = state == "retired", original_nonce = pull.nonce, original_worker_status = 78 }
	for _, proof in ipairs({ "request_reaped", "source_admitted", "listener_bound" }) do value[proof] = true end
	for _, name in ipairs({ "authority", "window" }) do value[name .. "_sha256"] = digest(name .. " content") end
	value.operation = OPERATION
	world.files[input.receipt_path].bytes = Json.encode(value)
end

helpers.describe("cleanup worker binding", function()
	helpers.it("binds no other task to a rolled back or an already dispatched request", function()
		pending(function(adapter, _, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			handle.bind_input(task())
			helpers.assert_eq(handle.rollback(), true)
			local successor = task()
			helpers.assert_eq(handle.bind_input(successor), false)
			helpers.assert_nil(successor.input)
		end)
		pending(function(adapter, _, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			handle.mark_start_attempted()
			helpers.assert_eq(handle.bind_input(task()), false)
		end)
	end)

	helpers.it("serves one request per worker task", function()
		with_pull(function(adapter, world)
			local first, second = pending_pull(adapter, world), pending_pull(adapter, world)
			local worker = task()
			helpers.assert_eq(adapter.prepare_cleanup(first.task).bind_input(worker), true)
			local other = adapter.prepare_cleanup(second.task)
			helpers.assert_eq(other.bind_input(worker), false)
			helpers.assert_eq(other.bind_input(task()), true)
		end)
	end)

	helpers.it("leaves the running worker alone when an idle request is rolled back", function()
		pending(function(adapter, _, pull)
			local idle = adapter.prepare_cleanup(pull.task)
			local running = adapter.prepare_cleanup(pull.task)
			running.bind_input(task())
			helpers.assert_eq(idle.rollback(), true)
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)

	helpers.it("leaves the running worker alone when an unbound request is closed", function()
		pending(function(adapter, world, pull)
			local idle = adapter.prepare_cleanup(pull.task)
			local running = adapter.prepare_cleanup(pull.task)
			idle.mark_start_attempted()
			answer(world, pull, idle, "pending", 78)
			running.bind_input(task())
			local retired, closed = idle.settle(78)
			helpers.assert_eq({ retired, closed }, { false, true })
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)
end)

helpers.describe("cleanup proofs", function()
	helpers.it("releases nothing while the original receipt cannot be read", function()
		pending(function(adapter, world, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			handle.mark_start_attempted()
			answer(world, pull, handle, "retired", 0)
			world.read_status[pull.receipt] = "error"
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
			helpers.assert_eq({ retired, closed }, { false, false })
			helpers.assert_true(world.files[pull.receipt] ~= nil)
			helpers.assert_true(world.files[pull.anchor] ~= nil)
		end)
	end)

	helpers.it("prepares no worker when the pull command does not name the pull script", function()
		pending(function(adapter, _, pull)
			pull.handle.arguments[2] = "/elsewhere/other.py"
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(ready, false)
			helpers.assert_nil(handle.input)
		end)
	end)
end)

return true
