--- tests/unit/core/process/contract/test_task_environment_answers.lua

--- ==============================================================================
--- MODULE: Task Environment Answers
--- DESCRIPTION:
--- The exact answer of the environment adapter for each native call that is
--- missing, refused or raised, and that no later call is made after it.
---
--- WHY:
--- A child started with an environment nobody could prove holds the launcher's
--- log token. The detail is the only trace of which native call refused.
--- ==============================================================================

local helpers = require("tests.helpers")

local ADAPTER = "core.process.adapters.task_environment"
local LAUNCHER = "core.lifecycle.engine.launcher_environment"

--- Runs a body with the real adapter over a scripted launcher contract.
local function with_adapter(body)
	helpers.with_stub_scope({ ADAPTER, LAUNCHER }, function()
		local launcher = {
			child_copy = function(environment, overrides)
				if environment == "bad" then return nil, "copy refused" end
				return { copied = environment, added = overrides }
			end,
			verify_child_copy = function(expected, observed) return expected == observed.held, observed.detail end,
		}
		package.loaded[LAUNCHER] = launcher
		body(require(ADAPTER))
	end)
end

--- A task whose reads answer in turn, and whose write keeps what it was given.
local function task_of(reads, write)
	local task = { held = nil }
	function task:environment()
		local read = table.remove(reads, 1)
		if type(read) == "function" then return read(self) end
		return read
	end
	function task:setEnvironment(value)
		if write then return write() end
		self.held = value
		return self
	end
	return task
end

local function boom() error("boom", 0) end
local function readback(self) return { held = self.held, detail = "proved" } end

helpers.describe("task environment: a task without its native calls", function()
	helpers.it("is refused by the name of what is missing", function()
		with_adapter(function(adapter)
			local raising = function(name)
				return setmetatable({ environment = name ~= "environment" and boom or nil }, { __index = boom })
			end
			for _, case in ipairs({
				{ nil, "native task handle is missing" }, { {}, "native task environment reader is unavailable" },
				{ raising("environment"), "native task environment reader is unavailable" },
				{ { environment = boom }, "native task environment writer is unavailable" },
				{ raising("setEnvironment"), "native task environment writer is unavailable" },
			}) do
				helpers.assert_eq({ adapter.sanitize(case[1]) }, { false, case[2] })
			end
		end)
	end)
end)

helpers.describe("task environment: a native call that fails", function()
	helpers.it("is refused with its cause", function()
		with_adapter(function(adapter)
			for _, case in ipairs({
				{ { boom }, nil, "native task environment read raised: boom" }, { { "bad" }, nil, "copy refused" },
				{ { "env" }, boom, "native task environment write raised: boom" },
				{ { "env" }, function() return false end, "native task environment write was refused" },
				{ { "env" }, function() return nil end, "native task environment write was refused" },
				{ { "env", boom }, nil, "native task environment readback raised: boom" },
			}) do
				local committed, detail = adapter.sanitize(task_of(case[1], case[2]))
				helpers.assert_eq({ committed, detail:match("^[^\n]*") }, { false, case[3] })
			end
		end)
	end)

	helpers.it("answers what the readback proves, additions included", function()
		with_adapter(function(adapter)
			local task, added = task_of({ "env", readback }), { NAME = "value" }
			helpers.assert_eq({ adapter.sanitize(task, added) }, { true, "proved" })
			helpers.assert_eq(task.held, { copied = "env", added = added })
		end)
	end)
end)

return true
