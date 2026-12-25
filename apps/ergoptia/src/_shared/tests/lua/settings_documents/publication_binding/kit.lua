--- _shared/tests/lua/settings_documents/publication_binding/kit.lua

--- ==============================================================================
--- MODULE: Binding Publication Vector Helpers
--- DESCRIPTION:
--- The package swap and the refusal assertion the publication vectors share.
--- ==============================================================================

--- Runs body with one package.loaded entry replaced, then restores it.
--- @param name string Package name.
--- @param value any Temporary entry.
--- @param body function Observed work.
local function with_loaded(name, value, body)
	local previous = package.loaded[name]
	package.loaded[name] = value
	local called, failure = xpcall(body, debug.traceback)
	package.loaded[name] = previous
	if not called then error(failure, 0) end
end

--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end

--- The refusal assertion of one suite.
--- @param helpers table Driver test API.
--- @return function refuses
local function asserter(helpers)
	local eq = helpers.assert_eq
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return refuses
end

return { with_loaded = with_loaded, reason = reason, asserter = asserter }
