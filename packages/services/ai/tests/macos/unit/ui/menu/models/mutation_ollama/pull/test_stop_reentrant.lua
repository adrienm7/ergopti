--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_stop_reentrant.lua

--- ==============================================================================
--- MODULE: Ollama Manager Re-entrant Stop Tests
--- DESCRIPTION:
--- Pins a download that is canceled, ended or paused from inside the native call
--- that starts it, closes its request or launches its cleanup.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local CLEANUP = "Ollama pending pull cleanup"
local OWNER = "Ollama requirement pull"

--- Counts the recorded lines starting with `prefix`.
local function count(w, prefix)
	local n = 0
	for _, line in ipairs(w.log) do
		if line:find(prefix, 1, true) == 1 then n = n + 1 end
	end
	return n
end

local function refuses_a_download_canceled_inside_its_start()
	Runs.over_binary({ path = "/opt/ollama", source = "homebrew" }, nil, function(w)
		w.modes[PULL .. ".start"] = function()
			helpers.assert_eq(w.window.options.on_cancel(), true, "the cancellation")
			return true
		end
		helpers.assert_eq(w.manager.pull_model("Model", "tag"), false)
		helpers.assert_eq(count(w, "terminate '" .. PULL .. "'"), 1)
	end)
end

local function arms_no_retry_after_a_request_that_could_not_be_closed()
	World.run(nil, function(w)
		w.modes[PULL .. ".closeInput"] = function(task)
			task.done(1, "", "")
			return false
		end
		helpers.assert_eq(w.manager.pull_model("Model", "tag"), false)
		helpers.assert_eq(w.window.options.on_retry(), false)
		helpers.assert_eq(#w.timers, 0)
	end)
end

local function drops_output_that_follows_a_request_that_could_not_be_closed()
	World.run(nil, function(w)
		local streaming
		w.modes[PULL .. ".closeInput"] = function(task)
			w.deps.active_tasks.ollama_pull = { world_name = "other" }
			w.modes["window.is_active"] = function()
				streaming = task.chunk(nil, "late", "")
				return true
			end
			return false
		end
		helpers.assert_eq(w.manager.pull_model("Model", "tag"), false)
		helpers.assert_eq(streaming, true, "the native stream is read to its end")
		helpers.assert_eq(count(w, "window.update(0, nil, nil, late)"), 0)
	end)
end

local function signals_a_helper_paused_inside_its_refused_start_once()
	Runs.pending(nil, function(w)
		w.modes[CLEANUP .. ".start"] = function()
			w.pauses[OWNER]()
			return false
		end
		helpers.assert_eq(w.clean(), false)
		helpers.assert_eq(count(w, "terminate '" .. CLEANUP .. "'"), 1)
		helpers.assert_eq(count(w, "signal '" .. CLEANUP .. "'"), 0)
	end)
end

helpers.describe("Ollama manager: download stopped from inside a native call", function()
	helpers.it("reports a download canceled inside its own start as refused",
		refuses_a_download_canceled_inside_its_start)
	helpers.it("arms no retry for a download that ended while its request could not be closed",
		arms_no_retry_after_a_request_that_could_not_be_closed)
	helpers.it("drops the output that follows a request that could not be closed",
		drops_output_that_follows_a_request_that_could_not_be_closed)
	helpers.it("stops a cleanup helper paused inside its refused start only once",
		signals_a_helper_paused_inside_its_refused_start_once)
end)
