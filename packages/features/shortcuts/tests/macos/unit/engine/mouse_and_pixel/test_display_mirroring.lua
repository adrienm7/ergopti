--- tests/unit/shortcuts/engine/mouse_and_pixel/test_display_mirroring.lua

--- ==============================================================================
--- MODULE: Display Mirroring Toggle
--- DESCRIPTION:
--- One toggle runs at a time, offers Python when none is native, reports each
--- outcome once, and keeps its process owned until it has really exited.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Counts the log lines that contain a fragment.
local function count(fx, fragment)
	local total = 0
	for _, line in ipairs(fx.logs) do
		if line:find(fragment, 1, true) then total = total + 1 end
	end
	return total
end

--- Ends one process: its result arrives, then its exit is proven.
local function finish(process, ...)
	process.deliver(...)
	process.settled = true
	process.settle()
end

helpers.describe("display mirroring outcomes", function()
	for _, case in ipairs({
		{ name = "enabled", result = { 0, "mirror_enabled\n", "" },
			level = "success", log = "Display mirroring enabled." },
		{ name = "disabled", result = { 0, "mirror_disabled\n", "" },
			level = "success", log = "Display mirroring disabled." },
		{ name = "a single screen", result = { 0, "single_screen\n", "" },
			level = "info", log = "single screen — nothing to do" },
		{ name = "an unknown answer", result = { 0, "what\nnow", "" },
			level = "error", log = "unexpected Python output: 'what now'." },
		{ name = "no output", result = { 0, nil, "" },
			level = "error", log = "unexpected Python output: 'nil'." },
		{ name = "a failed process", result = { 3, "", "no display  \n" },
			level = "error", log = "exited with code 3 — no display." },
	}) do
		helpers.it("reports " .. case.name .. " exactly once", function()
			F.with_mouse(function(fx)
				helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
				local process = fx.processes[1]
				helpers.assert_eq({ process.executable, process.args[1], process.starts },
					{ "/opt/native/python3", "-c", 1 })
				helpers.assert_true(fx.logged("start", "Toggling display mirror"))
				finish(process, table.unpack(case.result, 1, 3))
				helpers.assert_true(fx.logged(case.level, case.log), case.log)
				helpers.assert_eq(count(fx, case.log), 1)
				helpers.assert_eq(count(fx, "error "), case.level == "error" and 1 or 0,
					"a second look at the finished process reports nothing")
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			end)
		end)
	end

	helpers.it("offers Python and starts nothing without a native interpreter", function()
		F.with_mouse(function(fx)
			fx.python = nil
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(fx.offers, { "missing" })
			helpers.assert_eq(#fx.processes, 0)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("refuses a second toggle until the first process has exited", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			fx.processes[1].deliver(0, "mirror_enabled", "")
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_true(fx.logged("warn", "earlier toggle remains owned"))
			helpers.assert_eq(#fx.processes, 1)
			fx.processes[1].settled = true
			fx.processes[1].settle()
			helpers.assert_eq(count(fx, "mirroring enabled"), 1)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
		end)
	end)

	helpers.it("releases a process already exited when its result arrives", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			fx.processes[1].settled = true
			fx.processes[1].deliver(0, "mirror_enabled", "")
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)
end)

helpers.describe("display mirroring outcomes, part 2", function()
	helpers.it("reads an exit that raises when probed as not proven", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			local process = fx.processes[1]
			process.isSettled = function() error("probe") end
			process.deliver(0, "mirror_enabled", "")
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			process.settle()
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("ignores a second completion", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			local process = fx.processes[1]
			process.deliver(0, "mirror_enabled", "")
			process.deliver(0, "mirror_disabled", "")
			helpers.assert_eq(count(fx, "mirroring enabled"), 1)
			helpers.assert_eq(count(fx, "mirroring disabled"), 0)
			helpers.assert_true(fx.logged("debug", "duplicate display mirror completion"))
		end)
	end)

	helpers.it("publishes a result delivered while starting, once committed", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.on_start = function()
					process.deliver(0, "mirror_enabled", "")
					helpers.assert_eq(count(fx, "mirroring enabled"), 0)
					process.settled = true
					process.settle()
				end
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
			helpers.assert_eq(count(fx, "mirroring enabled"), 1)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("publishes a completion delivered while starting when the exit is not yet proven", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.on_start = function() process.deliver(0, "mirror_enabled", "") end
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
			helpers.assert_eq(count(fx, "mirroring enabled"), 1)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
		end)
	end)

	for _, starts in ipairs({ true, false }) do
		helpers.it("holds a completion delivered before start, which answers " .. tostring(starts), function()
			F.with_mouse(function(fx)
				fx.on_spawn = function(process)
					process.deliver(0, "mirror_enabled", "")
					process.start_result = starts
					process.on_start = function()
						helpers.assert_eq(count(fx, "mirroring enabled"), 0)
					end
					return process
				end
				helpers.assert_eq(fx.subject.toggle_display_mirror(), starts)
				helpers.assert_eq(count(fx, "mirroring enabled"), starts and 1 or 0)
			end)
		end)
	end
end)

helpers.describe("display mirroring outcomes, part 3", function()
	helpers.it("logs a completion that raises instead of losing it", function()
		F.with_mouse(function(fx)
			package.loaded["core.logger.engine.logger"].success = function() error("sink down") end
			fx.subject.toggle_display_mirror()
			finish(fx.processes[1], 0, "mirror_enabled", "")
			helpers.assert_true(fx.logged("error", "Display mirror terminal callback failed", "sink down"))
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("logs a spotlight timer callback that raises", function()
		F.with_mouse(function(fx)
			local logger = package.loaded["core.logger.engine.logger"]
			local debug_line = logger.debug
			logger.debug = function(tag, format, ...)
				if format:find("dismissed", 1, true) then error("sink down") end
				debug_line(tag, format, ...)
			end
			fx.subject.spotlight_mouse()
			fx.timers[2].callback()
			helpers.assert_true(fx.logged("error", "Spotlight timeout callback failed", "sink down"))
		end)
	end)
end)

helpers.describe("display mirroring refusals", function()
	for _, case in ipairs({
		{ name = "returns nothing", spawn = function() return nil end },
		{ name = "returns false", spawn = function() return false end },
		{ name = "raises", spawn = function() error("spawn exploded") end, detail = "spawn exploded" },
	}) do
		helpers.it("owns nothing when the process factory " .. case.name, function()
			F.with_mouse(function(fx)
				fx.on_spawn = case.spawn
				helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
				helpers.assert_true(fx.logged("error", "process construction failed", case.detail or ""))
				helpers.assert_eq(count(fx, "cannot terminate"), 0, "there is no process to end")
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			end)
		end)
	end

	for _, method in ipairs({ "start", "isSettled", "onSettled" }) do
		helpers.it("rolls back a process without " .. method, function()
			F.with_mouse(function(fx)
				fx.on_spawn = function(process)
					process[method] = nil
					return process
				end
				helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
				helpers.assert_eq(fx.processes[1].terminations, 1)
				helpers.assert_true(fx.logged("error", "process construction failed"))
				helpers.assert_eq(count(fx, "observer refused"), 0, "a missing observer is not asked")
				helpers.assert_true(fx.logged("error", "display mirror construction rollback",
					"retained the exact display mirror process: true (pending)"))
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			end)
		end)
	end

	helpers.it("keeps a process without terminate owned and says it cannot end it", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.terminate = nil
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_true(fx.logged("error",
				"display mirror construction rollback cannot terminate the display mirror process"))
			helpers.assert_eq(fx.processes[1].starts, 0)
			helpers.assert_eq(fx.subject.resume_mouse_actions(), false)
		end)
	end)

	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("rolls back when the exit observer answers " .. mode, function()
			F.with_mouse(function(fx)
				fx.on_spawn = function(process)
					if mode == "false" then process.observe_result = false
					else process.observe_result = "throw" end
					return process
				end
				helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
				local process = fx.processes[1]
				helpers.assert_eq({ process.starts, process.terminations, process.observers }, { 0, 1, 2 })
				helpers.assert_true(fx.logged("error", "settlement observer refused",
					mode == "false" and "— false." or "process observer exploded"))
				helpers.assert_true(fx.logged("error", "display mirror observer rollback"))
			end)
		end)
	end
end)

helpers.describe("display mirroring refusals, part 2", function()
	for _, case in ipairs({
		{ name = "answers false", value = false, detail = "false" },
		{ name = "answers a truthy non-boolean", value = 1, detail = "1" },
		{ name = "raises", value = "throw", detail = "process start exploded" },
	}) do
		helpers.it("rolls back when start " .. case.name, function()
			F.with_mouse(function(fx)
				fx.on_spawn = function(process)
					process.start_result = case.value
					return process
				end
				helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
				helpers.assert_eq(fx.processes[1].terminations, 1)
				helpers.assert_true(fx.logged("error", "process start refused", case.detail))
				helpers.assert_true(fx.logged("error", "display mirror start rollback"))
				fx.processes[1].deliver(0, "mirror_enabled", "")
				helpers.assert_eq(count(fx, "mirroring enabled"), 0)
			end)
		end)
	end

	helpers.it("drops a result delivered by a start that then refuses", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.start_result = false
				process.on_start = function() process.deliver(0, "mirror_enabled", "") end
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			fx.processes[1].settled = true
			fx.processes[1].settle()
			helpers.assert_eq(count(fx, "mirroring enabled"), 0)
		end)
	end)

	helpers.it("never starts a process built across a pause", function()
		F.with_mouse(function(fx)
			local nested
			fx.on_spawn = function(process)
				nested = fx.subject.pause_mouse_actions()
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(nested, false, "a process being built is not settled")
			helpers.assert_eq(fx.processes[1].starts, 0)
			helpers.assert_true(fx.logged("error", "display mirror pre-start rollback"))
		end)
	end)

	helpers.it("rolls back a start that a pause crossed", function()
		F.with_mouse(function(fx)
			local nested
			fx.on_spawn = function(process)
				process.on_start = function() nested = fx.subject.pause_mouse_actions() end
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(nested, false)
			helpers.assert_true(fx.logged("error", "process start refused"))
		end)
	end)
end)

helpers.describe("display mirroring lifecycle", function()
	for _, case in ipairs({
		{ name = "a pending exit", result = true, state = "pending", log = "true (pending)" },
		{ name = "a refusal", result = false, state = "settled", log = "false (settled)" },
		{ name = "an exception", result = "throw", state = nil, log = "process terminate exploded" },
		{ name = "a silent accepted exit", result = true, state = "settled" },
	}) do
		helpers.it("stays owned on pause after " .. case.name, function()
			F.with_mouse(function(fx)
				fx.subject.toggle_display_mirror()
				local process = fx.processes[1]
				process.terminate_result, process.terminate_state = case.result, case.state
				helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
				if case.log then
					helpers.assert_true(fx.logged("error",
						"mouse action pause retained the exact display mirror process", case.log), case.log)
				else
					helpers.assert_eq(count(fx, "retained the exact display mirror process"), 0)
				end
				helpers.assert_eq(process.observers, 1, "one exit observer per process")
				finish(process, 0, "mirror_enabled", "")
				helpers.assert_eq(count(fx, "mirroring enabled"), 0, "a paused toggle reports nothing")
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
			end)
		end)
	end

	helpers.it("settles at once when terminate ends the process", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			local process = fx.processes[1]
			process.on_terminate = function() process.settled = true end
			process.terminate_result, process.terminate_state = false, "refused"
			helpers.assert_eq(fx.subject.stop_mouse_actions(), true)
			helpers.assert_eq(count(fx, "retained the exact display mirror process"), 0)
		end)
	end)

	helpers.it("needs no terminate for a process that already exited", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror()
			fx.processes[1].settled = true
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			helpers.assert_eq(fx.processes[1].terminations, 0)
		end)
	end)

	helpers.it("leaves the other parent's toggle running", function()
		F.with_mouse(function(fx)
			fx.subject.toggle_display_mirror("gestures")
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			helpers.assert_eq(fx.processes[1].terminations, 0)
			helpers.assert_eq(fx.subject.has_pending_mouse_action("gestures"), true)
		end)
	end)
end)
