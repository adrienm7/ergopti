--- tests/support/gestures/apple_shortcuts_owner_fixture.lua

--- ==============================================================================
--- MODULE: Controlled Ports of the Apple Shortcut Owner
--- DESCRIPTION:
--- The four ports shortcuts/adapters/apple_shortcuts.lua asks for, driven by the
--- test: each native call waits until the test finishes and settles it. A query
--- handle has no automation receipt, as in the real transports.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

M.FIRST = "11111111-1111-1111-1111-111111111111"
M.SECOND = "22222222-2222-2222-2222-222222222222"

--- One controlled native call.
--- @param done function The owner's completion callback.
--- @param automation boolean Whether it runs a shortcut.
--- @return table task
local function task_of(done, automation)
	local task = { physical = false, service = false, observers = {}, starts = 0, cancels = 0, done = done }
	function task.start() task.starts = task.starts + 1; return true end
	function task.terminate() task.cancels = task.cancels + 1; return false end
	function task.isSettled() return task.physical end
	function task.onSettled(callback) task.observers[#task.observers + 1] = callback; return true end
	if automation then function task.automationSettled() return task.service end end
	function task.settle()
		task.physical, task.service = true, true
		for _, callback in ipairs(task.observers) do callback() end
	end
	return task
end

--- Builds an owner over controlled ports.
--- @param Adapter table|nil The module under test.
--- @return table f { owner, ports, tasks, invocations, roles, token, rows, reply, discover, invoke }
function M.new(Adapter)
	Adapter = Adapter or require("shortcuts.adapters.apple_shortcuts")
	local f = { tasks = {}, invocations = {}, token = "CLI",
		roles = { discovery = true, invocation = true, cancellation = true },
		rows = { { id = M.FIRST, name = "Resize", accepts_input = false },
			{ id = M.SECOND, name = "Translate", accepts_input = true } } }
	f.ports = {
		qualified = function(role) return f.roles[role] end,
		identity = function() return { executable = "/usr/bin/shortcuts", token = f.token } end,
		query = function(request, done)
			local task = task_of(done, false)
			task.request = request
			f.tasks[#f.tasks + 1] = task
			if f.on_query then f.on_query(task) end
			return task
		end,
		invoke = function(scalar, admitted, done)
			local task = task_of(done, true)
			task.scalar, task.admitted = scalar, admitted
			f.invocations[#f.invocations + 1] = task
			if f.on_invoke then f.on_invoke(task) end
			return task
		end,
	}
	f.owner = assert(Adapter.new(f.ports))

	--- The native reply to one query, with changed fields.
	function f.packet(task, rows, changes)
		local data = { version = 1, nonce = task.request.nonce, operation = task.request.operation,
			status = "observed", rows = Json.array(rows or f.rows), truncated = false }
		for key, value in pairs(changes or {}) do data[key] = value end
		return Json.encode(data)
	end

	--- Answers a query and lets it settle.
	function f.reply(task, rows, changes)
		task.done(0, f.packet(task, rows, changes), "")
		task.settle()
	end

	--- Runs one discovery to its end.
	--- @return table result
	function f.discover(rows)
		local result
		helpers.assert_eq(f.owner.discover(function(value) result = value end), true)
		f.reply(f.tasks[#f.tasks], rows)
		return assert(result, "the discovery must answer")
	end

	--- Starts the first shortcut and stops at its running invocation.
	--- @return table outcome { calls, success, reason }
	--- @return table task
	--- @return string key
	function f.invoke()
		local outcome = { calls = 0 }
		local key = f.discover().choices[1].key
		helpers.assert_eq(f.owner.invoke(key, "gesture", function() return true end, function(success, reason)
			outcome.calls, outcome.success, outcome.reason = outcome.calls + 1, success, reason
		end), true)
		f.reply(f.tasks[#f.tasks], { f.rows[1] })
		return outcome, f.invocations[#f.invocations], key
	end
	return f
end

return M
