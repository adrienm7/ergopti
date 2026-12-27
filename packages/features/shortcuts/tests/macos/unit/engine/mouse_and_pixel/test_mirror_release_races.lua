--- tests/unit/shortcuts/engine/mouse_and_pixel/test_mirror_release_races.lua

--- ==============================================================================
--- MODULE: Display Mirroring Release Races
--- DESCRIPTION:
--- A toggle process that reports late, exits inside a native call or exits while
--- a refusal is being logged never frees a newer toggle, never invents a result
--- and never lets a lifecycle boundary claim more than it saw.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Runs one action the first time a log line of this level contains the fragment.
local function once_logged(level, fragment, action)
	local logger = package.loaded["core.logger.engine.logger"]
	local record = logger[level]
	local done = false
	logger[level] = function(tag, format, ...)
		record(tag, format, ...)
		if not done and string.format(format, ...):find(fragment, 1, true) then
			done = true
			action()
		end
	end
end

--- Proves the exit of one process.
local function exit(process)
	process.settled = true
	process.settle()
end

--- Starts one toggle and returns its process.
local function toggle(fx)
	helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
	return fx.processes[#fx.processes]
end

helpers.describe("display mirroring late reports", function()
	helpers.it("keeps the newer toggle when a refused factory reports late", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function() return nil end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			fx.on_spawn = nil
			toggle(fx)
			fx.processes[1].deliver(0, "mirror_enabled", "")
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false,
				"the running toggle still owns the display")
		end)
	end)

	helpers.it("claims no result for an exit proven before any report", function()
		F.with_mouse(function(fx)
			local process = toggle(fx)
			exit(process)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			helpers.assert_true(not fx.logged("error", "exited with code"))
			helpers.assert_true(not fx.logged("success", "mirroring"))
		end)
	end)

	helpers.it("is settled when terminate itself delivers the exit", function()
		F.with_mouse(function(fx)
			local process = toggle(fx)
			process.on_terminate = function() exit(process) end
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			helpers.assert_true(not fx.logged("error", "retained the exact display mirror process"))
		end)
	end)

	helpers.it("asks a starting process to end as soon as the pause lands", function()
		F.with_mouse(function(fx)
			local asked
			fx.on_spawn = function(process)
				process.on_start = function()
					fx.subject.pause_mouse_actions()
					asked = process.terminations
				end
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("closes other actions while an unobserved process refuses to end", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.observe_result = false
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(fx.subject.lock_screen(), false)
			helpers.assert_eq(fx.locks, 0)
		end)
	end)
end)

helpers.describe("display mirroring exit proven while a refusal is logged", function()
	helpers.it("frees the toggle at the end of a construction rollback", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.start = nil
				once_logged("error", "retained the exact display mirror process",
					function() process.settled = true end)
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	for _, case in ipairs({
		{ name = "a refused termination", log = "retained the exact display mirror process",
			change = function(process) process.terminate_result = false end },
		{ name = "a missing terminate", log = "cannot terminate the display mirror process",
			change = function(process) process.terminate = nil end },
	}) do
		helpers.it("does not report the pause settled after " .. case.name, function()
			F.with_mouse(function(fx)
				local process = toggle(fx)
				case.change(process)
				once_logged("error", case.log, function() exit(process) end)
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			end)
		end)
	end
end)
