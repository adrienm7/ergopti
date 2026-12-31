--- common/tests/lua/core/runner_files.lua

--- ==============================================================================
--- MODULE: Lua Runner Test-File Selection
--- DESCRIPTION:
--- Narrows a runner's complete module inventory to the test files listed in a
--- UTF-8 file, one path relative to the driver root per line. verify-change
--- runs the test files of the features a change touches this way, on macOS and
--- Linux alike.
---
--- FEATURES & RATIONALE:
--- 1. The selection keeps the runner's own order, so a narrowed run replays the
---    same sequence the complete suite would.
--- 2. A listed file the runner did not discover is refused: a typo or a moved
---    test must fail the run, never shrink it to the remaining files.
--- ==============================================================================

local M = {}

--- Converts one listed path to the dotted module name the runners require.
--- @param line string Path relative to the driver root, e.g. tests/unit/x/test_y.lua.
--- @return string module_name Dotted module name.
local function module_of(line)
	local path = line:gsub("\\", "/"):gsub("^%./", "")
	assert(path:match("%.lua$"), "a --files entry must name a .lua file: " .. line)
	return (path:gsub("%.lua$", ""):gsub("/", "."))
end

--- Reads a --files list and keeps the listed modules of the inventory.
--- @param module_names string[] Complete inventory, in run order.
--- @param list_path string UTF-8 list file.
--- @return string[] selected Listed modules, in inventory order.
function M.select(module_names, list_path)
	assert(type(list_path) == "string" and list_path ~= "", "--files requires a list file")
	local handle, open_error = io.open(list_path, "rb")
	assert(handle, "--files list cannot be read: " .. tostring(open_error))
	local text = handle:read("*a")
	handle:close()
	text = text:gsub("^\239\187\191", "")
	local wanted, count = {}, 0
	for line in text:gmatch("[^\r\n]+") do
		local trimmed = line:match("^%s*(.-)%s*$")
		if trimmed ~= "" then
			local module_name = module_of(trimmed)
			if not wanted[module_name] then count = count + 1 end
			wanted[module_name] = true
		end
	end
	assert(count > 0, "--files list names no test file: " .. list_path)
	local selected, found = {}, {}
	for _, module_name in ipairs(module_names) do
		if wanted[module_name] then
			selected[#selected + 1] = module_name
			found[module_name] = true
		end
	end
	for module_name in pairs(wanted) do
		assert(found[module_name], "--files entry is not a discovered test module: " .. module_name)
	end
	return selected
end

-- What an observed run looks for among the files it opens (tools/optitest/src/opened_files.cjs).
local MARK = "/optitest/mark/"

--- Says that the files opened from now on are those of one test module.
--- @param module_name string Dotted module name.
function M.begin(module_name)
	local handle = io.open(MARK .. module_name, "rb")
	assert(handle == nil, "the mark of a test module is not a file: " .. module_name)
end

-- The Park-Miller generator the AutoHotkey runner uses too (_SelectShuffled):
-- every product stays an exact integer in a Lua double.
local SHUFFLE_MULTIPLIER = 16807
local SHUFFLE_MODULUS = 2147483647

--- Orders modules by a seed, so an order that turns a test red can be replayed.
--- @param module_names string[] Modules to run; left as they are.
--- @param seed_text string A whole number from 1 to 2147483646.
--- @return string[] shuffled The same modules in the seed's order.
function M.shuffle(module_names, seed_text)
	local state = tostring(seed_text):match("^[1-9]%d*$") and tonumber(seed_text)
	assert(state and state < SHUFFLE_MODULUS, "--shuffle requires a whole number from 1 to 2147483646")
	local shuffled = {}
	for index, name in ipairs(module_names) do shuffled[index] = name end
	for index = #shuffled, 2, -1 do
		state = (state * SHUFFLE_MULTIPLIER) % SHUFFLE_MODULUS
		local other = state % index + 1
		shuffled[index], shuffled[other] = shuffled[other], shuffled[index]
	end
	return shuffled
end

return M
