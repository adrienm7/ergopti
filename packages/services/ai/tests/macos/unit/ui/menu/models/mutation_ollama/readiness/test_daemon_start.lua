--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_daemon_start.lua

--- ==============================================================================
--- MODULE: Ollama Manager Daemon Start Tests
--- DESCRIPTION:
--- Pins the single daemon start, its bounded retries and the reason each
--- refusal gives to the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local Errors = require("diagnostics._generated.adapter_errors")

local HEALTHY = '{"version":"1"}'

local with_probe = Runs.probed
local with_retry = Runs.retrying





-- ===============================
-- ===============================
-- ======= 1/ Daemon start =======
-- ===============================
-- ===============================

--- Settles the daemon start with one refusal.
local function refused(reason, opts, expected)
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		w.returned(w.daemon.on_settled(false, reason))
		w.idle()
		w.expect(expected)
	end, opts)
end

local function names_each_refused_start_to_the_user()
	refused(nil, nil, {
		"notify ollama.fail_title | ollama.daemon_fail | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, restart_failed)",
		"=> ",
		"idle: true",
	})
	refused("restart_refused_elsewhere", nil, {
		"notify ollama.fail_title | ollama.daemon_fail | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(restart_refused_elsewhere)",
		"=> ",
		"idle: true",
	})
	refused(Errors.OLLAMA_EXTERNAL_RUNTIME_MANUAL, nil, {
		"notify ollama.fail_title | ollama.external_manual_start_body | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_external_runtime_manual)",
		"=> ",
		"idle: true",
	})
	refused(Errors.OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION, nil, {
		"notify ollama.fail_title | ollama.daemon_fail | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, restart_failed)",
		"=> ",
		"idle: true",
	})
	refused("restart_command_unavailable", nil, {
		"notify ollama.fail_title | ollama.daemon_fail | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, restart_command_unavailable)",
		"=> ",
		"idle: true",
	})
end

local function leaves_the_notice_to_a_caller()
	refused(nil, { reports_unreachable = true }, {
		"debug: Ollama start failure (ollama.daemon_fail) is reported by its caller.",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, restart_failed)",
		"=> ",
		"idle: true",
	})
	refused(nil, { reports_unreachable = "yes" }, {
		"notify ollama.fail_title | ollama.daemon_fail | error",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, restart_failed)",
		"=> ",
		"idle: true",
	})
end

local function retries_half_a_second_after()
	with_retry(nil, function(w)
		w.expect({
			"timer after 0.5 s",
			"timer observed",
		})
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"=> true",
		})
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
	end)
end

--- Exhausts every retry, then records how the transaction ended.
local function exhausted(opts, expected)
	with_retry(nil, function(w)
		for _ = 1, 29 do
			w.fire(w.timer)
			w.probe.done(7, "")
		end
		local retries, starts = 0, 0
		for _, line in ipairs(w.log) do
			if line == "timer after 0.5 s" then retries = retries + 1 end
			if line == "daemon.ensure_running()" then starts = starts + 1 end
		end
		helpers.assert_eq(retries, 30, "every retry waits for its own timer")
		helpers.assert_eq(starts, 0, "the daemon is started once only")
		w.fire(w.timer)
		w.skip()
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect(expected)
	end, opts)
end

local function gives_up_after_thirty_retries()
	exhausted(nil, {
		"notify ollama.fail_title | ollama.start_fail | error",
		"error: Ollama daemon stayed unavailable after 30 readiness probes.",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, readiness_timeout)",
		"=> false",
		"idle: true",
	})
	exhausted({ reports_unreachable = true }, {
		"debug: Ollama start failure (ollama.start_fail) is reported by its caller.",
		"warn: Ollama daemon stayed unavailable after 30 readiness probes.",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(ollama_unreachable, readiness_timeout)",
		"=> false",
		"idle: true",
	})
end

local function owns_the_acquired_daemon_until_it_is_published()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		w.returned(w.daemon.is_authorized())
		local observed
		local handle = { onSettled = function(observer) observed = observer; w.note("daemon observed"); return true end }
		w.returned(w.daemon.on_acquired(handle))
		w.returned(w.daemon.on_acquired(handle))
		w.idle()
		w.expect({
			"=> true",
			"daemon observed",
			"=> true",
			"=> true",
			"idle: false",
		})
		w.returned(w.daemon.on_settled(false, "daemon refused"))
		w.idle()
		w.expect({
			"notify ollama.fail_title | ollama.daemon_fail | error",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(daemon refused)",
			"=> ",
			"idle: false",
		})
		observed()
		w.idle()
		w.expect({
			"settle child -> true",
			"idle: true",
		})
	end)
end

local function refuses_an_acquired_daemon_it_cannot()
	for _, handle in ipairs({ "text", {}, { onSettled = function() return false end } }) do
		with_probe(nil, function(w)
			w.probe.done(7, "")
			w.skip()
			w.returned(w.daemon.on_acquired(handle))
			w.expect({
				"=> false",
			})
		end)
	end
end

local function revokes_the_start_once_no_caller()
	local current = true
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		current = false
		w.returned(w.daemon.is_authorized())
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> false",
		})
		w.returned(w.daemon.is_authorized())
		w.returned(w.daemon.on_acquired({ onSettled = function() return true end }))
		w.returned(w.daemon.on_settled(true))
		w.idle()
		w.expect({
			"=> false",
			"=> false",
			"=> ",
			"idle: true",
		})
	end, { is_current = function() return current end })
end

local function drops_a_daemon_published_for_callers()
	local current = true
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		current = false
		w.returned(w.daemon.on_settled(true))
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> ",
			"idle: true",
		})
	end, { is_current = function() return current end })
end

local function ignores_a_probe_that_ends_again_beside_the_daemon()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.daemon.on_acquired({ onSettled = function() return true end })
		w.skip()
		w.returned(w.probe.done(7, ""))
		w.expect({
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: daemon start", function()
	helpers.it("names each refused start to the user and to its caller", names_each_refused_start_to_the_user)
	helpers.it("leaves the notice to a caller that reports an unreachable Ollama itself", leaves_the_notice_to_a_caller)
	helpers.it("retries half a second after the daemon was published", retries_half_a_second_after)
	helpers.it("gives up after thirty retries without starting the daemon again", gives_up_after_thirty_retries)
	helpers.it("owns the acquired daemon until it is published", owns_the_acquired_daemon_until_it_is_published)
	helpers.it("refuses an acquired daemon it cannot observe", refuses_an_acquired_daemon_it_cannot)
	helpers.it("revokes the start once no caller is current", revokes_the_start_once_no_caller)
	helpers.it("drops a daemon published for callers that all left", drops_a_daemon_published_for_callers)
	helpers.it("ignores a probe that ends again beside the daemon", ignores_a_probe_that_ends_again_beside_the_daemon)
end)
