--- tests/unit/ai/ui/menu/models/mutation_ollama/window/test_window_after_failure.lua

--- ==============================================================================
--- MODULE: Ollama Download Window After a Failure
--- DESCRIPTION:
--- The progress window of a failed or abandoned pull must show an end.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.ai.ollama.ollama_pull_fixture").with_fixture

local TOO_OLD = "Error: pull model manifest: 412:\nThe model you are attempting to pull requires a newer version of Ollama."

--- Starts one pull whose caller stays current until told otherwise.
--- @param f table Fixture.
--- @return table seen { success, cancel, current }
local function start(f)
	local seen = { success = 0, cancel = 0, current = true }
	f.manager.pull_model("model-A", "model-A",
		function() seen.success = seen.success + 1 return true end,
		function() seen.cancel = seen.cancel + 1 return true end,
		{ is_current = function() return seen.current end })
	return seen
end

helpers.describe("Ollama download window", function()
	helpers.it("ends the window when Ollama is too old for the model", function()
		with_fixture({}, function(f)
			start(f)
			f.active_tasks.ollama_pull.on_done(1, "", TOO_OLD)
			helpers.assert_eq(f.progress.completes, 1)
		end)
	end)

	for _, code in ipairs({ 0, 1 }) do
		helpers.it("ends the window when the caller left before the pull ended with code " .. code, function()
			with_fixture({}, function(f)
				local seen = start(f)
				seen.current = false
				f.active_tasks.ollama_pull.on_done(code, "", "")
				helpers.assert_eq(f.progress.completes, 1)
			end)
		end)
	end
end)
