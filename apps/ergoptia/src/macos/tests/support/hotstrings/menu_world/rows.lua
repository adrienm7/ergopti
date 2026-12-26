--- tests/support/hotstrings/menu_world/rows.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Rows
--- DESCRIPTION:
--- Reads a built menu the way a user does: finds a row by its caption, follows
--- its submenu and clicks it. Both row dialects the menus emit are accepted.
---
--- FEATURES & RATIONALE:
--- 1. The test catalogue echoes locale keys, so a caption is named by its key
---    and no translated sentence is copied into a test.
--- ==============================================================================

local M = {}

--- @return string The visible caption.
function M.title(row) return row.title or row.label or (row.separator and "-") or "" end

--- @return table|nil The rows of the row's submenu.
function M.children(row) return row.menu or row.items or row.submenu end

--- @return function|nil What a click runs.
function M.action(row) return row.fn or row.action end

local function matches(row, text) return M.title(row):sub(1, #text) == text end

--- The first row, at any depth, whose caption starts with `text`.
--- @param rows table
--- @param text string
--- @return table|nil row
function M.find(rows, text)
	for _, row in ipairs(rows or {}) do
		if matches(row, text) then return row end
		local nested = M.find(M.children(row), text)
		if nested then return nested end
	end
	return nil
end

--- As find, but a missing row fails the test.
function M.get(rows, text)
	local row = M.find(rows, text)
	assert(row, "the menu shows no row starting with " .. text)
	return row
end

--- Follows a path of captions, each one searched inside the previous submenu.
function M.path(rows, ...)
	local row
	for _, text in ipairs({ ... }) do
		row = M.get(rows, text)
		rows = M.children(row)
	end
	return row
end

--- Clicks a row, failing when the row cannot be clicked.
function M.click(row)
	local action = M.action(row)
	assert(action, "the row cannot be clicked: " .. M.title(row))
	return action()
end

--- The captions of one level, in menu order.
function M.titles(rows)
	local out = {}
	for index, row in ipairs(rows or {}) do out[index] = M.title(row) end
	return out
end

return M
