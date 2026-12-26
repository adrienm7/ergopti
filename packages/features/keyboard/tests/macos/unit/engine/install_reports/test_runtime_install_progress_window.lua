--- tests/unit/keyboard/engine/install_reports/test_runtime_install_progress_window.lua

--- ==============================================================================
--- MODULE: Install Progress Window
--- DESCRIPTION:
--- Pins what keyboard/ui/runtime_install_progress.lua shows for each event of
--- the install: the window's step, fill, transfer, log and end, the menu bar,
--- and that nothing is written to a window the session no longer owns.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local World = require("tests.unit.keyboard.engine.install_reports.runtime_install_progress_world")

local TAG = "remap.install_progress_ui"
local TRANSFER = { path = "/tmp/a.partial", bytes = 4000 }





-- ======================================
-- ======================================
-- ======= 1/ Steps On The Screen =======
-- ======================================
-- ======================================

helpers.describe("install progress window: steps", function()
	helpers.it("opens one window and names each step in it and in the menu bar", function()
		World.attached(function(world, Progress)
			Progress.step("install", "verify")
			Progress.step("install", "install")
			helpers.assert_eq(world.calls, { "show remap_runtime_install",
				"step step_line|2|5|step.verify", "progress 20",
				"step step_line|3|5|step.install", "progress 40" })
			helpers.assert_eq(world.menubar, { { "⚙︎ 2/5", "tray_tip|2|5|step.verify" },
				{ "⚙︎ 3/5", "tray_tip|3|5|step.install" } })
			helpers.assert_eq(World.log_texts(world),
				{ "done log.done|step.verify|log.duration|0.0", "running log.running|step.install|log.duration|0.0" })
			helpers.assert_eq(#world.timers, 0, "a step without a download measures nothing")
			helpers.assert_eq(Log.level(world.lines, "error"), {})
		end)
	end)

	helpers.it("measures the download until the next step", function()
		World.attached(function(world, Progress)
			Progress.step("artifact_fetch", "download", TRANSFER)
			helpers.assert_eq(world.calls[3], "transfer 0 4000")
			helpers.assert_eq(#world.calls, 3, "the transfer fills the bar, not the step")
			helpers.assert_eq(world.timers[1].seconds, 0.25)
			world.clock = 12
			world.timers[1].fire()
			helpers.assert_eq(world.sized, "/tmp/a.partial")
			helpers.assert_eq(#world.calls, 3, "no file yet, no count")
			helpers.assert_eq(World.log_texts(world)[1],
				"running log.running|step.download|log.duration|2.0 — log.transfer|0.0|0.0|0.0")
			world.size = 1000.7
			world.timers[1].fire()
			helpers.assert_eq(world.calls[4], "transfer 1000 4000")
			world.size = 9000
			world.timers[1].fire()
			helpers.assert_eq(world.calls[5], "transfer 4000 4000", "never past the pinned size")
			helpers.assert_eq(world.cancelled, {})
			Progress.step("artifact_fetch", "verify")
			helpers.assert_eq(world.cancelled, { 1 })
			Progress.finish("artifact_fetch", "released")
			helpers.assert_eq(world.cancelled, { 1 }, "a stopped measure is not stopped again")
		end)
	end)

	helpers.it("shows the received bytes and the speed in the log", function()
		World.attached(function(world, Progress)
			Progress.step("artifact_fetch", "download", { path = "/tmp/a", bytes = 40000000 })
			world.clock, world.size = 14, 20e6
			world.timers[1].fire()
			helpers.assert_eq(World.log_texts(world),
				{ "running log.running|step.download|log.duration|4.0 — log.transfer|20.0|40.0|5.0" })
		end)
	end)

	helpers.it("names the running action in the menu bar and settles it in the log only", function()
		World.attached(function(world, Progress)
			Progress.step("install", "install")
			Progress.note("install", "files_copied", "running")
			helpers.assert_eq(world.menubar[2], { "⚙︎ 3/5", "tray_tip|3|5|note.files_copied" })
			helpers.assert_eq(World.log_texts(world)[2], "running log.running|note.files_copied|log.duration|0.0")
			Progress.note("install", "files_copied", "done")
			helpers.assert_eq(#world.menubar, 2)
			helpers.assert_eq(World.log_texts(world)[2], "done log.done|note.files_copied|log.duration|0.0")
			helpers.assert_eq(#world.calls, 3, "an action keeps the window's step and fill")
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ A Window That Is Not Its Own =======
-- ===============================================
-- ===============================================

helpers.describe("install progress window: ownership", function()
	helpers.it("stops the measure and writes nothing once another download took the window", function()
		World.attached(function(world, Progress)
			Progress.step("artifact_fetch", "download", TRANSFER)
			world.session, world.size = 7, 1000
			local writes = world.log_writes
			world.timers[1].fire()
			helpers.assert_eq(world.cancelled, { 1 }, "the measure stops at its next tick")
			Progress.note("artifact_fetch", "files_copied", "running")
			Progress.finish("artifact_fetch", "done")
			helpers.assert_eq(#world.calls, 3)
			helpers.assert_eq(world.log_writes, writes)
			helpers.assert_eq(world.menubar[#world.menubar], { "", "" }, "the menu bar is the install's own")
		end)
	end)

	helpers.it("writes nothing to a window that closed", function()
		for _, outcome in ipairs({ "done", "failed", "cancelled" }) do
			World.attached(function(world, Progress)
				Progress.step("install", "install")
				world.active = nil
				Progress.finish("install", outcome, "why")
				helpers.assert_eq(#world.calls, 3, outcome)
				helpers.assert_eq(world.log_writes, 1, outcome)
			end)
		end
	end)

	helpers.it("goes on without a window that cannot open, and says so", function()
		World.attached(function(world, Progress)
			world.refuses_window = true
			Progress.step("artifact_fetch", "download", TRANSFER)
			helpers.assert_eq(world.calls, { "show remap_runtime_install" })
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.menubar[1][1], "⚙︎ 1/5")
			helpers.assert_eq(world.lines[#world.lines], "error|" .. TAG
				.. "|The install progress window did not open; the menu bar still shows the step.")
		end)
	end)

	helpers.it("forgets its window when a later step cannot open one", function()
		World.attached(function(world, Progress)
			Progress.step("install", "install")
			world.session, world.refuses_window = 2, true
			Progress.step("install", "activate")
			world.session, world.refuses_window = 1, false
			Progress.finish("install", "done")
			helpers.assert_eq(world.calls[#world.calls], "show remap_runtime_install",
				"the end is not written to a window given up")
		end)
	end)

	helpers.it("hides on Cancel while the install goes on, then writes nothing there", function()
		World.attached(function(world, Progress)
			Progress.step("install", "install")
			world.hide_lingers = true
			world.on_cancel()
			helpers.assert_eq(world.calls[#world.calls], "hide")
			helpers.assert_eq(world.lines[#world.lines],
				"info|" .. TAG .. "|Install progress window hidden by the user; the install goes on.")
			helpers.assert_eq(Progress.current().step, "install")
			Progress.finish("install", "done")
			helpers.assert_eq(world.calls[#world.calls], "hide")
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ How It Ends =======
-- ==============================
-- ==============================

helpers.describe("install progress window: ends", function()
	helpers.it("shows the end of the install and clears the menu bar", function()
		for outcome, expected in pairs({
			done = { "progress 100", "step done", "complete true" },
			failed = { "error failed_line|step.install" },
			cancelled = { "hide" },
			released = { "hide" },
		}) do
			World.attached(function(world, Progress)
				Progress.step("install", "install")
				Progress.finish("install", outcome, "why")
				local shown = table.move(world.calls, 4, #world.calls, 1, {})
				helpers.assert_eq(shown, expected, outcome)
				helpers.assert_eq(world.menubar[2], { "", "" }, outcome)
				helpers.assert_eq(#world.deferred, 0, "a part without a retry gets no dialog")
			end)
		end
	end)

	helpers.it("ends the log on the failure, its reason and the log's place", function()
		World.attached(function(world, Progress)
			Progress.step("install", "install")
			Progress.finish("install", "failed", "why")
			helpers.assert_eq(World.log_texts(world), {
				"failed log.failed|step.install|log.duration|0.0|because why", "failed log_hint|/logs/today.log" })
		end)
	end)

	helpers.it("starts the next session in a new window with an empty log", function()
		World.attached(function(world, Progress)
			Progress.step("install", "install")
			Progress.finish("install", "done")
			Progress.step("approval", "approval")
			helpers.assert_eq(world.calls[7], "show remap_runtime_install")
			helpers.assert_eq(World.log_texts(world), { "running log.running|step.approval|log.duration|0.0" })
		end)
	end)

	helpers.it("logs an event it could not show and keeps listening", function()
		World.with_presenter(function(world, Presenter, Progress)
			local deps = World.deps(world)
			local menubar = deps.menubar
			deps.menubar = function() error("no menu bar", 0) end
			Presenter.attach(deps)
			Progress.step("install", "install")
			local line = Log.level(world.lines, "error")[1]
			helpers.assert_true(line:find("error|" .. TAG .. "|Install progress event step failed: no menu bar", 1, true) == 1, line)
			deps.menubar = menubar
			Progress.step("install", "activate")
			helpers.assert_eq(world.calls[#world.calls], "progress 60")
		end)
	end)
end)
