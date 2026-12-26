--- tests/support/ai/models_mutation/ollama/ollama_record.lua

--- ==============================================================================
--- MODULE: Ollama Manager Mutation Record
--- DESCRIPTION:
--- Renders the ordered record of what the Ollama models manager did to its
--- boundaries, and answers the scripted ones.
---
--- FEATURES & RATIONALE:
--- 1. Stable text: tables print in key order, and volatile stack frames and
---    addresses are dropped, so two runs give the same line.
--- 2. Scripted refusals: a mode is an answer, a function that computes it, or a
---    marker that makes the boundary throw or answer nil.
--- ==============================================================================

local M = {}

--- Mode value that makes a boundary throw.
M.RAISE = {}

--- Mode value that makes a boundary answer nil.
M.NIL = {}

--- Mode value that leaves a method out of a native double.
M.ABSENT = {}

--- Renders one value the same way on every run.
--- @param value any
--- @return string text
function M.render(value)
	if type(value) == "table" then
		if value.world_name then return "<" .. value.world_name .. ">" end
		local keys = {}
		for key in pairs(value) do keys[#keys + 1] = key end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local parts = {}
		for _, key in ipairs(keys) do
			parts[#parts + 1] = (type(key) == "number" and "" or tostring(key) .. "=") .. M.render(value[key])
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	if type(value) == "function" then return "<function>" end
	return tostring(value)
end

--- Renders an argument list.
--- @param ... any
--- @return string text
function M.render_all(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = M.render((select(index, ...))) end
	return table.concat(parts, ", ")
end

--- Keeps the fact that an error carried a traceback or a table, drops the
--- volatile frames and addresses.
--- @param text string
--- @return string stable
function M.stable(text)
	text = text:gsub("\nstack traceback:.*$", " [traceback]."):gsub("table: 0x%x+", "table")
	return (text:gsub("[^%s'\"]-%.lua:%d+: ", ""))
end

--- Answers one scripted boundary.
--- @param mode any Scripted answer; nil keeps the default.
--- @param default any Healthy answer.
--- @param ... any Arguments a computed answer receives.
--- @return any
function M.answer(mode, default, ...)
	if mode == nil then return default end
	if mode == M.RAISE then error("scripted failure") end
	if mode == M.NIL then return nil end
	if type(mode) == "function" then return mode(...) end
	return mode
end

--- Raises on the first difference between two ordered records.
--- @param actual table
--- @param expected table
function M.compare(actual, expected)
	for index = 1, math.max(#actual, #expected) do
		if actual[index] ~= expected[index] then
			error(string.format("record line %d: expected %s, got %s\nfull record:\n%s", index,
				tostring(expected[index]), tostring(actual[index]), table.concat(actual, "\n")), 3)
		end
	end
end

return M
