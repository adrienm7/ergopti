--- _shared/shortcuts/engine/workflows/approval.lua

--- ==============================================================================
--- MODULE: Workflow Approval
--- DESCRIPTION:
--- What an imported workflow may not run before the user approved it in the
--- editor, and the digest that approval is bound to, for the macOS and Linux
--- drivers. The Windows port is in shortcuts/engine/workflows/model.ahk; the
--- `digests` of _shared/tests/corpus/workflows/validation_vectors.json pin both.
--- ==============================================================================

local Sha256 = require("core.crypto.engine.sha256")

local M = {}

-- Between an action and its value in the digest: a control character, which no
-- shell command may hold.
local ACTION_ENTRY_SEPARATOR = "\1"

--- Whether a step of an imported workflow waits for the user's approval: a
--- shell command, or an action that runs a command, a program or a shortcut
--- (steps.json approved_actions).
--- @param step table
--- @param catalogue table Decoded steps.json.
--- @return boolean
function M.needed(step, catalogue)
	if step.kind == "shell" then return true end
	if step.kind ~= "run_action" then return false end
	for _, action in ipairs(catalogue.approved_actions) do
		if action == step.action then return true end
	end
	return false
end

--- What some steps run that needs an approval, in document order (then before
--- else).
--- @param steps table
--- @param catalogue table Decoded steps.json.
--- @param out table Accumulator.
--- @return table
local function commands_of(steps, catalogue, out)
	for _, step in ipairs(steps) do
		if step.kind == "shell" then
			out[#out + 1] = step.command
		elseif M.needed(step, catalogue) then
			-- A shell command holds no control character, so it never spells an action's entry.
			out[#out + 1] = step.action .. ACTION_ENTRY_SEPARATOR .. (step.parameter or "")
		end
		for _, branch in ipairs({ "then", "else", "steps" }) do
			if step[branch] ~= nil then commands_of(step[branch], catalogue, out) end
		end
	end
	return out
end

--- The digest an approval is bound to: SHA-256 of the workflow id, then each
--- of its approved commands after a NUL byte, in document order. nil when
--- nothing needs one. Any edit of a command, or another id, changes it.
--- @param workflow table A valid workflow.
--- @param catalogue table Decoded steps.json.
--- @return string|nil hex
function M.digest(workflow, catalogue)
	local commands = commands_of(workflow.steps, catalogue, {})
	if #commands == 0 then return nil end
	return Sha256.hex(workflow.id .. "\0" .. table.concat(commands, "\0"))
end

return M
