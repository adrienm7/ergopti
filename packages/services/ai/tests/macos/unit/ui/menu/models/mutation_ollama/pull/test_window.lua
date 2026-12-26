--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_window.lua

--- ==============================================================================
--- MODULE: Ollama Manager Download Window Tests
--- DESCRIPTION:
--- Pins the window session a download owns, and the download that goes on
--- without a window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local with_running = Runs.showing





-- ==================================
-- ==================================
-- ======= 1/ Download window =======
-- ==================================
-- ==================================

local function hands_the_window_the_abort()
	with_running(nil, function(w)
		helpers.assert_eq(w.window.options.on_abort, w.deps.mark_download_aborted, "the abort hook")
		helpers.assert_eq(w.window.options.on_retry_start, w.deps.clear_download_abort, "the retry hook")
		helpers.assert_eq(type(w.window.options.on_retry), "function", "the retry")
	end)
end

local function leaves_a_window_another_operation()
	with_running(nil, function(w)
		w.window.session = w.window.session + 1
		w.pull_task.chunk(nil, "one", "")
		w.pull_task.chunk(nil, "two", "")
		w.pull_task.done(1, "", "")
		w.expect({
			"admission.push()",
			"debug: Discarding stale Ollama presentation updates (session=1).",
			"admission.push()",
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"error: The Ollama pull of Model failed (code 1): onetwo.",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"cancel(process_failed)",
		})
	end)
end

local function leaves_a_closed_or_unreadable()
	with_running(nil, function(w)
		w.window.active = false
		w.pull_task.chunk(nil, "one", "")
		w.expect({
			"admission.push()",
			"debug: Discarding stale Ollama presentation updates (session=1).",
		})
	end)
	with_running(nil, function(w)
		w.modes["window.is_active"] = World.RAISE
		w.pull_task.chunk(nil, "one", "")
		w.modes["window.is_active"] = nil
		w.modes["window.session_id"] = World.RAISE
		w.pull_task.chunk(nil, "two", "")
		w.expect({
			"admission.push()",
			"callback 'Ollama progress visibility' raised: scripted failure [traceback].",
			"debug: Discarding stale Ollama presentation updates (session=1).",
			"admission.push()",
			"callback 'Ollama progress session' raised: scripted failure [traceback].",
		})
	end)
end

--- Downloads over a window that cannot be owned.
local function unowned(modes, expected)
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" }, modes = modes }, function(w)
		w.pull()
		w.pull_task.chunk(nil, "one", "")
		w.returned(w.pull_task.done(15, "", ""))
		w.expect(expected)
	end)
end

local function downloads_without_a_window_it_cannot()
	unowned({ ["window.show"] = false }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ ["window.show"] = World.RAISE }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"callback 'Ollama progress show' raised: scripted failure [traceback].",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
end

local function downloads_without_a_window_session_it_cannot_read()
	unowned({ ["window.session_id"] = World.RAISE }, {
		"prelude(OLLAMA-PULL)",
		"callback 'Ollama progress prior session' raised: scripted failure [traceback].",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ ["window.session_id"] = "1" }, {
		"prelude(OLLAMA-PULL)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ ["window.session_id"] = -1 }, {
		"prelude(OLLAMA-PULL)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ ["window.session_id"] = 0.5 }, {
		"prelude(OLLAMA-PULL)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
end

local function downloads_without_a_window_whose()
	unowned({ ["window.session_id"] = 3 }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"error: Ollama progress window returned no valid operation session.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	local reads = 0
	local jumping = function() reads = reads + 1; return reads * 2 end
	unowned({ ["window.session_id"] = jumping }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"error: Ollama progress window returned no valid operation session.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	local failing = 0
	local vanishing = function()
		failing = failing + 1
		if failing > 1 then error("scripted failure") end
		return 0
	end
	unowned({ ["window.session_id"] = vanishing }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"callback 'Ollama progress session acquisition' raised: scripted failure [traceback].",
		"error: Ollama progress window returned no valid operation session.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
end

local function downloads_without_a_window_module()
	unowned({ window = false }, {
		"prelude(OLLAMA-PULL)",
		"error: Ollama progress window requires session ownership APIs.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ window = function(window) window.session_id = nil; return window end }, {
		"prelude(OLLAMA-PULL)",
		"error: Ollama progress window requires session ownership APIs.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
	unowned({ window = function(window) window.is_active = nil; return window end }, {
		"prelude(OLLAMA-PULL)",
		"error: Ollama progress window requires session ownership APIs.",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
end

local function downloads_without_a_window_that_closed()
	unowned({ ["window.is_active"] = false }, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"debug: Discarding stale Ollama presentation updates (session=1).",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
		"admission.push()",
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"cancel(terminated)",
		"=> false",
	})
end

helpers.describe("Ollama manager: download window", function()
	helpers.it("hands the window the abort and retry hooks of the menu", hands_the_window_the_abort)
	helpers.it("leaves a window another operation took over alone, and says so once", leaves_a_window_another_operation)
	helpers.it("leaves a closed or unreadable window alone", leaves_a_closed_or_unreadable)
	helpers.it("downloads without a window it cannot own", downloads_without_a_window_it_cannot)
	helpers.it("downloads without a window session it cannot read", downloads_without_a_window_session_it_cannot_read)
	helpers.it("downloads without a window whose session did not advance by one", downloads_without_a_window_whose)
	helpers.it("downloads without a window module, or one without sessions", downloads_without_a_window_module)
	helpers.it("downloads without a window that closed while it opened", downloads_without_a_window_that_closed)
end)
