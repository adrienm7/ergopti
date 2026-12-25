--- tests/unit/ai/adapters/test_managed_ollama_pull_task_slots.lua

--- ==============================================================================
--- MODULE: Managed Pull Task Slots
--- DESCRIPTION:
--- A task slot never outlives its task, is never taken over by a second handle
--- and receives the exact private input. A copy of the adapter that cannot
--- locate its bundled sources prepares nothing, and refusals are logged under
--- the adapter's own name.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipts = require("tests.support.ai.managed_pull_receipt_fixture")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local PYTHON = Pull.PYTHON
local with_pull = Pull.with_pull
local task = Pull.task

local MODULE = "ai.adapters.managed_ollama_pull"

--- Requires every value of a weak table to be collected.
local function assert_collected(weak, names)
	collectgarbage("collect")
	collectgarbage("collect")
	for _, name in ipairs(names) do helpers.assert_nil(weak[name], name .. " is retained") end
end

--- Binds a task in its own frame and returns only a weak view of it.
local function bound(adapter, method)
	local weak = setmetatable({}, { __mode = "v" })
	local handle = adapter[method]("m", 11434, PYTHON)
	weak.task = task()
	helpers.assert_eq(handle.bind_input(weak.task), true)
	return weak
end

--- Binds a pending pull and its cleanup worker, returning weak views of both.
local function bound_cleanup(adapter, world)
	local weak = setmetatable({}, { __mode = "v" })
	local pull = Pull.dispatched(adapter, world)
	pull.seal()
	pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
	adapter.retire(pull.task, 78)
	local handle = adapter.prepare_cleanup(pull.task)
	weak.task, weak.worker = pull.task, task()
	helpers.assert_eq(handle.bind_input(weak.worker), true)
	return weak
end

helpers.describe("managed pull task slots", function()
	helpers.it("lets an abandoned task be collected, plain or owned", function()
		for _, method in ipairs({ "prepare", "prepare_owned" }) do
			with_pull(function(adapter)
				assert_collected(bound(adapter, method), { "task" })
			end)
		end
	end)

	helpers.it("lets an abandoned pull and its cleanup worker be collected", function()
		with_pull(function(adapter, world)
			assert_collected(bound_cleanup(adapter, world), { "task", "worker" })
		end)
	end)

	helpers.it("leaves a task with its first handle when another handle asks for it", function()
		with_pull(function(adapter, world)
			local first = adapter.prepare_owned("m", 11434, PYTHON)
			local second = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			helpers.assert_eq(first.bind_input(exact), true)
			helpers.assert_eq(second.bind_input(exact), false)
			helpers.assert_eq(second.bind_input(task()), true, "the refused handle stays free")
			helpers.assert_eq(adapter.rollback(exact), true)
			helpers.assert_eq(world.removals, { "/private/r1", "/private/r2" })
		end)
	end)

	helpers.it("sends the task the same newline-terminated input the handle shows", function()
		with_pull(function(adapter)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			handle.bind_input(exact)
			helpers.assert_eq(exact.input, handle.input)
			helpers.assert_eq(exact.input:sub(-1), "\n")
		end)
	end)
end)

helpers.describe("managed pull sources and log", function()
	helpers.it("prepares nothing when loaded from outside its driver tree", function()
		Receipts.with_pull(function(_, world)
			local file = assert(io.open(assert(package.searchpath(MODULE, package.path)), "r"))
			local code = file:read("a")
			file:close()
			local foreign = assert(load(code, "@/elsewhere/copy.lua"))()
			local handle, ready = foreign.prepare("m", 11434, PYTHON)
			helpers.assert_nil(handle)
			helpers.assert_eq(ready, false)
			helpers.assert_eq(world.temps, 0)
			helpers.assert_eq(world.exists, {})
		end)
	end)

	helpers.it("logs a refused native read under the adapter's name", function()
		Receipts.with_pull(function(adapter, world)
			local modules = {}
			require("core.logger.engine.logger").error = function(module) modules[#modules + 1] = module end
			Receipts.prepare(adapter)
			world.failure()
			helpers.assert_eq(modules, { MODULE })
		end)
	end)
end)

return true
