--- tests/unit/ai/adapters/test_managed_ollama_pull_owned_cleanup_worker.lua

--- ==============================================================================
--- MODULE: Explicit Managed Cleanup Worker
--- DESCRIPTION:
--- Drives the fresh cleanup worker of a pull left pending: its request, its task
--- binding, the answers it may give and the isolation between workers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local PYTHON = Pull.PYTHON
local OPERATION = Pull.OPERATION
local digest = Pull.digest
local with_pull = Pull.with_pull
local task = Pull.task
local dispatched = Pull.dispatched
local refused = Pull.refused

--- Leaves a pull pending with status 78 behind a sealed anchor.
local function pending(body)
	with_pull(function(adapter, world)
		local pull = dispatched(adapter, world)
		pull.seal()
		pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
		helpers.assert_eq(adapter.retire(pull.task, 78), false)
		body(adapter, world, pull)
	end)
end

--- Dispatches one fresh cleanup worker.
local function cleanup_worker(adapter, pull)
	local handle, ready = adapter.prepare_cleanup(pull.task)
	helpers.assert_eq(ready, true)
	local worker = task()
	helpers.assert_eq(handle.bind_input(worker), true)
	helpers.assert_eq(handle.mark_start_attempted(), true)
	return handle, worker, Json.decode(handle.input)
end

local function answer(world, pull, input, state, status, changes)
	local value = { version = 1, nonce = input.nonce, original_nonce = pull.nonce, original_worker_status = 78,
		operation = OPERATION, authority_sha256 = digest("authority content"),
		window_sha256 = digest("window content"), state = state, worker_status = status, request_reaped = true,
		daemon_operation_retired = state == "retired", source_admitted = true, listener_bound = true }
	for key, change in pairs(changes or {}) do value[key] = change end
	world.files[input.receipt_path].bytes = Json.encode(value)
end

local function pending_pull(adapter, world)
	local pull = dispatched(adapter, world)
	pull.seal()
	pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
	adapter.retire(pull.task, 78)
	return pull
end

local function retired_answer(world, pull, handle)
	local input = Json.decode(handle.input)
	world.files[input.receipt_path].bytes = Json.encode({ version = 1, nonce = input.nonce,
		original_nonce = pull.nonce, original_worker_status = 78, operation = OPERATION,
		authority_sha256 = digest("authority content"), window_sha256 = digest("window content"), state = "retired",
		worker_status = 0, request_reaped = true, daemon_operation_retired = true, source_admitted = true,
		listener_bound = true })
end

helpers.describe("explicit managed cleanup", function()
	helpers.it("builds a fresh request bound to the original anchor and receipt", function()
		pending(function(adapter, world, pull)
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(handle.executable, PYTHON)
			local script = pull.handle.arguments[2]:gsub("/managed_ollama_pull%.py$", "/managed_ollama_cleanup.py")
			helpers.assert_eq(handle.arguments, { "-IB", script, "--mode", "explicit-cleanup", "--timeout", "600" })
			helpers.assert_eq(handle.input:sub(-1), "\n")
			local input = Json.decode(handle.input)
			local anchor = world.files[pull.anchor]
			helpers.assert_true(input.nonce ~= pull.nonce)
			helpers.assert_eq(input, { version = 1, nonce = input.nonce, original_nonce = pull.nonce,
				original_worker_status = 78, operation = OPERATION, receipt_path = "/private/r3",
				anchor = { path = pull.anchor, device = "1", inode = tostring(anchor.ino), sha256 = digest(anchor.bytes) } })
		end)
	end)

	helpers.it("offers cleanup only after a status 78 and one worker at a time", function()
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			pull.seal()
			pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
			helpers.assert_nil(adapter.prepare_cleanup(pull.task), "no 78 received yet")
			adapter.retire(pull.task, 1)
			helpers.assert_nil(adapter.prepare_cleanup(pull.task))
			adapter.retire(pull.task, 78)
			helpers.assert_true(adapter.prepare_cleanup(pull.task) ~= nil)
			helpers.assert_nil(adapter.prepare_cleanup({}))
		end)
		pending(function(adapter, _, pull)
			cleanup_worker(adapter, pull)
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_nil(handle)
			helpers.assert_eq(ready, false)
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)

	helpers.it("refuses to build a request from unusable state", function()
		local cases = {
			function(world, pull) world.files[pull.receipt].bytes = "{}" end,
			function(world, pull) world.files[pull.anchor].bytes = "{}" end,
			function(world) world.digest = function() return string.rep("g", 64) end end,
			function(world) world.digest = function() return string.rep("a", 63) end end,
			function(world) world.digest = function() return 5 end end,
			function(world) world.uuid = function() error("refused") end end,
			function(world) world.uuid = function() return 5 end end,
			function(world) world.uuid = function() return string.rep("a", 35) end end,
			function(world) world.uuid = function() return string.rep("a", 35) .. "_" end end,
			function(world, pull) world.uuid = function() return pull.nonce end end,
			function(world) world.temp_refused = 3 end,
		}
		for index, arrange in ipairs(cases) do
			pending(function(adapter, world, pull)
				arrange(world, pull)
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
			end)
		end
	end)
end)

helpers.describe("explicit managed cleanup preparation", function()
	helpers.it("never reuses a nonce and pins the first observed anchor and receipt", function()
		pending(function(adapter, world, pull)
			world.uuid = function() return "99999999-abcd-4321-abcd-123456789abc" end
			local first = adapter.prepare_cleanup(pull.task)
			helpers.assert_true(first ~= nil)
			helpers.assert_nil(adapter.prepare_cleanup(pull.task))
		end)
		for _, path in ipairs({ "receipt", "anchor" }) do
			pending(function(adapter, world, pull)
				helpers.assert_true(adapter.prepare_cleanup(pull.task) ~= nil)
				local file = world.files[pull[path]]
				file.bytes = file.bytes .. " "
				helpers.assert_nil(adapter.prepare_cleanup(pull.task), path)
			end)
		end
	end)

	helpers.it("returns the partial worker when the request cannot be prepared", function()
		for _, arrange in ipairs({ function(world) world.temp_shape = { nil, nil, { permissions = "rw-r--r--" } } end,
			function(world) world.temp_shape = { nil, nil, { bytes = "x" } } end,
			function(world) world.missing = "managed_ollama_cleanup.py" end }) do
			pending(function(adapter, world, pull)
				arrange(world)
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_true(handle ~= nil)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
				helpers.assert_eq(handle.bind_input(task()), false)
			end)
		end
	end)

	helpers.it("binds one task once and rolls the worker back before dispatch", function()
		pending(function(adapter, world, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(handle.bind_input(nil), false)
			local worker = task()
			helpers.assert_eq(handle.bind_input(worker), true)
			helpers.assert_eq(worker.input, handle.input)
			helpers.assert_eq(handle.bind_input(task()), false)
			local receipt = Json.decode(handle.input).receipt_path
			world.refuse_removal = receipt
			helpers.assert_eq(handle.rollback(), false)
			refused(adapter, pull, 78, "cleanup_running")
			world.refuse_removal = nil
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(handle.mark_start_attempted(), false)
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), false)
			local second = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(second.bind_input(worker), true)
			helpers.assert_eq(second.mark_start_attempted(), true)
			helpers.assert_eq(second.mark_start_attempted(), false)
			helpers.assert_eq(second.rollback(), false)
		end)
		pending(function(adapter, _, pull)
			local first = adapter.prepare_cleanup(pull.task)
			local second = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(first.bind_input(task()), true)
			helpers.assert_eq(second.bind_input(task()), false, "another cleanup is running")
		end)
		pending(function(adapter, _, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task(false)
			helpers.assert_eq(handle.bind_input(worker), false)
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)
end)

helpers.describe("explicit managed cleanup answers", function()
	helpers.it("does not settle a worker that is undispatched, foreign or unproven", function()
		pending(function(adapter, world, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			local results = table.pack(adapter.finish_cleanup(pull.task, worker, 0))
			helpers.assert_eq({ results[1], results[2] }, { false, false })
			handle.mark_start_attempted()
			results = table.pack(adapter.finish_cleanup(pull.task, worker, 0))
			helpers.assert_eq({ results[1], results[2] }, { false, false }, "empty receipt")
			answer(world, pull, Json.decode(handle.input), "retired", 0)
			for _, pair in ipairs({ { {}, worker }, { pull.task, {} } }) do
				local retired, closed = adapter.finish_cleanup(pair[1], pair[2], 0)
				helpers.assert_eq(retired, false)
				helpers.assert_eq(closed, false)
			end
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 130), false)
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("closes a pending answer, keeps the slot and allows a successor", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "pending", 78)
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, true)
			helpers.assert_eq(world.removals, { input.receipt_path })
			helpers.assert_eq(world.rmdirs, {})
			local retired_again, closed_again = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired_again, false)
			helpers.assert_eq(closed_again, false)
			local _, second = cleanup_worker(adapter, pull)
			helpers.assert_true(second ~= worker)
		end)
	end)
end)

helpers.describe("explicit managed cleanup retirement", function()
	helpers.it("releases the original slot after an acknowledged retirement", function()
		for _, status in ipairs({ 0, 130 }) do
			pending(function(adapter, world, pull)
				local _, worker, input = cleanup_worker(adapter, pull)
				answer(world, pull, input, "retired", status)
				local retired, closed = adapter.finish_cleanup(pull.task, worker, status)
				helpers.assert_eq(retired, true)
				helpers.assert_eq(closed, true)
				helpers.assert_eq(world.removals, { pull.authority, pull.window, input.receipt_path, pull.receipt, pull.anchor })
				helpers.assert_eq(world.rmdirs, { pull.directory })
				helpers.assert_eq(adapter.retire(pull.task, 0), true)
				helpers.assert_nil(adapter.prepare_cleanup(pull.task))
				local after_retired = adapter.finish_cleanup(pull.task, worker, status)
				helpers.assert_eq(after_retired, false)
			end)
		end
	end)

	helpers.it("retries each refused removal with the same acknowledged status", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "retired", 0)
			for _, refusal in ipairs({ pull.authority, input.receipt_path, pull.receipt, pull.anchor }) do
				world.refuse_removal = refusal
				local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
				helpers.assert_eq(retired, false, refusal)
				helpers.assert_eq(closed, false, refusal)
				helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 130), false, "status is fixed")
			end
			world.refuse_removal = nil
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), true)
		end)
	end)

	helpers.it("keeps every file when the original receipt or anchor changed", function()
		for _, name in ipairs({ "receipt", "anchor" }) do
			pending(function(adapter, world, pull)
				local _, worker, input = cleanup_worker(adapter, pull)
				answer(world, pull, input, "retired", 0)
				local file = world.files[pull[name]]
				file.bytes = file.bytes .. " "
				local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
				helpers.assert_eq(retired, false, name)
				helpers.assert_eq(closed, false, name)
				helpers.assert_true(world.files[pull.receipt] ~= nil)
				helpers.assert_true(world.files[pull.anchor] ~= nil)
			end)
		end
	end)

	helpers.it("removes no material when the operation directory no longer matches", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "retired", 0)
			world.files[pull.window].bytes = "changed"
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), false)
			helpers.assert_eq(world.removals, {})
		end)
	end)
end)

helpers.describe("cleanup worker isolation", function()
	helpers.it("accepts no answer before dispatch and no worker of another pull", function()
		with_pull(function(adapter, world)
			local first, second = pending_pull(adapter, world), pending_pull(adapter, world)
			local workers = { task(), task() }
			local handles = {}
			for index, pull in ipairs({ first, second }) do
				handles[index] = adapter.prepare_cleanup(pull.task)
				handles[index].bind_input(workers[index])
				retired_answer(world, pull, handles[index])
			end
			helpers.assert_eq(adapter.finish_cleanup(second.task, workers[2], 0), false, "undispatched")
			handles[2].mark_start_attempted()
			helpers.assert_eq(adapter.finish_cleanup(first.task, workers[2], 0), false, "foreign worker")
			helpers.assert_eq(world.removals, {})
			helpers.assert_eq(adapter.finish_cleanup(second.task, workers[2], 0), true)
		end)
	end)

	helpers.it("frees the closed worker for a successor and closes nothing on a mismatch", function()
		with_pull(function(adapter, world)
			local pull = pending_pull(adapter, world)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			handle.mark_start_attempted()
			retired_answer(world, pull, handle)
			world.files[pull.window].bytes = "changed"
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, false)
			world.files[pull.window].bytes = "window content"
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), true)
		end)
		with_pull(function(adapter, world)
			local pull = pending_pull(adapter, world)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			handle.mark_start_attempted()
			retired_answer(world, pull, handle)
			local receipt = world.files[Json.decode(handle.input).receipt_path]
			receipt.bytes = receipt.bytes:gsub('"state":"retired"', '"state":"pending"')
				:gsub('"worker_status":0', '"worker_status":78')
				:gsub('"daemon_operation_retired":true', '"daemon_operation_retired":false')
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, true)
			helpers.assert_eq(adapter.prepare_cleanup(pull.task).bind_input(worker), true)
		end)
	end)
end)

helpers.describe("cleanup request drift", function()
	helpers.it("refuses a request whose anchor or receipt moves while it is hashed", function()
		for _, name in ipairs({ "anchor", "receipt" }) do
			with_pull(function(adapter, world)
				local pull = pending_pull(adapter, world)
				world.digest = function(bytes)
					world.files[pull[name]].bytes = world.files[pull[name]].bytes .. " "
					return digest(bytes)
				end
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle, name)
				helpers.assert_eq(ready, false)
			end)
		end
		for _, name in ipairs({ "anchor", "receipt" }) do
			with_pull(function(adapter, world)
				local pull = pending_pull(adapter, world)
				adapter.prepare_cleanup(pull.task)
				world.files[pull[name]].bytes = world.files[pull[name]].bytes .. " "
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle)
				helpers.assert_eq(ready, false)
			end)
		end
	end)
end)

return true
