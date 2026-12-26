--- _shared/tests/lua/workflows/workflow_step_value_contract.lua

--- ==============================================================================
--- MODULE: Workflow Step Value and Approval Contract
--- DESCRIPTION:
--- What a workflow step's action receives as its value, which steps are refused
--- before anything runs, and which steps of a workflow wait for the user's
--- approval (and in which order their commands enter its digest), on the macOS
--- and Linux runtimes.
---
--- ROOT CAUSE ENCODED:
--- A value that outlives its step, or a command left out of the digest, would
--- run something the user never approved or typed.
--- ==============================================================================

local Sha256 = require("core.crypto.engine.sha256")

local M = {}

local APPROVAL_MODULE = "shortcuts.engine.workflows.approval"
local STEP_VALUE_MODULE = "shortcuts.engine.workflows.step_value"
local LOGGER_MODULE = "core.logger.engine.shim"

local CATALOGUE = { approved_actions = { "run_command", "run_program" } }

--- Loads the step value module over a recording logger.
--- @return table module, table warnings, function restore
local function load_step_value()
	local previous_logger = package.loaded[LOGGER_MODULE]
	local previous_module = package.loaded[STEP_VALUE_MODULE]
	local warnings = {}
	local logger = setmetatable({
		warn = function(tag, format, ...) warnings[#warnings + 1] = { tag = tag, text = string.format(format, ...) } end,
	}, { __index = function() return function() end end })
	package.loaded[LOGGER_MODULE] = logger
	package.loaded[STEP_VALUE_MODULE] = nil
	local module = require(STEP_VALUE_MODULE)
	package.loaded[LOGGER_MODULE] = previous_logger
	return module, warnings, function() package.loaded[STEP_VALUE_MODULE] = previous_module end
end

--- A driver whose « open_url » and « wrap » take a value.
--- @param StepValue table
--- @return table driver, table seen One entry per dispatched action.
local function driver_of(StepValue)
	local seen = {}
	local driver = {
		parameter_spec = function(action) return (action == "open_url" or action == "wrap") and "text" or nil end,
		validate = function(_, value) return value ~= "bad" end,
		execute = function(action, binding)
			seen[#seen + 1] = { action = action, binding = binding, value = StepValue.read(action),
				other = StepValue.read("wrap_other") }
			return true
		end,
	}
	return driver, seen
end

--- Registers one case over a fresh module, the loaded one restored after it.
--- @param helpers table
--- @return function case(name, body(StepValue, warnings))
local function case_of(helpers)
	return function(name, body)
		helpers.it("workflows: " .. name, function()
			local StepValue, warnings, restore = load_step_value()
			local ok, err = pcall(body, StepValue, warnings)
			restore()
			if not ok then error(err, 0) end
		end)
	end
end

--- What a step's action reads, and which steps are refused.
--- @param helpers table
local function register_values(helpers)
	helpers.describe("workflows: step values", function()
		local case = case_of(helpers)

		case("an action reads its step's value only under its own name and only while it runs", function(StepValue, warnings)
			local driver, seen = driver_of(StepValue)
			helpers.assert_eq(StepValue.read("open_url"), "", "nothing before any step")
			helpers.assert_eq(StepValue.run("open_url", "https://a.invalid", driver), true)
			helpers.assert_eq(seen[1].value, "https://a.invalid")
			helpers.assert_eq(seen[1].other, "", "another action reads nothing")
			helpers.assert_eq(seen[1].binding, StepValue.BINDING)
			helpers.assert_eq(StepValue.BINDING, "workflow_step")
			helpers.assert_eq(StepValue.read("open_url"), "", "the value ends with the step")
			helpers.assert_eq(#warnings, 0)
		end)

		case("an action without a value runs and reads none", function(StepValue, warnings)
			local driver, seen = driver_of(StepValue)
			helpers.assert_eq(StepValue.run("select_all", nil, driver), true)
			helpers.assert_eq(seen[1].value, "")
			helpers.assert_eq(#warnings, 0)
		end)

		case("a step without the value its action takes, or with a refused one, runs nothing", function(StepValue, warnings)
			local driver, seen = driver_of(StepValue)
			driver.validate = function(_, value) return value == "good" end
			helpers.assert_eq(StepValue.run("open_url", nil, driver), false)
			helpers.assert_eq(StepValue.run("open_url", "bad", driver), false)
			helpers.assert_eq(#seen, 0)
			helpers.assert_eq(#warnings, 2)
			helpers.assert_eq(warnings[1].tag, "workflows")
			helpers.assert_eq(warnings[1].text, "A workflow step runs 'open_url' without a valid value.")
		end)

		case("a value given to an action that takes none is refused", function(StepValue, warnings)
			local driver, seen = driver_of(StepValue)
			helpers.assert_eq(StepValue.run("select_all", "text", driver), false)
			helpers.assert_eq(#seen, 0)
			helpers.assert_eq(warnings[1].text, "A workflow step gives a value to 'select_all', which takes none here.")
			helpers.assert_eq(warnings[1].tag, "workflows")
		end)
	end)
end

--- How a step's action ends.
--- @param helpers table
local function register_outcomes(helpers)
	helpers.describe("workflows: step value outcomes", function()
		local case = case_of(helpers)

		case("an action that does not answer true failed", function(StepValue)
			local driver = driver_of(StepValue)
			for _, answer in ipairs({ false, "yes", 1 }) do
				driver.execute = function() return answer end
				helpers.assert_eq(StepValue.run("select_all", nil, driver), false, tostring(answer))
			end
			driver.execute = function() return nil end
			helpers.assert_eq(StepValue.run("select_all", nil, driver), false)
		end)

		case("an action that runs another step gets its own value back afterwards", function(StepValue)
			local driver, after = driver_of(StepValue), nil
			local inner = driver.execute
			driver.execute = function(action, binding)
				if action == "wrap" then
					helpers.assert_eq(StepValue.run("open_url", "inner", {
						parameter_spec = driver.parameter_spec, validate = driver.validate, execute = inner }), true)
					after = StepValue.read("wrap")
				end
				return true
			end
			helpers.assert_eq(StepValue.run("wrap", "outer", driver), true)
			helpers.assert_eq(after, "outer")
		end)

		case("a failing action keeps its error and leaves no value behind", function(StepValue)
			local driver = driver_of(StepValue)
			local failure = { "the action's own error" }
			driver.execute = function() error(failure, 0) end
			local ok, err = pcall(StepValue.run, "open_url", "https://a.invalid", driver)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err == failure, "the same error reaches the caller")
			helpers.assert_eq(StepValue.read("open_url"), "")
			driver.execute = function() error("no window to act on", 0) end
			ok, err = pcall(StepValue.run, "open_url", "https://a.invalid", driver)
			helpers.assert_eq(err, "no window to act on", "the text is not rewritten on the way")
		end)
	end)
end

--- Which steps wait for an approval.
--- @param helpers table
local function register_approval(helpers)
	helpers.describe("workflows: approval", function()
		local Approval = require(APPROVAL_MODULE)

		helpers.it("workflows: only commands, and actions that run one, wait for an approval", function()
			helpers.assert_eq(Approval.needed({ kind = "shell", command = "x" }, CATALOGUE), true)
			helpers.assert_eq(Approval.needed({ kind = "run_action", action = "run_command" }, CATALOGUE), true)
			helpers.assert_eq(Approval.needed({ kind = "run_action", action = "run_program" }, CATALOGUE), true)
			helpers.assert_eq(Approval.needed({ kind = "run_action", action = "select_all" }, CATALOGUE), false)
			helpers.assert_eq(Approval.needed({ kind = "notify", action = "run_command" }, CATALOGUE), false)
		end)

		helpers.it("workflows: the digest covers action steps and their values, then before else", function()
			local steps = {
				{ kind = "run_action", action = "run_program", parameter = "/bin/true" },
				{ kind = "run_action", action = "run_command" },
				{ kind = "run_action", action = "select_all", parameter = "ignored" },
				{ kind = "if", condition = {},
					["else"] = { { kind = "shell", command = "echo else" } },
					["then"] = { { kind = "shell", command = "echo then" } } },
			}
			helpers.assert_eq(Approval.digest({ id = "wf_9", steps = steps }, CATALOGUE),
				Sha256.hex("wf_9\0run_program\1/bin/true\0run_command\1\0echo then\0echo else"))
		end)
	end)
end

--- @param helpers table Driver test API.
function M.register(helpers)
	register_values(helpers)
	register_outcomes(helpers)
	register_approval(helpers)
end

return M
