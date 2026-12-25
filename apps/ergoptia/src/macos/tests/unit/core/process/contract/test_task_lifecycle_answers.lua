--- tests/unit/core/process/contract/test_task_lifecycle_answers.lua

--- ==============================================================================
--- MODULE: Task Lifecycle Answers
--- DESCRIPTION:
--- The exact line and answer of each native task operation that is refused, and
--- the silence of each one that succeeds.
---
--- WHY:
--- These programs run without a window. A refusal logged under another operation,
--- or a success logged as a failure, sends the search to the wrong program.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local ADAPTER, CURL = "core.process.adapters.task_lifecycle", "core.network.adapters.system_curl"
local ENVIRONMENT = "core.process.adapters.task_environment"
local PREFIX = "error " .. ADAPTER .. ": "

--- Runs a body over the real adapter: f.new answers hs.task.new, f.take() the log.
local function with_adapter(body)
	helpers.with_stub_scope({ ADAPTER, CURL, ENVIRONMENT, TaskLog.MODULE }, function()
		local f = { take = TaskLog.install(), checks = {}, admitted = true, sanitized = true, task = {} }
		package.loaded[CURL] = { PATH = "/curl", check = function(label)
			f.checks[#f.checks + 1] = label
			return f.admitted
		end }
		package.loaded[ENVIRONMENT] = { sanitize = function(task)
			f.sanitized_task = task
			return f.sanitized, "not proved"
		end }
		_G.hs = { task = { new = function(...) f.built = table.pack(...); return f.task end } }
		body(require(ADAPTER), f)
	end)
end

local function boom() error("boom", 0) end

helpers.describe("task lifecycle: a guarded callback", function()
	helpers.it("is nothing without a callback, and is refused when it cannot be called", function()
		with_adapter(function(adapter, f)
			helpers.assert_eq({ adapter.guard_callback(nil, "probe") }, {})
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq({ adapter.guard_callback("text", "probe") }, {})
			helpers.assert_eq(f.take(), { PREFIX .. "probe task callback is not callable." })
		end)
	end)
end)

helpers.describe("task lifecycle: a construction", function()
	helpers.it("names a factory that cannot be called, that raised and that answered nothing", function()
		with_adapter(function(adapter, f)
			for _, factory in ipairs({ "text", boom, function() end }) do
				helpers.assert_eq({ adapter.create(factory, "probe") }, {})
			end
			helpers.assert_eq(f.take(), { PREFIX .. "probe task factory is not callable.",
				PREFIX .. "probe task creation raised: boom", PREFIX .. "probe task creation returned nil." })
		end)
	end)

	helpers.it("hands the arguments over, with or without a stream", function()
		with_adapter(function(adapter, f)
			local arguments = { "-v" }
			helpers.assert_true(rawequal(adapter.native("probe", "/bin/x", nil, arguments), f.task))
			helpers.assert_eq({ f.built.n, f.built[1], f.built[2] }, { 3, "/bin/x", nil })
			helpers.assert_true(rawequal(f.built[3], arguments))
			adapter.native("probe", "/bin/x", nil, function() end)
			helpers.assert_eq({ f.built.n, type(f.built[3]), f.built[4] }, { 4, "function", {} })
			adapter.native("probe", "/bin/x", nil, function() end, arguments)
			helpers.assert_true(rawequal(f.built[4], arguments))
			helpers.assert_eq({ f.take(), f.checks }, { {}, {} })
		end)
	end)

	helpers.it("names the callback that raised", function()
		with_adapter(function(adapter, f)
			adapter.native("probe", "/bin/x", boom, boom)
			helpers.assert_eq({ f.built[2](), f.built[3]() }, { false, false })
			helpers.assert_eq(f.take(), { PREFIX .. "probe completion task callback raised: boom",
				PREFIX .. "probe stream task callback raised: boom" })
		end)
	end)

	helpers.it("asks for the system curl only, and builds it once admitted", function()
		with_adapter(function(adapter, f)
			helpers.assert_true(rawequal(adapter.native("probe", "/curl", nil, {}), f.task))
			f.admitted, f.built = false, nil
			helpers.assert_nil(adapter.native("probe", "/curl", nil, {}))
			helpers.assert_eq({ f.built, f.checks }, { nil, { "probe", "probe" } })
			helpers.assert_eq(f.checks, { "probe", "probe" })
			helpers.assert_true(rawequal(adapter.native("probe", "/bin/x", nil, {}), f.task))
		end)
	end)

	helpers.it("gives no task that was not built, nor one whose environment is not proved", function()
		with_adapter(function(adapter, f)
			f.sanitized = false
			helpers.assert_nil(adapter.native("probe", "/bin/x", nil, {}))
			helpers.assert_eq(f.take(), { PREFIX .. "probe task environment sanitization failed: not proved." })
			f.task, f.sanitized_task = nil, "none"
			helpers.assert_nil(adapter.native("probe", "/bin/x", nil, {}))
			helpers.assert_eq({ f.sanitized_task, f.take() }, { "none", { PREFIX .. "probe task creation returned nil." } })
		end)
	end)
end)

helpers.describe("task lifecycle: a start and a termination", function()
	local HANDLE = "probe task %s received no native handle."
	for _, operation in ipairs({ { "start", "start" }, { "terminate", "termination" } }) do
		local method, name = operation[1], operation[2]
		helpers.it(method .. " answers true for an accepted call only, and logs nothing then", function()
			with_adapter(function(adapter, f)
				for _, accepted in ipairs({ true, 1, "yes", {} }) do
					helpers.assert_eq(adapter[method]({ [method] = function() return accepted end }, "probe"), true)
				end
				helpers.assert_eq(f.take(), {})
				local refused = { [HANDLE:format(name)] = false, ["probe task " .. name .. " raised: boom"] = { [method] = boom },
					["probe task " .. name .. " was refused."] = { [method] = function() return false end } }
				for line, task in pairs(refused) do
					helpers.assert_eq(adapter[method](task, "probe"), false, line)
					helpers.assert_eq(f.take(), { PREFIX .. line })
				end
				helpers.assert_eq(adapter[method]({ [method] = function() end }, "probe"), false)
				helpers.assert_eq(f.take(), { PREFIX .. "probe task " .. name .. " was refused." })
			end)
		end)
	end

	helpers.it("names a task that has no termination", function()
		with_adapter(function(adapter, f)
			for _, task in ipairs({ {}, setmetatable({}, { __index = boom }) }) do
				helpers.assert_eq(adapter.terminate(task, "probe"), false)
				helpers.assert_eq(f.take(), { PREFIX .. "probe task termination method is unavailable." })
			end
		end)
	end)
end)

return true
