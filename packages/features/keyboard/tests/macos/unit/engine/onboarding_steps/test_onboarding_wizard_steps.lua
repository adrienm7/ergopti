--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_wizard_steps.lua

--- ==============================================================================
--- MODULE: Karabiner First-Run Wizard Steps
--- DESCRIPTION:
--- Pins each dialog of the wizard in keyboard/engine/runtime/onboarding.lua:
--- when it is shown, what it says is missing, what each button does, and the
--- notification and log line that follow.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local KEY = "karabiner.onboarding."
local LATER = "common.later"

--- A health report with some parts missing.
--- @param missing table Names of the missing parts.
--- @return table report
local function report(missing)
	local parts = { ke_installed = true, grabber_present = true, grabber_running = true, sysext_activated = true }
	for _, name in ipairs(missing) do parts[name] = false end
	parts.all_ok = #missing == 0
	return parts
end

--- Runs the wizard once over a sequence of health reports.
--- @param reports table Missing parts, one list per health check; the last repeats.
--- @param choices table Button clicked in each dialog.
--- @param run function fn(world, result).
local function with_wizard(reports, choices, run)
	World.run({ choices = choices }, function(world)
		world.checks, world.panes = 0, {}
		world.onboarding.health_check = function()
			world.checks = world.checks + 1
			return report(reports[math.min(world.checks, #reports)])
		end
		world.onboarding.is_sysext_activated = function() return world.ready == true end
		world.onboarding.is_grabber_running = function() return world.ready == true end
		world.onboarding.open_system_extensions_pane = function() world.panes[#world.panes + 1] = "extensions" end
		world.onboarding.open_accessibility_pane = function() world.panes[#world.panes + 1] = "accessibility" end
		run(world, world.onboarding.run_first_run_wizard())
	end)
end

local STEPS = {
	{ missing = "sysext_activated", button = KEY .. "btn_open_settings", pane = "extensions", name = "sysext",
		title = KEY .. "ext_title", body = KEY .. "ext_body", waiting = KEY .. "ext_waiting", ready = KEY .. "ext_activated",
		timeout = KEY .. "ext_timeout", ended = "waiting on sysext" },
	{ missing = "grabber_running", button = KEY .. "btn_open_accessibility", pane = "accessibility", name = "accessibility",
		title = KEY .. "accessibility_title", body = KEY .. "accessibility_body", waiting = KEY .. "daemon_waiting",
		ready = KEY .. "daemon_ready", timeout = KEY .. "daemon_timeout", ended = "waiting on daemon" },
}





-- ===============================
-- ===============================
-- ======= 1/ Install Step =======
-- ===============================
-- ===============================

helpers.describe("karabiner wizard: install step", function()
	helpers.it("shows nothing when everything works", function()
		with_wizard({ {} }, {}, function(world, result)
			helpers.assert_eq(result, true)
			helpers.assert_eq(world.dialogs, {})
			helpers.assert_eq(world.lines,
				{ "info|" .. World.TAG .. "|Onboarding: KE stack fully operational — wizard not needed." })
		end)
	end)

	helpers.it("names every missing part, one per line", function()
		local M = KEY .. "missing."
		for _, case in ipairs({
			{ { "ke_installed" }, M .. "ke_not_installed" },
			{ { "grabber_present" }, M .. "grabber_absent" },
			{ { "ke_installed", "grabber_present", "sysext_activated", "grabber_running" }, M .. "ke_not_installed\n" .. M
				.. "grabber_absent\n" .. M .. "sysext_not_activated\n" .. M .. "daemon_not_running" },
		}) do
			with_wizard({ case[1] }, { LATER }, function(world)
				helpers.assert_eq(world.dialogs, { { KEY .. "required_title",
					KEY .. "missing_prefix" .. case[2] .. KEY .. "install_body_suffix", KEY .. "btn_install_now", LATER, "warning" } })
			end)
		end
	end)

	helpers.it("installs nothing on « Later »", function()
		with_wizard({ { "ke_installed" } }, { LATER }, function(world, result)
			helpers.assert_nil(result)
			helpers.assert_eq(world.calls.tasks, {})
			helpers.assert_eq(world.lines, {
				"start|" .. World.TAG .. "|Onboarding wizard step…",
				"info|" .. World.TAG .. "|Wizard step (install): user chose '" .. LATER .. "'.",
				"success|" .. World.TAG .. "|Onboarding wizard step completed (user deferred).",
			})
		end)
	end)

	helpers.it("installs on the click, waits two seconds, then goes on with the next part", function()
		with_wizard({ { "ke_installed" }, { "sysext_activated" } }, { KEY .. "btn_install_now", LATER }, function(world)
			World.assert_last_line(world, "success", "Onboarding wizard step completed (install in flight).")
			helpers.assert_eq(#world.dialogs, 1)
			for _, stage in ipairs({ "download", "checksum", "mount", "install" }) do World.succeed(world, stage) end
			helpers.assert_eq(world.calls.timers[1].delay, 2)
			helpers.assert_eq(#world.dialogs, 1, "the new files get time to register")
			world.calls.fire_next_timer()
			helpers.assert_eq(#world.dialogs, 2)
			helpers.assert_eq(world.dialogs[2][1], KEY .. "ext_title")
		end)
	end)

	helpers.it("goes on at once when the wait cannot be armed", function()
		with_wizard({ { "ke_installed" }, { "sysext_activated" } }, { KEY .. "btn_install_now", LATER }, function(world)
			require("core.events.timer_scheduler").after = function() return nil, false end
			for _, stage in ipairs({ "download", "checksum", "mount", "install" }) do World.succeed(world, stage) end
			helpers.assert_eq(#world.dialogs, 2)
			World.assert_logged(world, "error",
				"post-install wizard continuation: onboarding timer acquisition failed — nil.")
		end)
	end)
end)

helpers.describe("karabiner wizard: install that fails", function()
	helpers.it("says that the installation failed and keeps the cause in the log", function()
		with_wizard({ { "ke_installed" } }, { KEY .. "btn_install_now" }, function(world)
			World.task(world, "download"):complete(22, "", "404")
			helpers.assert_eq(world.dialogs[2], { "karabiner.install_error_title", "karabiner.install_error_body", "button.ok",
				nil, "critical" })
			World.assert_last_line(world, "error",
				"Wizard step (install): the installation failed: Download failed: curl rc=22 stderr=404.")
			helpers.assert_eq(world.calls.timers, {})
			helpers.assert_eq(world.checks, 1)
		end)
	end)

	helpers.it("leaves the failure of an earlier run's install to the log", function()
		with_wizard({ { "ke_installed" } }, { KEY .. "btn_install_now", LATER }, function(world)
			world.onboarding.run_first_run_wizard()
			World.task(world, "download"):complete(22, "", "404")
			helpers.assert_eq(#world.dialogs, 2, "the newer run is not interrupted")
			World.assert_logged(world, "error", "Download failed: curl rc=22 stderr=404.")
		end)
	end)

	helpers.it("says nothing about the stopped install of an earlier run", function()
		with_wizard({ { "ke_installed" } }, { KEY .. "btn_install_now", LATER }, function(world)
			world.onboarding.stop()
			world.onboarding.run_first_run_wizard()
			World.task(world, "download"):complete(15, "", "")
			helpers.assert_eq(#world.dialogs, 2, "no failure is shown over the new run")
		end)
	end)

	helpers.it("says nothing about an install that was stopped", function()
		with_wizard({ { "ke_installed" } }, { KEY .. "btn_install_now" }, function(world)
			world.onboarding.stop()
			World.task(world, "download"):complete(15, "", "")
			helpers.assert_eq(#world.dialogs, 1)
			World.assert_not_logged(world, "error", "Wizard step (install)")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Approval Steps =======
-- =================================
-- =================================

helpers.describe("karabiner wizard: approval steps", function()
	helpers.it("opens nothing on « Later »", function()
		for _, step in ipairs(STEPS) do
			with_wizard({ { step.missing } }, { LATER }, function(world, result)
				helpers.assert_nil(result)
				helpers.assert_eq(world.dialogs, { { step.title, step.body, step.button, LATER, "warning" } })
				helpers.assert_eq(world.panes, {})
				helpers.assert_eq(world.calls.timers, {})
				helpers.assert_eq(world.lines, {
					"start|" .. World.TAG .. "|Onboarding wizard step…",
					"info|" .. World.TAG .. "|Wizard step (" .. step.name .. "): user chose '" .. LATER .. "'.",
					"success|" .. World.TAG .. "|Onboarding wizard step completed (user deferred).",
				}, step.name)
			end)
		end
	end)

	helpers.it("opens the pane, says it waits, and goes on one second after the approval", function()
		for _, step in ipairs(STEPS) do
			with_wizard({ { step.missing }, {} }, { step.button }, function(world, result)
				helpers.assert_nil(result)
				helpers.assert_eq(world.panes, { step.pane })
				helpers.assert_eq(world.notices, { { step.waiting, "info" } })
				World.assert_last_line(world, "success", "Onboarding wizard step completed (" .. step.ended .. ").")
				local poll = world.calls.timers[1]
				helpers.assert_eq(poll.delay, 3)
				poll.callback()
				helpers.assert_eq(#world.notices, 1, "not approved yet")
				world.ready = true
				poll.callback()
				helpers.assert_eq(poll.cancelled, true)
				helpers.assert_eq(world.notices[2], { step.ready, "success" })
				helpers.assert_eq(world.calls.timers[2].delay, 1)
				helpers.assert_eq(world.checks, 1)
				world.calls.fire_next_timer()
				helpers.assert_eq(world.checks, 2)
				World.assert_last_line(world, "info", "Onboarding: KE stack fully operational — wizard not needed.")
			end)
		end
	end)
end)

helpers.describe("karabiner wizard: approval that cannot be awaited", function()
	helpers.it("goes on at once when the second cannot be armed", function()
		for index, step in ipairs(STEPS) do
			with_wizard({ { step.missing }, {} }, { step.button }, function(world)
				require("core.events.timer_scheduler").after = function() return nil, false end
				world.ready = true
				world.calls.timers[1].callback()
				helpers.assert_eq(world.checks, 2)
				World.assert_logged(world, "error", ({ "post-system-extension", "post-daemon" })[index]
					.. " wizard continuation: onboarding timer acquisition failed — nil.")
			end)
		end
	end)

	helpers.it("gives up after five minutes, once", function()
		local time = os.time
		for _, step in ipairs(STEPS) do
			local clock = 1000
			os.time = function() return clock end
			local ok, err = pcall(with_wizard, { { step.missing } }, { step.button }, function(world)
				local poll = world.calls.timers[1]
				clock = 1300
				poll.callback()
				helpers.assert_eq(#world.notices, 1, "exactly five minutes is not too late")
				clock = 1301
				poll.callback()
				poll.callback()
				helpers.assert_eq(world.notices, { { step.waiting, "info" }, { step.timeout, "warning" } })
				helpers.assert_eq(poll.cancelled, true)
				World.assert_logged(world, "warn", "poll_until: timeout after 300s.")
			end)
			os.time = time
			helpers.assert_true(ok, tostring(err))
		end
	end)

	helpers.it("gives up when it cannot tell whether the approval came", function()
		for _, step in ipairs(STEPS) do
			World.run({ choices = { step.button } }, function(world)
				world.onboarding.health_check = function() return report({ step.missing }) end
				world.onboarding.open_accessibility_pane = function() end
				world.onboarding.open_system_extensions_pane = function() end
				world.onboarding.is_sysext_activated = function() error("listing gone", 0) end
				world.onboarding.is_grabber_running = world.onboarding.is_sysext_activated
				world.onboarding.run_first_run_wizard()
				world.calls.timers[1].callback()
				World.assert_logged(world, "error", "poll_until predicate failed: listing gone")
				helpers.assert_eq(world.notices[2], { step.timeout, "warning" })
				helpers.assert_eq(world.calls.timers[1].cancelled, true)
			end)
		end
	end)
end)





-- ================================
-- ================================
-- ======= 3/ The Whole Run =======
-- ================================
-- ================================

helpers.describe("karabiner wizard: the run", function()
	helpers.it("has nothing to ask when no part it knows is missing", function()
		World.run({}, function(world)
			world.onboarding.health_check = function()
				local parts = report({})
				parts.all_ok = false
				return parts
			end
			helpers.assert_eq(world.onboarding.run_first_run_wizard(), true)
			helpers.assert_eq(world.dialogs, {})
			World.assert_last_line(world, "success", "Onboarding wizard step completed (no actionable step).")
		end)
	end)

	helpers.it("answers false when a step raises, and logs it", function()
		World.run({}, function(world)
			world.onboarding.health_check = function() error("probe gone", 0) end
			helpers.assert_eq(world.onboarding.run_first_run_wizard(), false)
			World.assert_logged(world, "error", "Onboarding wizard execution failed: probe gone")
		end)
	end)

	helpers.it("goes on without a notification it could not show", function()
		World.run({ choices = { STEPS[1].button } }, function(world)
			package.loaded["core.ui.engine.notifications"].notify = function() error("no center", 0) end
			world.onboarding.open_system_extensions_pane = function() end
			world.onboarding.health_check = function() return report({ "sysext_activated" }) end
			helpers.assert_nil(world.onboarding.run_first_run_wizard())
			World.assert_last_line(world, "success", "Onboarding wizard step completed (waiting on sysext).")
		end)
	end)

	helpers.it("never calls a notifications module that failed to load", function()
		local preload = package.preload["core.ui.engine.notifications"]
		local called = 0
		World.run({ bare = true, choices = { STEPS[1].button }, before_load = function()
			package.loaded["core.ui.engine.notifications"] = nil
			package.preload["core.ui.engine.notifications"] = function()
				error({ notify = function() called = called + 1 end })
			end
		end }, function(world)
			package.preload["core.ui.engine.notifications"] = preload
			world.onboarding.health_check = function() return report({ "sysext_activated" }) end
			world.onboarding.run_first_run_wizard()
			helpers.assert_eq(called, 0)
			World.assert_last_line(world, "success", "Onboarding wizard step completed (waiting on sysext).")
		end)
	end)
end)
