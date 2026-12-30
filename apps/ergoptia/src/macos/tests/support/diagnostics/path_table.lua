--- tests/support/diagnostics/path_table.lua

--- The table of path ids in a checkout a test only pretends to have. It is
--- data the program under test reads first, so a double answers with the real
--- one: a planted copy would be one more place to change when a folder moves.
local helpers = require("tests.helpers")

local M = {}
M.RELATIVE = "manifest/_generated/paths.lua"

local REAL = require("core.text.engine.repo_root").above(helpers.driver_root(), "ergoptia.macos")
	.. "/" .. M.RELATIVE

--- The text of the real table.
--- @return string
function M.source()
	local handle = assert(io.open(REAL, "r"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A dofile that knows the table of a pretended checkout.
--- @param root string Root of that checkout.
--- @param otherwise function? Runs every other path; the real dofile by default.
--- @return function
function M.dofile(root, otherwise)
	return function(path)
		if path == root .. "/" .. M.RELATIVE then return dofile(REAL) end
		return (otherwise or dofile)(path)
	end
end

return M
