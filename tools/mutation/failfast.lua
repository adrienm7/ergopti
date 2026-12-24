--- tools/mutation/failfast.lua

--- ==============================================================================
--- MODULE: First Red Ends A Mutant's Run
--- DESCRIPTION:
--- Loaded through LUA_INIT while a mutant is judged. One red test condemns the
--- mutant, so the test runner ends at the first one instead of running the rest
--- of its list. The runner prints each red as it happens.
--- ==============================================================================

local REDS = { "  FAIL ", "  ! LOAD FAILURE " }

-- The Lua processes a test starts inherit LUA_INIT; only the runner may be ended.
if arg and arg[0] == "tests/run.lua" then
	local show = print
	function print(first, ...)
		show(first, ...)
		for _, red in ipairs(REDS) do
			if type(first) == "string" and first:sub(1, #red) == red then
				io.stdout:flush()
				os.exit(1)
			end
		end
	end
end
