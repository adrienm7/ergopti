--- tests/unit/diagnostics/ui/healthcheck/core/test_core_page_actions.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Page Actions (macOS)
--- DESCRIPTION:
--- The page's actions: cleanup, refresh, delegation to the report and the
--- ownership of a pending request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local CORE = Contract.CORE
local with_window = Fixture.with_window
local has_log = Fixture.has_log
local post = Fixture.post
local last_message = Fixture.last_message





-- ===================================
-- ===================================
-- ======= 1/ The Page Actions =======
-- ===================================
-- ===================================

helpers.describe("healthcheck core: page actions", function()
	helpers.it("cancels the cleanup work and answers with the snapshot", function()
		with_window(function(_, w)
			post(w, { action = "cancel" })
			helpers.assert_eq(w.events, { "refresh", "cleanup-cancel" })
			local message = last_message(w)
			helpers.assert_eq(message, { type = "action", action = "cancel", ok = true,
				snapshot = w.cancelled_session.snapshot })
		end)
	end)

	helpers.it("collects again on refresh, numbering the export revisions", function()
		with_window(function(_, w)
			post(w, { action = "refresh", detailed = true, extensive = true })
			local message = last_message(w)
			helpers.assert_eq(message.type, "snapshot")
			helpers.assert_eq(message.snapshot.export_revision, 2)
			helpers.assert_eq(message.snapshot.detailed, true)
			helpers.assert_eq(message.snapshot.extensive, true)
			helpers.assert_eq(w.archived.detailed, true)
			helpers.assert_eq(w.events, { "refresh", "archive", "collect:paths", "collect:hardware",
				"collect:system", "collect:features", "collect:platform_coverage", "collect:ai", "refresh",
				"archive", "refresh", "probes" })
			helpers.assert_eq(w.probes[1].options, { local_only = false })
			post(w, { action = "refresh" })
			helpers.assert_eq(last_message(w).snapshot.export_revision, 3)
			helpers.assert_eq(w.probes[1].cancelled, 0, "the probe owner replaces its own run")
		end)
	end)

	helpers.it("tells the page when an action raises", function()
		with_window(function(_, w)
			w.on_perform = function() error("opener broke", 0) end
			post(w, { action = "open_path" })
			helpers.assert_true(has_log(w, "error", "The diagnostics action 'open_path' failed: opener broke"))
			helpers.assert_eq(last_message(w), { type = "action", action = "open_path", ok = false })
		end)
	end)

	helpers.it("hands any other action to the report with its exact arguments", function()
		with_window(function(_, w)
			local action = { action = "open_path", id = "diagnostics_dir" }
			post(w, action)
			local call = w.performed[1]
			helpers.assert_true(call[1] == action)
			helpers.assert_eq(call[2], { diagnostics_dir = "/d" })
			helpers.assert_true(call[3].schema == w.schema)
			helpers.assert_eq(call[4], "redaction-context")
			helpers.assert_nil(call[5])
			helpers.assert_eq(call[6].driver, "macos")
			helpers.assert_eq(call[7].current(), true)
			helpers.assert_eq(call.cancelled, 0, "a pending request is retained")
			call[7].complete({ ok = true })
			helpers.assert_eq(last_message(w), { type = "action", action = "open_path", ok = true })
			post(w, action)
			helpers.assert_eq(call.cancelled, 0, "a completed request is no longer owned")
			post(w, action)
			helpers.assert_eq(w.performed[2].cancelled, 1, "a pending one is cancelled by the next action")
		end)
	end)

	helpers.it("cancels at once a request that completed inside its own call", function()
		with_window(function(_, w)
			w.on_perform = function(call) call[7].complete({ ok = true }) end
			post(w, { action = "open_path" })
			helpers.assert_eq(w.performed[1].cancelled, 1)
			helpers.assert_eq(#w.scripts, 1)
		end)
	end)
end)

helpers.describe("healthcheck core: request ownership", function()
	helpers.it("loses ownership on each change of what the request captured", function()
		local changes = {
			revision = function(_, w, call) call[6].export_revision = 9 end,
			generation = function(_, w) w.archive_probe.generation = w.archive_probe.generation + 1 end,
			snapshot = function(_, w) w.archive_probe.snapshot = {} end,
			pending = function(_, w) w.archive_probe.native_delete_pending = true end,
			module = function() package.loaded[CORE] = {} end,
			closed = function(core) core.close_window() end,
		}
		for name, change in pairs(changes) do
			with_window(function(core, w)
				w.on_refresh = function(session) w.archive_probe = session end
				post(w, { action = "open_path" })
				local call = w.performed[1]
				helpers.assert_eq(call[7].current(), true)
				change(core, w, call)
				helpers.assert_eq(call[7].current(), false, name)
				local scripts = #w.scripts
				call[7].complete({ ok = true })
				helpers.assert_eq(#w.scripts, scripts, name)
			end)
		end
	end)

	helpers.it("drops an action whose window went away during the cleanup refresh", function()
		with_window(function(core, w)
			w.on_refresh = function() core.close_window() end
			post(w, { action = "open_path" })
			helpers.assert_nil(w.performed)
		end)
	end)

	helpers.it("lets an action posted during the cleanup refresh replace the running one", function()
		with_window(function(_, w)
			local reentered = false
			w.on_refresh = function()
				if reentered then return end
				reentered = true
				post(w, { action = "open_path", id = "newer" })
			end
			post(w, { action = "open_path", id = "older" })
			helpers.assert_eq(#w.performed, 1)
			helpers.assert_eq(w.performed[1][1].id, "newer")
		end)
	end)

	helpers.it("cancels a pending request once, even when cancelling posts another action", function()
		with_window(function(_, w)
			local cancellations = 0
			w.report.perform = function()
				return { cancel = function()
					cancellations = cancellations + 1
					if cancellations == 1 then post(w, { action = "cancel" }) end
				end }
			end
			post(w, { action = "open_path" })
			post(w, { action = "cancel" })
			helpers.assert_eq(cancellations, 1)
		end)
	end)

	helpers.it("ignores a message of a replaced window", function()
		with_window(function(core, w)
			local stale = w.controller.callback
			core.show_window()
			w.events = {}
			stale({ body = { action = "cancel" } })
			helpers.assert_eq(w.events, {})
			helpers.assert_nil(w.validated)
		end)
	end)
end)
