--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_stale_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Manager Stale Download Outcomes
--- DESCRIPTION:
--- What a download whose caller went away still owes: no second cancellation
--- from its armed retry, and a window that reports how the pull really ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

--- Counts the recorded lines starting with `prefix`.
local function count(w, prefix)
	local n = 0
	for _, line in ipairs(w.log) do
		if line:find(prefix, 1, true) == 1 then n = n + 1 end
	end
	return n
end

helpers.describe("Ollama manager: stale download outcomes", function()
	helpers.it("tells a caller that went away nothing more when its armed retry fires", function()
		World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
			local fresh = Runs.freshness()
			w.pull({ is_current = fresh.is_current })
			w.pull_task.done(1, "", "")
			w.window.options.on_retry()
			fresh.left = 0
			w.skip()
			w.fire(w.timer)
			helpers.assert_eq(count(w, "cancel("), 0)
			helpers.assert_eq(count(w, "task 'Ollama model pull'"), 0)
		end)
	end)

	helpers.it("arms no retry for a caller that already went away", function()
		World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
			local fresh = Runs.freshness()
			w.pull({ is_current = fresh.is_current })
			w.pull_task.done(1, "", "")
			fresh.left = 0
			w.skip()
			helpers.assert_eq(w.window.options.on_retry(), false)
			helpers.assert_eq(count(w, "timer after"), 0)
		end)
	end)

	for code, shown in pairs({ [0] = "true", [1] = "false" }) do
		helpers.it("closes the window of an abandoned pull ended with code " .. code, function()
			World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
				local fresh = Runs.freshness()
				w.pull({ is_current = fresh.is_current })
				fresh.left = 0
				w.skip()
				w.pull_task.done(code, "", "")
				helpers.assert_eq(count(w, "window.complete(" .. shown .. ", Model"), 1)
			end)
		end)
	end

	helpers.it("shows an outdated-runtime pull as failed in its window", function()
		World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
			w.pull()
			w.skip()
			w.pull_task.done(1, "", "Error: pull requires a newer version of Ollama")
			helpers.assert_eq(count(w, "window.complete(false, Model"), 1)
		end)
	end)

	helpers.it("shows a one-character last line of the pull", function()
		World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
			w.pull()
			w.skip()
			w.pull_task.chunk(nil, "y\n", "")
			helpers.assert_eq(count(w, "window.update(0, nil, nil, y)"), 1)
		end)
	end)

	helpers.it("starts no cleanup from inside the completion that is settling the pull", function()
		Runs.pending(nil, function(w)
			local inside
			w.modes["receipt.retire"] = function()
				inside = w.clean()
				return false
			end
			w.pull_task.done(78, "", "")
			helpers.assert_eq(inside, false)
			helpers.assert_eq(count(w, "task 'Ollama pending pull cleanup'"), 0)
		end, false)
	end)
end)
