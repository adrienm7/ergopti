--- _shared/tests/lua/core/runner_red_file.lua

--- ==============================================================================
--- MODULE: Lua Runner Red-Module Receipt
--- DESCRIPTION:
--- Writes how many test modules a run loaded and which of them are red, for a
--- caller that re-runs the red ones alone. The Lua shard runner
--- (run-lua-shards.cjs) passes its path with --red-file=.
---
--- FEATURES & RATIONALE:
--- 1. The receipt ends with a "complete" line. A run that died, or whose verdict
---    is red for a reason no module owns, writes none: its caller then treats
---    every module it asked for as red.
--- ==============================================================================

local M = {}

--- Serializes a finished run.
--- @param total number Modules the run loaded.
--- @param failures table[] Recorded failures, each with its owning module or name.
--- @return string|nil receipt Nil when a failure names no owner.
function M.receipt(total, failures)
	local lines, seen = { "modules " .. tostring(total) }, {}
	for _, failure in ipairs(failures) do
		local owner = failure.module
		if type(owner) ~= "string" or owner == "" or owner:find("[\r\n]") then return nil end
		if not seen[owner] then
			seen[owner] = true
			lines[#lines + 1] = "red " .. owner
		end
	end
	lines[#lines + 1] = "complete"
	return table.concat(lines, "\n") .. "\n"
end

--- Writes the receipt of a finished run, unless its red has no owning module.
--- @param path string|nil Receipt path; nil when no caller asked for one.
--- @param total number Modules the run loaded.
--- @param results table { failed, failures } of the runner's helpers.
--- @param unowned boolean Whether the run is red for a reason no module owns.
function M.publish(path, total, results, unowned)
	if path == nil or unowned then return end
	if results.failed > 0 and #results.failures == 0 then return end
	local text = M.receipt(total, results.failures)
	if not text then return end
	local handle, open_error = io.open(path, "wb")
	assert(handle, "the red-module receipt cannot be written: " .. tostring(open_error))
	assert(handle:write(text))
	assert(handle:close())
end

return M
