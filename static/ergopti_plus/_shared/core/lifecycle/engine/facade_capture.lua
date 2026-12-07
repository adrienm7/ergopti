--- _shared/core/lifecycle/engine/facade_capture.lua

--- ==============================================================================
--- MODULE: Facade Capture
--- DESCRIPTION:
--- Captures a module's facade and the functions a caller reads from it at
--- load, then answers later whether that facade is still the one registered
--- under its name, unmodified, without invoking anything a replacement brought.
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: the macOS and Linux tray builders each
---    spelled the same withdrawal check over the shared menu renderer.
--- 2. Raw reads only: rawget on package, package.loaded and the facade, so a
---    metatable or a replaced field can neither vouch for itself nor run.
--- 3. The caller captures M.current with the facade, at load: a later change
---    to this module's own table cannot weaken a check already captured.
--- ==============================================================================

local M = {}

--- Captures a facade and the functions the caller will read from it.
--- @param module_name string The facade's package name.
--- @param module any The facade as the caller required it (nil when it failed to load).
--- @param fields table Array of the function names the caller reads.
--- @return table captured { modules, module_name, module, fields, fns = name -> function|false }.
function M.capture(module_name, module, fields)
	local captured = { modules = package.loaded, module_name = module_name, module = module, fields = fields, fns = {} }
	for _, field in ipairs(fields) do
		captured.fns[field] = type(module) == "table" and rawget(module, field)
	end
	return captured
end

--- Whether a captured facade is still current: the same plain table registered
--- in the same package.loaded, every captured function still in place.
--- @param captured table A M.capture result.
--- @return boolean current
function M.current(captured)
	local module = captured.module
	if not (type(module) == "table" and getmetatable(module) == nil
		and rawget(package, "loaded") == captured.modules
		and rawget(captured.modules, captured.module_name) == module) then return false end
	for _, field in ipairs(captured.fields) do
		local fn = captured.fns[field]
		if type(fn) ~= "function" or rawget(module, field) ~= fn then return false end
	end
	return true
end

return M
