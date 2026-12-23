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
--- C declarations are the one state that outlives package.loaded: LuaJIT refuses
--- to define a struct twice, so a module loaded again answered « this feature is
--- missing » without a word. The same text declared again is therefore done.
--- ==============================================================================

local M = {}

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
	if module_name:match("^tests?%.") then return false end
	if type(package.searchpath) ~= "function" then
		error("package.searchpath is required for cross-file test isolation", 2)
	end
	local source_path = package.searchpath(module_name, package.path)
	return source_path ~= nil
		and (is_within(source_path, driver_root) or is_within(source_path, shared_lua))
end

--- Names the production modules now in package.loaded.
--- @param driver_root string Absolute driver root.
--- @param shared_lua string Absolute shared Lua root.
--- @return string[] keys
function M.production_modules(driver_root, shared_lua)
	assert(type(driver_root) == "string" and driver_root ~= "", "driver_root must be a non-empty string")
	assert(type(shared_lua) == "string" and shared_lua ~= "", "shared_lua must be a non-empty string")
	local keys = {}
	for key in pairs(package.loaded) do
		if type(key) == "string" and resolves_inside_project(key, driver_root, shared_lua) then
			keys[#keys + 1] = key
		end
	end
	return keys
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

--- Remembers the production modules a runner has loaded for its test files.
--- @param driver_root string Absolute driver root.
--- @param shared_lua string Absolute shared Lua root.
--- @return function restore Puts package.loaded back to them, before each file.
function M.capture(driver_root, shared_lua)
	accept_repeated_declarations()
	local kept = {}
	for _, key in ipairs(M.production_modules(driver_root, shared_lua)) do kept[key] = package.loaded[key] end
	return function()
		for _, key in ipairs(M.production_modules(driver_root, shared_lua)) do package.loaded[key] = nil end
		for key, module in pairs(kept) do package.loaded[key] = module end
	end
end

return M
