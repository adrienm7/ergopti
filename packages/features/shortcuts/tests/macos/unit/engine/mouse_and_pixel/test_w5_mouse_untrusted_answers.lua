--- tests/unit/shortcuts/engine/mouse_and_pixel/test_w5_mouse_untrusted_answers.lua

--- ==============================================================================
--- MODULE: Mouse and Display Untrusted Native Answers
--- DESCRIPTION:
--- A probe that is no function, a raised value shaped like an answer or a
--- contract that changes under the driver is never believed, and a published
--- process result is not kept alive.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

--- Hides one method of a process behind a reader that runs on every access.
local function intercept(process, field, read)
	local native = process[field]
	process[field] = nil
	local reads = 0
	setmetatable(process, { __index = function(_, key)
		if key ~= field then return nil end
		reads = reads + 1
		return read(reads, native)
	end })
	return process
end

helpers.describe("display mirroring process contract", function()
	helpers.it("never believes a settlement probe that is not a function", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				process.isSettled = setmetatable({}, { __call = function() return true end })
				return process
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			helpers.assert_eq(fx.processes[1].starts, 0)
		end)
	end)

	helpers.it("never starts a process that withdraws its settlement observer", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				return intercept(process, "onSettled", function(reads, native)
					if reads == 1 then return native end
				end)
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_eq(fx.processes[1].starts, 0)
		end)
	end)

	helpers.it("blames the start, not the observer, for a pause that lands before it", function()
		F.with_mouse(function(fx)
			fx.on_spawn = function(process)
				return intercept(process, "start", function(reads, native)
					if reads == 1 then fx.subject.pause_mouse_actions() end
					return native
				end)
			end
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
			helpers.assert_true(fx.logged("error", "display mirror pre-start rollback retained"))
			helpers.assert_true(not fx.logged("error", "observer rollback"))
		end)
	end)
end)

helpers.describe("display mirroring finished process", function()
	helpers.it("keeps the newer toggle started while the older one is probed", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
			local process = fx.processes[1]
			local probe = process.isSettled
			process.isSettled = function()
				process.isSettled, process.settled = probe, true
				fx.subject.pause_mouse_actions()
				fx.subject.resume_mouse_actions()
				fx.subject.toggle_display_mirror()
				return true
			end
			process.deliver(0, "mirror_enabled", "")
			helpers.assert_eq(#fx.processes, 2)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), false)
		end)
	end)

	helpers.it("drops the published output while the process is still owned", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.toggle_display_mirror(), true)
			local weak = setmetatable({ {} }, { __mode = "v" })
			fx.processes[1].deliver(1, "", weak[1])
			collectgarbage()
			collectgarbage()
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
			helpers.assert_nil(weak[1])
		end)
	end)
end)

helpers.describe("spotlight raised values are not answers", function()
	helpers.it("cancels nothing when the scheduler raises a table", function()
		F.with_mouse(function(fx)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local canceled = 0
			scheduler.after = function() error({}) end
			scheduler.cancel = function()
				canceled = canceled + 1
				return true
			end
			helpers.assert_eq(fx.subject.spotlight_mouse(), false)
			helpers.assert_eq(canceled, 0)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	for _, case in ipairs({
		{ name = "a screen query raising a screen", setup = function(fx)
			fx.on_current_screen = function() error({ id = function() return 7 end }) end
		end },
		-- An opaque identity object reaches the caller unchanged when raised.
		{ name = "a screen identity raising a known identity", setup = function(fx)
			local identity = {}
			fx.screens[1].id = function() return identity end
			fx.current = { id = function() error(identity) end }
		end },
	}) do
		helpers.it("crosses every screen after " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.spotlight_mouse(), true)
				helpers.assert_eq(#fx.canvases, 3, "one ring and a cross on both screens")
			end)
		end)
	end
end)
