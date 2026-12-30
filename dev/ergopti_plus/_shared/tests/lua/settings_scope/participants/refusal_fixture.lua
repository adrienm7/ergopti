--- _shared/tests/lua/settings_scope/participants/refusal_fixture.lua

--- ==============================================================================
--- MODULE: Scope Refusal Assertions
--- DESCRIPTION:
--- Compares a refusal without the source position the runtime puts before it.
--- ==============================================================================

--- @param helpers table Driver test API.
--- @return function refuses(message, call, label)
return function(helpers)
	--- The refusal text without the source position the runtime puts before it.
	local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
	local function refuses(message, call, label)
		helpers.assert_eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return refuses
end
