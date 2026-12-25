--- tests/support/core/logger/without_luasocket.lua

--- ==============================================================================
--- MODULE: A Host Without LuaSocket
--- DESCRIPTION:
--- Runs a body as if LuaSocket were not installed. A false value in package.loaded
--- is not enough: require searches again for it and finds the module of a host that
--- has one, as the hosted Macs do (2026-12-25).
--- ==============================================================================

--- @param body function
return function(body)
	local preloaded = package.preload["socket"]
	package.preload["socket"] = function() error("LuaSocket is not installed", 0) end
	local ok, failure = pcall(body)
	package.preload["socket"] = preloaded
	if not ok then error(failure, 0) end
end
