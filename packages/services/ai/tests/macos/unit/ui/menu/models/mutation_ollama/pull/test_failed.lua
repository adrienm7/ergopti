--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_failed.lua

--- ==============================================================================
--- MODULE: Ollama Manager Failed Download Tests
--- DESCRIPTION:
--- Pins the one notice and log line of each failure cause, and their order of
--- precedence.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local with_running = Runs.downloading
local finished = Runs.finished





-- ==================================
-- ==================================
-- ======= 1/ Failed download =======
-- ==================================
-- ==================================

local function logs_the_last_printed_line()
	finished({ stdout = "first\nlast words\n  ", stderr = nil }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push()",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): last words.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ code = 9 }, {
		"receipt.retire(<Ollama model pull>, 9)",
		"admission.push()",
		"admission.finish(9)",
		"error: The Ollama pull of Model failed (code 9): no output.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ stdout = nil, stderr = "\27[2Kerror: \27[1mbroken\27[0m" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push([2Kerror: [1mbroken[0m)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): error: broken.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function shortens_a_very_long_last()
	with_running({}, function(w)
		w.pull_task.done(1, string.rep("x", 301), "")
		helpers.assert_eq(w.log[4], "error: The Ollama pull of Model failed (code 1): " .. string.rep("x", 300) .. ".",
			"the shortened line")
	end)
end

local function asks_for_an_upgrade_when_ollama()
	finished({ window_open = true, stderr = "Error: 412: this model Requires a newer version of Ollama" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(Error: 412: this model Requires a newer version of Ollama)",
		"admission.finish(1)",
		"warn: The Ollama pull of Model was refused: the installed Ollama is too old (code 1): Error: 412: this model Requires a newer version of Ollama.",
		"notify ollama.upgrade_required_title | ollama.upgrade_required_body | warning",
		"cancel(runtime_upgrade_required)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ window_open = true, stderr = "requires a newer version of ollama" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(requires a newer version of ollama)",
		"admission.finish(1)",
		"warn: The Ollama pull of Model was refused: the installed Ollama is too old (code 1): requires a newer version of ollama.",
		"notify ollama.upgrade_required_title | ollama.upgrade_required_body | warning",
		"cancel(runtime_upgrade_required)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ window_open = true, stderr = "please download the latest version" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(please download the latest version)",
		"admission.finish(1)",
		"warn: The Ollama pull of Model was refused: the installed Ollama is too old (code 1): please download the latest version.",
		"notify ollama.upgrade_required_title | ollama.upgrade_required_body | warning",
		"cancel(runtime_upgrade_required)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ window_open = true, stderr = "412 newer version" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(412 newer version)",
		"admission.finish(1)",
		"warn: The Ollama pull of Model was refused: the installed Ollama is too old (code 1): 412 newer version.",
		"notify ollama.upgrade_required_title | ollama.upgrade_required_body | warning",
		"cancel(runtime_upgrade_required)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ window_open = true, stderr = "newer version 412" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(newer version 412)",
		"admission.finish(1)",
		"warn: The Ollama pull of Model was refused: the installed Ollama is too old (code 1): newer version 412.",
		"notify ollama.upgrade_required_title | ollama.upgrade_required_body | warning",
		"cancel(runtime_upgrade_required)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function needs_both_marks_of_a_refused()
	finished({ stderr = "412" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(412)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): 412.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ stderr = "newer version" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(newer version)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): newer version.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function reports_an_ollama_that_no_longer()
	finished({ stderr = "Could not connect" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(Could not connect)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): Could not connect.",
		"notify ollama.fail_title | ollama.service_disconnected | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ stderr = "dial: Connection refused" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(dial: Connection refused)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): dial: Connection refused.",
		"notify ollama.fail_title | ollama.service_disconnected | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

--- Ends one download with one classified network failure.
local function network(report, options, expected)
	options.prepare = function(w)
		w.network_receipt = { exit = 7 }
		w.network_report = report
		if report == nil then w.modes.report = World.RAISE end
	end
	finished(options, expected)
end

local function shows_the_classified_network_failure()
	local dns = { kind = "failure", cause = "dns", message_key = "network.dns" }
	network(dns, { stderr = "requires a newer version of ollama" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(requires a newer version of ollama)",
		"admission.finish(1)",
		"admission.report({exit=7}, {})",
		"error: The Ollama pull of Model failed (code 1): requires a newer version of ollama.",
		"notify ollama.fail_title | network.dns | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	network({ kind = "offline", cause = "no_route", message_key = "network.offline" }, { code = 6 }, {
		"receipt.retire(<Ollama model pull>, 6)",
		"admission.push()",
		"admission.finish(6)",
		"admission.report({exit=7}, {})",
		"info: The Ollama pull of Model found no network (cause no_route, code 6): no output.",
		"notify ollama.fail_title | network.offline | info",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function falls_back_to_ollama_own()
	network(nil, { stderr = "boom" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(boom)",
		"admission.finish(1)",
		"admission.report({exit=7}, {})",
		"callback 'Ollama owned network admission report' raised: scripted failure [traceback].",
		"error: The Ollama pull of Model failed (code 1): boom.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function names_the_class_and_stage()
	local printed = "OLLAMA_PULL_STATUS pulling x\nOLLAMA_PULL_STATUS verifying\n"
		.. "OLLAMA_PULL_ERROR disk_full y\nOUTCOME error_row\n"
	finished({ stdout = printed }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push()",
		"admission.finish(1)",
		"for_pull(disk_full)",
		"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR disk_full after verifying.",
		"notify ollama.fail_title | pull.disk_full(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ stdout = "OLLAMA_PULL_ERROR offline\nOLLAMA_PULL_ERROR offline\n" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push()",
		"admission.finish(1)",
		"for_pull(offline)",
		"info: The Ollama pull of Model found no network (cause offline, code 1): OLLAMA_PULL_ERROR offline after nil.",
		"notify ollama.fail_title | pull.offline(Model) | info",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ stdout = "OLLAMA_PULL_ERROR other\n" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push()",
		"admission.finish(1)",
		"for_pull(other)",
		"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR other after nil.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function reports_both_failures_when_the_direct()
	finished({ stderr = "PAC-FALLBACK:script" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(PAC-FALLBACK:script)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): PAC-FALLBACK:script.",
		"error: The automatic network configuration was unreachable (script) and the direct connection failed (code 1).",
		"notify ollama.fail_title | network.failure.pac_unreachable_direct_failed | error | clickable",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function opens_the_network_settings_from_the_notice()
	with_running({}, function(w)
		w.pull_task.done(1, "", "PAC-FALLBACK:script")
		w.skip()
		w.returned(w.click())
		w.modes["spawn.start"] = false
		w.returned(w.click())
		w.modes["spawn.handle"] = World.NIL
		w.returned(w.click())
		w.modes["spawn.handle"] = World.RAISE
		w.returned(w.click())
		w.expect({
			"spawn /usr/bin/open {settings:network}",
			"probe.start()",
			"=> true",
			"spawn /usr/bin/open {settings:network}",
			"probe.start()",
			"error: The network settings could not be opened: false.",
			"=> false",
			"spawn /usr/bin/open {settings:network}",
			"error: The network settings could not be opened: false.",
			"=> false",
			"spawn /usr/bin/open {settings:network}",
			"error: The network settings could not be opened: scripted failure.",
			"=> false",
		})
	end)
end

local function reads_the_fallback_mark_in_the_first()
	with_running({}, function(w)
		w.pull_task.chunk(nil, "", string.rep("e", 8190))
		w.pull_task.chunk(nil, "", nil)
		w.pull_task.chunk(nil, "PAC-FALLBACK:stdout", "PAC-FALLBACK:late")
		w.pull_task.chunk(nil, "", "more")
		w.pull_task.done(1, "", "")
		helpers.assert_eq(w.pac_scan, string.rep("e", 8190) .. "PA", "the scanned head")
	end)
	with_running({}, function(w)
		w.pull_task.chunk(nil, "", string.rep("e", 8191))
		w.pull_task.chunk(nil, "", "fg")
		w.pull_task.done(1, "", "")
		helpers.assert_eq(w.pac_scan, string.rep("e", 8191) .. "f", "the last scanned byte")
	end)
end

local function survives_a_notice_that_cannot()
	finished({ code = 1, stderr = "boom", modes = { notify = World.RAISE } }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(boom)",
		"admission.finish(1)",
		"error: The Ollama pull of Model failed (code 1): boom.",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	finished({ code = 15, modes = { notify = World.RAISE } }, {
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"window.complete(false, Model, nil)",
		"cancel(terminated)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function trusts_the_network_report_over_the_managed_class()
	local report = { kind = "failure", cause = "dns", message_key = "network.dns" }
	network(report, { stdout = "OLLAMA_PULL_ERROR offline\n" }, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push()",
		"admission.finish(1)",
		"admission.report({exit=7}, {})",
		"for_pull(offline)",
		"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR offline after nil.",
		"notify ollama.fail_title | network.dns | error",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function guards_the_network_report()
	with_running({}, function(w)
		w.network_receipt = { exit = 7 }
		w.network_report = { kind = "failure", cause = "dns", message_key = "network.dns" }
		w.pull_task.done(1, "", "")
		w.expect_labels({
			"menu_llm.ollama / Ollama owned network admission report",
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull cancellation",
			"menu_llm.ollama / Ollama pull freshness check",
		})
	end)
end

helpers.describe("Ollama manager: failed download", function()
	helpers.it("logs the last printed line, or that there was none", logs_the_last_printed_line)
	helpers.it("shortens a very long last line in the log", shortens_a_very_long_last)
	helpers.it("asks for an upgrade when Ollama is too old for the model", asks_for_an_upgrade_when_ollama)
	helpers.it("needs both marks of a refused version", needs_both_marks_of_a_refused)
	helpers.it("reports an Ollama that no longer answers", reports_an_ollama_that_no_longer)
	helpers.it("shows the classified network failure before any other cause", shows_the_classified_network_failure)
	helpers.it("falls back to Ollama's own words when the network cannot be classified", falls_back_to_ollama_own)
	helpers.it("names the class and stage of a managed failure", names_the_class_and_stage)
	helpers.it("reports both failures when the direct connection failed too", reports_both_failures_when_the_direct)
	helpers.it("opens the network settings from the notice of both failures", opens_the_network_settings_from_the_notice)
	helpers.it("reads the fallback mark in the first 8192 bytes of the errors only", reads_the_fallback_mark_in_the_first)
	helpers.it("survives a notice that cannot be shown", survives_a_notice_that_cannot)
	helpers.it("trusts the network report over the class the download printed",
		trusts_the_network_report_over_the_managed_class)
	helpers.it("guards the network report", guards_the_network_report)
end)
