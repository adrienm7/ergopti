--- _shared/core/process/engine/spawn_args.lua

--- ==============================================================================
--- MODULE: Spawn Arguments
--- DESCRIPTION:
--- Validates a spawn request before any native process object exists. An
--- argument vector becomes an execve(2) argv: every element is a C string and
--- nothing else. The native layers (hs.task, libuv) neither convert a number
--- nor name the offending slot, and an embedded NUL silently launches a
--- shorter word than composed, so the refusal names the slot by INDEX. On the
--- Windows driver the identical defect killed the metrics worker for sixteen
--- days, and the argument index was the only diagnostic that located it
--- (keystats-worker-timings-must-be-strings).
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers' shell runners, which each carried it.
--- 2. Numbers are refused rather than coerced on purpose: the caller knows the
---    intended text (seconds? milliseconds? padded?), this function does not.
--- 3. The reason names the slot, never the bytes, so it is safe to log.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")

local M = {}

--- Validates a spawn request.
--- @param executable any Expected: a non-empty string path.
--- @param args any Expected: a pure array of strings; nil means "no arguments".
--- @return string Empty when admissible, otherwise the refusal reason.
function M.validate(executable, args)
	if type(executable) ~= "string" or executable == "" then
		return "executable must be a non-empty string"
	end
	if executable:find("\0", 1, true) then return "executable must not contain NUL" end
	if args == nil then return "" end
	if type(args) ~= "table" then
		return "args must be a table, got " .. type(args)
	end
	if TableUtil.count(args) ~= #args then
		return "args must be a pure array, not a keyed or sparse table"
	end
	for index = 1, #args do
		if type(args[index]) ~= "string" then
			return string.format("argument %d must be a string, got %s",
				index, type(args[index]))
		end
		if args[index]:find("\0", 1, true) then
			return string.format("argument %d must not contain NUL", index)
		end
	end
	return ""
end

return M
