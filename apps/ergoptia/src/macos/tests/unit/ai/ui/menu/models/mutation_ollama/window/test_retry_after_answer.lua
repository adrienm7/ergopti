--- tests/unit/ai/ui/menu/models/mutation_ollama/window/test_retry_after_answer.lua

--- ==============================================================================
--- MODULE: Ollama Retry After an Answered Request
--- DESCRIPTION:
--- The Retry button of a failed download must download again even though the
--- request that opened the window has already had its answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.ai.ollama.ollama_pull_fixture").with_fixture

--- Starts one pull whose caller stays current until told otherwise.
--- @param f table Fixture.
--- @return table seen { success, cancel, current }
local function start(f)
	local seen = { success = 0, cancel = 0, current = true }
	f.manager.pull_model("model-A", "model-A",
		function() seen.success = seen.success + 1 return true end,
		function() seen.cancel = seen.cancel + 1 return true end,
		{ is_current = function() return seen.current end,
			_requirement_lifecycle = { adopt = function() return true end, settle = function() end } })
	return seen
end

helpers.describe("Ollama download window Retry", function()
	helpers.it("downloads again on Retry after the request that opened it was answered", function()
		with_fixture({}, function(f)
			local seen = start(f)
			local first = f.active_tasks.ollama_pull
			first.on_done(1, "", "boom")
			seen.current = false
			helpers.assert_eq(f.progress.on_retry(), true)
			local retry = f.timers[#f.timers]
			retry.timer = nil
			retry.callback()
			helpers.assert_true(f.active_tasks.ollama_pull ~= nil and f.active_tasks.ollama_pull ~= first,
				"a second pull owns the slot")
			helpers.assert_eq(seen.cancel, 1, "the answered request hears nothing more")
		end)
	end)
end)
