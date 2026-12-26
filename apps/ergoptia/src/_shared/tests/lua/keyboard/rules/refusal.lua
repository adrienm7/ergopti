--- _shared/tests/lua/keyboard/rules/refusal.lua

--- ==============================================================================
--- MODULE: Refusal Assertion
--- DESCRIPTION:
--- A shared rule that refuses bad input says what is wrong and blames the code
--- that handed the input over, so a log names the caller and not the rule.
--- ==============================================================================

--- @param helpers table The driver's assertion functions.
--- @param call function The refused call, made as a plain statement.
--- @param message string Text the refusal carries.
--- @param caller boolean|nil True when the refusal must point at the caller.
return function(helpers, call, message, caller)
	local ok, err = pcall(function() call() end)
	helpers.assert_eq(ok, false, "refused: " .. message)
	helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, "says " .. message .. ", not " .. tostring(err))
	if caller then
		-- `call` is the caller: its own source must be the place the error names.
		local source = debug.getinfo(call, "S").short_src
		helpers.assert_eq(tostring(err):sub(1, #source), source, "blames the caller of the rule")
	end
end
