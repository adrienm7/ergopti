--- tests/unit/diagnostics/ui/healthcheck/test_bridge_ownership_mutants.lua

--- ==============================================================================
--- MODULE: Diagnostics Bridge Ownership Edges (Linux)
--- DESCRIPTION:
--- Re-entrant page messages and stale callbacks: an action or a page that was
--- superseded while the bridge was calling a collaborator stops there, and a
--- retired probe answer changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.support.diagnostics.healthcheck_bridge")

local with_bridge, logged, page, ready = Bridge.with_bridge, Bridge.logged, Bridge.page, Bridge.ready

local OPEN = { action = "open_path", id = "logs_dir" }

--- Sends one message from the current page.
local function send(bridge, w, payload) return bridge.on_message(payload, {}, page(w)) end

--- Replaces the probe runner: counts starts, keeps the state, runs the hooks.
local function scripted_probes(w)
	w.starts = 0
	package.loaded["diagnostics.ui.healthcheck.probes"].start = function(_, _, state, publish)
		w.starts, w.publish, w.probe_state = w.starts + 1, publish, state
		if w.on_start then w.on_start() end
		return { cancel = function()
			w.cancels = w.cancels + 1
			local hook = w.on_probe_cancel
			w.on_probe_cancel = nil
			if hook then hook() end
		end }
	end
end

--- Arranges for one collaborator's cancellation to send another action.
local function supersede_during(bridge, w, cancellation)
	local answered = {}
	local function supersede() answered[#answered + 1] = send(bridge, w, OPEN) or true end
	if cancellation == "probes" then
		w.on_probe_cancel = supersede
	else
		w.perform = function()
			w.perform = nil
			return { cancel = supersede }
		end
		send(bridge, w, OPEN)
	end
	return answered
end

helpers.describe("diagnostics bridge (linux): a superseded action stops", function()
	for _, action in ipairs({ "cancel", "refresh", "close", "ready" }) do
		for _, cancellation in ipairs({ "request", "probes" }) do
			helpers.it(action .. " superseded while cancelling the " .. cancellation, function()
				with_bridge(function(bridge, w)
					scripted_probes(w)
					ready(bridge, w)
					local answered = supersede_during(bridge, w, cancellation)
					helpers.assert_nil(send(bridge, w, action == "ready" and "ready" or { action = action }))
					helpers.assert_eq(#answered, 1, "the superseding action ran")
					helpers.assert_eq(w.starts, 1, "nothing restarted")
					helpers.assert_nil(w.closed)
				end)
			end)
		end
	end
end)

helpers.describe("diagnostics bridge (linux): a superseded page stops", function()
	helpers.it("builds no first message once the window moved on during collection", function()
		with_bridge(function(bridge, w)
			scripted_probes(w)
			local build, asked = bridge.build_snapshot, 0
			package.loaded["diagnostics.ui.healthcheck.report"].redaction_context = function()
				asked = asked + 1
				return {}
			end
			bridge.build_snapshot = function(...)
				w.epoch = 99
				return build(...)
			end
			helpers.assert_nil(bridge.on_message("ready", {}, { epoch = 7 }))
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("starts no probe once the window moved on during the first message", function()
		with_bridge(function(bridge, w)
			scripted_probes(w)
			package.loaded["diagnostics.ui.healthcheck.report"].redaction_context = function()
				w.epoch = 99
				return {}
			end
			helpers.assert_nil(bridge.on_message("ready", {}, { epoch = 7 }))
			helpers.assert_eq(w.starts, 0)
		end)
	end)

	helpers.it("answers nothing once the window moved on while the probes started", function()
		with_bridge(function(bridge, w)
			scripted_probes(w)
			w.on_start = function() w.epoch = 99 end
			helpers.assert_nil(bridge.on_message("ready", {}, { epoch = 7 }))
			helpers.assert_eq(w.starts, 1)
		end)
	end)

	helpers.it("starts no probe when the page closes during a refresh", function()
		with_bridge(function(bridge, w)
			scripted_probes(w)
			ready(bridge, w)
			local build = bridge.build_snapshot
			bridge.build_snapshot = function(...)
				helpers.assert_eq(w.cancels, 1, "the previous run is cancelled before collecting")
				bridge.on_window_closed(w.epoch)
				return build(...)
			end
			send(bridge, w, { action = "refresh" })
			helpers.assert_eq(w.starts, 1)
		end)
	end)

	helpers.it("ignores a probe answer retired by cancel", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			send(bridge, w, { action = "cancel" })
			w.publish("github_api", { state = "ok" })
			helpers.assert_eq(snapshot.probes.github_api.state, "not_run")
			helpers.assert_eq(#w.pushed, 0)
		end)
	end)

	helpers.it("forgets the session when the native window closes", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			bridge.on_window_closed(w.epoch)
			helpers.assert_nil(send(bridge, w, { action = "cancel" }))
			helpers.assert_true(logged(w, "warn: A diagnostics page message arrived for a page that is gone."))
		end)
	end)
end)

helpers.describe("diagnostics bridge (linux): page answers and records", function()
	helpers.it("opens without details, from an empty state, cancelling the previous page", function()
		with_bridge(function(bridge, w)
			scripted_probes(w)
			local first = bridge.on_message("ready", nil, page(w))
			helpers.assert_eq(first.snapshot.detailed, false)
			helpers.assert_eq(w.probe_state, {})
			helpers.assert_true(logged(w, "info: Diagnostics page ready."))
			ready(bridge, w)
			helpers.assert_eq(w.cancels, 1)
		end)
	end)

	helpers.it("records the action and answers cancel with the retained snapshot", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			helpers.assert_eq(send(bridge, w, { action = "cancel" }),
				{ type = "action", action = "cancel", ok = true, snapshot = snapshot })
			helpers.assert_true(logged(w, "info: Diagnostics page action: cancel."))
		end)
	end)

	helpers.it("answers an export as a successful action", function()
		with_bridge(function(bridge, w)
			local snapshot = ready(bridge, w).snapshot
			helpers.assert_eq(send(bridge, w, { action = "export_snapshot", export_sequence = 2 }),
				{ type = "action", action = "export_snapshot", ok = true, export_sequence = 2,
					snapshot = snapshot, share_text = "SHARED" })
			helpers.assert_true(not logged(w, "could not be collected"))
		end)
	end)

	helpers.it("announces the collection of today's log", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			w.day.reply = { state = "ready", lines = 1, bytes = 1 }
			send(bridge, w, { action = "day_log", enabled = true })
			helpers.assert_true(logged(w, "start: Collecting today's log for the report…"))
		end)
	end)

	helpers.it("retires unsettled probes on refresh, and only those", function()
		with_bridge(function(bridge, w)
			local probes = ready(bridge, w).snapshot.probes
			probes.github_api = { state = "pending" }
			probes.proxy_pac = { state = "ok", cleanup = "settled" }
			local answer = send(bridge, w, { action = "refresh" })
			helpers.assert_eq(#answer.snapshot.retired_probes, 1)
			helpers.assert_eq(answer.snapshot.retired_probes[1].probes,
				{ github_api = { state = "cancelled", cleanup = "pending" } })
		end)
	end)

	helpers.it("numbers a refresh after a page that never received its first message", function()
		with_bridge(function(bridge, w)
			w.epoch = 99
			helpers.assert_nil(bridge.on_message("ready", {}, { epoch = 7 }))
			local answer = bridge.on_message({ action = "refresh" }, {}, { epoch = 7 })
			helpers.assert_eq(answer.snapshot.export_revision, 2)
		end)
	end)

	helpers.it("closes quietly when the page cannot close its window", function()
		with_bridge(function(bridge, w)
			ready(bridge, w)
			helpers.assert_nil(bridge.on_message({ action = "close" }, {}, { epoch = w.epoch }))
			helpers.assert_true(not logged(w, "failed"))
		end)
	end)

	helpers.it("replaces the window the manager holds for this page", function()
		with_bridge(function(bridge, w)
			package.loaded["core.ui.ui.webview_manager"].current_epoch = function(app)
				return app == "healthcheck" and 5 or nil
			end
			helpers.assert_eq(bridge.open(), true)
			helpers.assert_eq(w.hidden, { { "healthcheck", 5 } })
		end)
	end)
end)
