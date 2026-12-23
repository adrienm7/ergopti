--- _shared/shortcuts/engine/workflows/step_value.lua

--- ==============================================================================
--- MODULE: Workflow Step Values
--- DESCRIPTION:
--- Runs the action of a run_action step for the macOS and Linux drivers and
--- gives it the value the step carries. A parameterized action reads its value
--- by the binding that runs it, so the step runs under a reserved binding whose
--- value exists only while the action is dispatched.
---
--- FEATURES & RATIONALE:
--- 1. One path for a step and a binding: the same handler runs, with its own
---    checks, refusals, notices and consent.
--- 2. The value is checked with the action's own rule before anything runs.
--- 3. Every handler reads its value synchronously, so nothing is stored in the
---    configuration and a value never outlives its step.
--- 4. A value is never logged: it may be a text or a command line of the user.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "workflows"

--- The binding a step's action runs under, on both drivers.
M.BINDING = "workflow_step"

-- The action and value being dispatched, nil between steps.
local current = nil

--- Runs the action of one step.
--- @param action string
--- @param parameter string|nil The step's value, nil when it has none.
--- @param driver table { parameter_spec(action) -> kind|nil,
---   validate(action, value) -> boolean, execute(action, binding) -> boolean }
--- @return boolean ran False when the step was refused or the action failed.
function M.run(action, parameter, driver)
	local takes_value = driver.parameter_spec(action) ~= nil
	if takes_value and not (parameter ~= nil and driver.validate(action, parameter)) then
		Logger.warn(LOG, "A workflow step runs '%s' without a valid value.", action)
		return false
	end
	if not takes_value and parameter ~= nil then
		Logger.warn(LOG, "A workflow step gives a value to '%s', which takes none here.", action)
		return false
	end
	local outer = current
	current = { action = action, value = parameter }
	local ok, ran = pcall(driver.execute, action, M.BINDING)
	current = outer
	if not ok then error(ran, 0) end
	return ran == true
end

--- The value a step gives to the action being dispatched.
--- @param binding any The binding that reads its value.
--- @param action string
--- @return string|nil value "" for a step's binding outside its own dispatch, nil for any other binding.
function M.read(binding, action)
	if binding ~= M.BINDING then return nil end
	return current ~= nil and current.action == action and current.value or ""
end

return M
