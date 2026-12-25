--- tests/unit/ai/engine/ollama/deps/test_deps_checker_tail_utf8.lua

--- ==============================================================================
--- MODULE: Ollama Checker Tail On Accented Text
--- DESCRIPTION:
--- Only the end of a long failing line is shown to the user.
---
--- ROOT CAUSE ENCODED:
--- The end was counted in bytes, so it could begin with the second half of an
--- accented letter, which is not valid UTF-8 and cannot be displayed.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

helpers.describe("Ollama checker tail on accented text", function()
	for offset = 0, 1 do
		helpers.it("begins at a whole letter, with " .. offset .. " plain letters at the end", function()
			F.run(nil, function(state, checker)
				helpers.assert_true(checker.check_and_install_deps(nil))
				-- Under the 400 bytes a kept line may hold, over the 280 shown.
				local line = ("é"):rep(160) .. ("x"):rep(offset)
				state.tasks[1].done(1, "", line .. "\n")
				local message = checker.get_failure_message()
				helpers.assert_not_nil(utf8.len(message), "half a letter")
				helpers.assert_eq(line:sub(-#message), message, "the end of the line is what is shown")
				helpers.assert_true(#message >= 270, "only the split letter is left out")
			end)
		end)
	end
end)
