--- tests/unit/keyboard/engine/install_reports/test_runtime_install_progress_attach.lua

--- ==============================================================================
--- MODULE: Install Progress Presenter Lifecycle And Retry
--- DESCRIPTION:
--- Pins the retry dialog of keyboard/ui/runtime_install_progress.lua, its attach
--- and detach, and the dependencies it takes from the real Mac.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local World = require("tests.unit.keyboard.engine.install_reports.runtime_install_progress_world")

local TAG = "remap.install_progress_ui"





-- ===============================
-- ===============================
-- ======= 1/ Retry Dialog =======
-- ===============================
-- ===============================

--- Fails a part that offers a retry.
--- @param Progress table Engine.
--- @param origin string Reporting part.
--- @param step string Step that fails.
--- @return table retried { count }.
local function fail_with_retry(Progress, origin, step)
	local retried = { count = 0 }
	Progress.step(origin, step, nil, function() retried.count = retried.count + 1 end)
	Progress.finish(origin, "failed", "why")
	return retried
end

helpers.describe("install progress: retry dialog", function()
	helpers.it("says the failed step, its reason and the log's place, then runs the part again", function()
		World.attached(function(world, Progress)
			local retried = fail_with_retry(Progress, "artifact_fetch", "verify")
			helpers.assert_eq(world.alerts, {}, "no modal inside the task callback")
			helpers.assert_eq(world.deferred[1].label, "runtime_install_progress.retry")
			world.answer = "retry"
			world.deferred[1].run()
			helpers.assert_eq(world.alerts, { { "window_title",
				"failed_body|step.verify|because why\n\nlog_hint|/logs/today.log", "retry", "common.later", "warning" } })
			helpers.assert_eq(retried.count, 1)
			helpers.assert_eq(world.lines[#world.lines], "info|" .. TAG
				.. "|Install retry after the artifact_fetch failure requested by the user.")
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)

	helpers.it("tells an approval that ran out of time in its own words", function()
		World.attached(function(world, Progress)
			fail_with_retry(Progress, "approval", "approval")
			world.deferred[1].run()
			helpers.assert_eq(world.alerts[1][2], "approval_timeout\n\nlog_hint|/logs/today.log")
		end)
	end)

	helpers.it("runs nothing on « Later »", function()
		World.attached(function(world, Progress)
			local retried = fail_with_retry(Progress, "artifact_fetch", "download")
			world.answer = "common.later"
			world.deferred[1].run()
			helpers.assert_eq(retried.count, 0)
			helpers.assert_eq(world.lines[#world.lines], "info|" .. TAG
				.. "|Install retry after the artifact_fetch failure postponed by the user.")
		end)
	end)

	helpers.it("logs a dialog that could not be scheduled", function()
		World.attached(function(world, Progress)
			world.refuses_defer = true
			fail_with_retry(Progress, "artifact_fetch", "download")
			helpers.assert_eq(world.lines[#world.lines],
				"error|" .. TAG .. "|The artifact_fetch failure could not be shown to the user.")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Attach And Detach =======
-- ====================================
-- ====================================

helpers.describe("install progress: attach and detach", function()
	helpers.it("attaches once per launch", function()
		World.with_presenter(function(world, Presenter)
			Presenter.attach(World.deps(world))
			helpers.assert_eq(world.lines, { "start|" .. TAG .. "|Attaching the remap engine install progress…",
				"success|" .. TAG .. "|Remap engine install progress attached." })
			local message = Log.raised(function() Presenter.attach(World.deps(world)); return nil end)
			helpers.assert_true(message:find("runtime_install_progress.attach(): already attached", 1, true) ~= nil, message)
			helpers.assert_true(message:find("test_runtime_install_progress_attach.lua:", 1, true) ~= nil,
				"the error points at the caller: " .. message)
		end)
	end)

	helpers.it("names each missing dependency", function()
		for _, name in ipairs({ "every", "cancel", "size", "defer", "alert", "menubar", "log_path", "now" }) do
			World.with_presenter(function(world, Presenter)
				local deps = World.deps(world)
				deps[name] = "x"
				local message = Log.raised(function() Presenter.attach(deps) end)
				helpers.assert_true(message:find("Missing install progress dependency: " .. name .. "$") ~= nil, message)
			end)
		end
		for _, window in ipairs({ "x", {} }) do
			World.with_presenter(function(world, Presenter)
				local deps = World.deps(world)
				deps.window = window
				local message = Log.raised(function() Presenter.attach(deps) end)
				helpers.assert_true(message:find("Missing install progress dependency: window with set_step_log$") ~= nil, message)
			end)
		end
	end)

	helpers.it("shows nothing more after a detach, and can attach again", function()
		World.attached(function(world, Progress, Presenter)
			Progress.step("artifact_fetch", "download", { path = "/tmp/a", bytes = 10 })
			Presenter.detach()
			helpers.assert_eq(world.cancelled, { 1 }, "the running measure stops")
			helpers.assert_eq(world.lines[#world.lines], "info|" .. TAG .. "|Remap engine install progress detached.")
			local shown = #world.calls
			local logged = #Log.level(world.lines, "info")
			Presenter.detach()
			helpers.assert_eq(#Log.level(world.lines, "info"), logged, "a second detach does nothing")
			Progress.step("artifact_fetch", "verify")
			helpers.assert_eq(#world.calls, shown)
			Presenter.attach(World.deps(world))
			Progress.step("artifact_fetch", "install")
			helpers.assert_eq(world.calls[shown + 1], "show remap_runtime_install", "the earlier window is not reused")
			helpers.assert_eq(#World.log_texts(world), 1, "the log starts again")
		end)
	end)

	helpers.it("joins a session already running without a step log", function()
		World.with_presenter(function(world, Presenter, Progress)
			Progress.step("install", "install")
			Presenter.attach(World.deps(world))
			Progress.note("install", "files_copied", "running")
			Progress.finish("install", "done")
			helpers.assert_eq(world.menubar[1], { "⚙︎ 3/5", "tray_tip|3|5|note.files_copied" })
			helpers.assert_eq(world.calls, {})
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ The Real Mac's Ports =======
-- =======================================
-- =======================================

--- Installs doubles of the modules the presenter takes its own ports from.
--- @param world table Observations; `status` and `attributes` answer the size.
local function install_real_ports(world)
	package.loaded["updater.ui.download_window"] = World.window(world)
	package.loaded["core.events.timer_scheduler"] = {
		every = function(seconds, fn)
			world.timers[#world.timers + 1] = { seconds = seconds, fire = fn }
			return "timer " .. #world.timers
		end,
		cancel = function(handle) world.cancelled[#world.cancelled + 1] = handle end,
		awake_time = function() return world.clock end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		path_status = function(path) world.sized = path; return world.status, world.attributes end,
	}
	package.loaded["core.timing.engine.timings"] = {
		sec = function(section, key) return section == "ui" and key == "download_progress_frame_ms" and 0.5 or nil end,
	}
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, fn, label)
			world.deferred[#world.deferred + 1] = { delay = delay, run = fn, label = label }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...) world.alerts[#world.alerts + 1] = { ... }; return "retry" end,
	}
end

helpers.describe("install progress: the real Mac's ports", function()
	helpers.it("measures the partial file, times and stops the measure, and asks for a retry", function()
		World.with_presenter(function(world, Presenter, Progress)
			install_real_ports(world)
			package.loaded["menu.ui"] = {
				set_status_text = function(text, tooltip) world.menubar[#world.menubar + 1] = { text or "", tooltip or "" } end,
			}
			Presenter.attach()
			local retried = 0
			Progress.step("artifact_fetch", "download", { path = "/tmp/a", bytes = 4000 }, function() retried = retried + 1 end)
			helpers.assert_eq(world.menubar[1], { "⚙︎ 1/5", "tray_tip|1|5|step.download" })
			helpers.assert_eq(world.timers[1].seconds, 0.5)
			for _, case in ipairs({ { "absent", { size = 1 } }, { "present", nil }, { "present", { size = "big" } } }) do
				world.status, world.attributes = case[1], case[2]
				world.timers[1].fire()
				helpers.assert_eq(world.sized, "/tmp/a")
				helpers.assert_eq(#world.calls, 3, "an unreadable size shows no count")
			end
			world.status, world.attributes = "present", { size = 1500 }
			world.timers[1].fire()
			helpers.assert_eq(world.calls[4], "transfer 1500 4000")
			Progress.finish("artifact_fetch", "failed", "why")
			helpers.assert_eq(world.cancelled, { "timer 1" })
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.deferred[1].label, "runtime_install_progress.retry")
			world.deferred[1].run()
			helpers.assert_true(world.alerts[1][2]:find("log_hint|" .. helpers.make_logger_stub().logs_dir(), 1, true) ~= nil,
				world.alerts[1][2])
			helpers.assert_eq(retried, 1)
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)

	helpers.it("goes on while the menu cannot show a status yet", function()
		for _, menu in ipairs({ {}, { set_status_text = "x" }, "not a menu" }) do
			World.with_presenter(function(world, Presenter, Progress)
				install_real_ports(world)
				package.loaded["menu.ui"] = menu
				Presenter.attach()
				Progress.step("install", "install")
				helpers.assert_eq(world.calls[3], "progress 40")
				helpers.assert_eq(Log.level(world.lines, "error"), {})
			end)
		end
	end)

	helpers.it("goes on when the menu module does not load", function()
		World.with_presenter(function(world, Presenter, Progress)
			install_real_ports(world)
			local preload = package.preload["menu.ui"]
			package.preload["menu.ui"] = function() error("menu broken") end
			Presenter.attach()
			Progress.step("install", "install")
			package.preload["menu.ui"] = preload
			helpers.assert_eq(world.calls[3], "progress 40")
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)
end)
