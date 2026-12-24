--- tests/support/module_isolation.lua

--- ==============================================================================
--- MODULE: Test Module Isolation
--- DESCRIPTION:
--- Removes every cached production module whose source resolves inside either
--- the Hammerspoon driver or the shared Lua tree before the next test file
--- (_shared/tests/lua/core_lifecycle/module_isolation.lua), and gives it a fresh hs stub.
--- ==============================================================================

local M = {}

local Isolation = require("tests.lua.core_lifecycle.module_isolation")

M.capture_test_library = Isolation.capture_test_library

--- Cold-starts every production module for the next test file.
--- The bare shared logger core retains its process-lifetime identity, but its
--- cross-test diagnostic state is cleared below.
--- @param driver_root string Absolute Hammerspoon driver root.
--- @param shared_lua string Absolute shared Lua root.
function M.purge(driver_root, shared_lua)
	for _, key in ipairs(Isolation.production_modules(driver_root, shared_lua)) do
		if key ~= "core.logger.engine" then package.loaded[key] = nil end
	end

	package.loaded["hs"] = nil
	package.loaded["tests.stubs.hs"] = nil
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	-- A production module can require("hs.task") instead of reading the global.
	-- Those entries resolve to no file, so the sweep above never reaches them: a
	-- double one test file put there was the next file's hs.task. Point each at
	-- the fresh stub's own member, or drop it when the stub has none.
	local hs_keys = {}
	for key in pairs(package.loaded) do
		if type(key) == "string" and key:match("^hs%.") then hs_keys[#hs_keys + 1] = key end
	end
	for _, key in ipairs(hs_keys) do
		local member = hs_stub
		for part in key:sub(4):gmatch("[^.]+") do
			member = type(member) == "table" and member[part] or nil
		end
		package.loaded[key] = member
	end

	local ok_core, core = pcall(require, "core.logger.engine")
	if ok_core and type(core) == "table" then
		pcall(core.reset_dedup)
		pcall(core.ring_buffer_clear)
	end
end

return M
