--- _shared/tests/lua/core_lifecycle/module_isolation.lua

--- ==============================================================================
--- MODULE: Test Module Isolation
--- DESCRIPTION:
--- Gives every test file the same production modules, whatever ran before it.
--- A file that left a double, a half-loaded module or a state behind changed the
--- answer of later files, so a red depended on the order of the run: one Linux
--- file turned 25 tests of five others red.
---
--- Namespaces are deliberately not enumerated: a module belongs to the project
--- when its source resolves inside the driver or the shared tree, so a new one
--- inherits the isolation.
---
--- The helper modules of the tests start again too. One that stayed loaded kept
--- the production modules it had required, so it no longer loaded them for the
--- next file: a graph was then built with that file's doubles. Only what the
--- runner loaded for itself (assertion counters, guards) lives as long as it.
---
--- C declarations are the one state that outlives package.loaded: LuaJIT refuses
--- to define a struct twice, so a module loaded again answered « this feature is
--- missing » without a word. The same text declared again is therefore done.
---
--- A module the runner keeps also keeps its state. The logger's is put back: a file
--- that raised its level hid the lines between two equal errors of a later one,
--- which the logger then counted once.
--- ==============================================================================

local M = {}

local DriverTests = require("tests.lua.core_lifecycle.driver_tests")

local function normalize(path)
	if type(path) ~= "string" then return nil end
	return path:gsub("\\", "/"):gsub("/+$", "")
end

local function is_within(path, root)
	path = normalize(path)
	root = normalize(root)
	if not path or not root or root == "" then return false end
	return path == root or path:sub(1, #root + 1) == root .. "/"
end

local function resolves_inside_project(module_name, driver_root, shared_lua)
	if DriverTests.loads(module_name) then return true end
	if type(package.searchpath) ~= "function" then
		error("package.searchpath is required for cross-file test isolation", 2)
	end
	local source_path = package.searchpath(module_name, package.path)
	return source_path ~= nil
		and (is_within(source_path, driver_root) or is_within(source_path, shared_lua))
end

--- Names the loaded modules of one kind whose source belongs to the project.
--- @param of_tests boolean Test modules when true, production modules otherwise.
local function loaded_modules(driver_root, shared_lua, of_tests)
	assert(type(driver_root) == "string" and driver_root ~= "", "driver_root must be a non-empty string")
	assert(type(shared_lua) == "string" and shared_lua ~= "", "shared_lua must be a non-empty string")
	local keys = {}
	for key in pairs(package.loaded) do
		if type(key) == "string" and (key:match("^tests?%.") ~= nil) == of_tests
			and resolves_inside_project(key, driver_root, shared_lua) then
			keys[#keys + 1] = key
		end
	end
	return keys
end

--- Names the production modules now in package.loaded.
--- @param driver_root string Absolute driver root.
--- @param shared_lua string Absolute shared Lua root.
--- @return string[] keys
function M.production_modules(driver_root, shared_lua)
	return loaded_modules(driver_root, shared_lua, false)
end

--- Remembers the test modules a runner has loaded for itself.
--- @param driver_root string Absolute driver root.
--- @param shared_lua string Absolute shared Lua root.
--- @return function drop Forgets every other test module, before each file.
function M.capture_test_library(driver_root, shared_lua)
	local kept = {}
	for _, key in ipairs(loaded_modules(driver_root, shared_lua, true)) do kept[key] = true end
	return function()
		for _, key in ipairs(loaded_modules(driver_root, shared_lua, true)) do
			if not kept[key] then package.loaded[key] = nil end
		end
	end
end

--- Lets a module that declares C types be loaded once per test file.
local function accept_repeated_declarations()
	local ok, ffi = pcall(require, "ffi")
	-- Plain Lua (the macOS suite) has no FFI
	if not ok or ffi.repeated_declarations_accepted then return end
	local declare, declared = ffi.cdef, {}
	ffi.repeated_declarations_accepted = true
	ffi.cdef = function(text, ...)
		if select("#", ...) == 0 and declared[text] then return end
		declare(text, ...)
		-- Only what LuaJIT accepted: a refused text is refused again
		declared[text] = true
	end
end

--- Remembers how the kept logger was set.
--- @param kept table The modules the runner keeps, by name.
--- @return function restore Sets it back and forgets the lines it was folding.
local function capture_logger(kept)
	for name, logger in pairs(kept) do
		if name:match("^core%.logger%.engine") and type(logger) == "table" and type(logger.set_level) == "function"
			and type(logger.get_level) == "function" and type(logger.reset_dedup) == "function"
			and type(logger.disable_repeat_collapsing) == "function" then
			local level = logger.get_level()
			return function()
				logger.set_level(level)
				logger.reset_dedup()
				logger.disable_repeat_collapsing()
			end
		end
	end
	return function() end
end

--- Remembers the production modules a runner has loaded for its test files.
--- @param driver_root string Absolute driver root.
--- @param shared_lua string Absolute shared Lua root.
--- @return function restore Puts package.loaded back to them, before each file.
function M.capture(driver_root, shared_lua)
	accept_repeated_declarations()
	local kept = {}
	for _, key in ipairs(M.production_modules(driver_root, shared_lua)) do kept[key] = package.loaded[key] end
	local drop_test_modules = M.capture_test_library(driver_root, shared_lua)
	local restore_logger = capture_logger(kept)
	return function()
		drop_test_modules()
		for _, key in ipairs(M.production_modules(driver_root, shared_lua)) do package.loaded[key] = nil end
		for key, module in pairs(kept) do package.loaded[key] = module end
		restore_logger()
	end
end

return M
