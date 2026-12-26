--- tests/unit/shortcuts/engine/script_control/test_timed_pause_owner_macos.lua

--- ==============================================================================
--- MODULE: Timed Pause Owner (macOS)
--- DESCRIPTION:
--- « Pause N minutes » pauses the driver through its script control and resumes
--- it when the timer ends, unless the user resumed by hand or a new load of the
--- engine took over. Every outcome is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"shortcuts.engine.timed_pause_owner",
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
}

--- A script control double whose pause the scenario reads.
local function script_control(desk, name)
	local control = { paused = false }
	control.is_paused = function() return control.paused end
	control.pause_all = function()
		desk.calls[#desk.calls + 1] = name .. ".pause"
		control.paused = true
	end
	control.resume_all = function()
		desk.calls[#desk.calls + 1] = name .. ".resume"
		control.paused = false
	end
	return control
end

local function with_owner(scenario)
	helpers.with_stub_scope(OWNED, function()
		local desk = { calls = {}, logs = {}, timers = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "warn" }) do
			logger[level] = function(source, format, ...)
				helpers.assert_eq(source, "timed_pause", "the log names its module")
				desk.logs[#desk.logs + 1] = level .. ": " .. string.format(format, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(seconds, callback)
				local timer = { seconds = seconds, fire = callback }
				desk.timers[#desk.timers + 1] = timer
				return timer
			end,
			cancel = function(timer) timer.cancelled = true end,
		}
		desk.owner = require("shortcuts.engine.timed_pause_owner")
		function desk.text() return table.concat(desk.logs, "\n") end
		scenario(desk)
	end)
end

helpers.describe("timed pause on macOS", function()
	helpers.it("refuses a start before it is installed, or without a script control", function()
		with_owner(function(desk)
			-- Each refusal points at the line that called, not inside the owner.
			local ok, err = pcall(function() desk.owner.start(5) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("_macos%.lua:%d+: the timed pause is not installed") ~= nil,
				tostring(err))
			ok, err = pcall(function() desk.owner.install("script control") end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("_macos%.lua:%d+: the timed pause needs the script control") ~= nil,
				tostring(err))
			desk.owner.changed(true)
			helpers.assert_eq(#desk.timers, 0)
		end)
	end)

	helpers.it("pauses now and resumes when the minutes are over", function()
		with_owner(function(desk)
			local control = script_control(desk, "control")
			desk.owner.install(control)
			helpers.assert_eq(desk.owner.start(15), true)
			helpers.assert_eq(control.paused, true)
			helpers.assert_eq(desk.timers[1].seconds, 15 * 60)
			helpers.assert_eq(desk.text(), "start: Pausing for 15 min…\nsuccess: Paused for 15 min.")
			desk.owner.changed(true)
			desk.logs = {}
			desk.timers[1].fire()
			helpers.assert_eq(control.paused, false)
			helpers.assert_eq(desk.text(), "success: Timed pause of 15 min over: resumed.")
		end)
	end)

	helpers.it("warns about a refused duration and pauses nothing", function()
		with_owner(function(desk)
			local control = script_control(desk, "control")
			desk.owner.install(control)
			helpers.assert_eq(desk.owner.start(0), false)
			helpers.assert_eq(control.paused, false)
			helpers.assert_eq(desk.text(), "start: Pausing for 0 min…\nwarn: The timed pause of 0 min was refused.")
		end)
	end)

	helpers.it("leaves a later manual pause alone once the user resumed", function()
		with_owner(function(desk)
			local control = script_control(desk, "control")
			desk.owner.install(control)
			desk.owner.start(5)
			desk.owner.changed(true)
			control.paused = false
			desk.owner.changed(false)
			helpers.assert_eq(desk.timers[1].cancelled, true)
			control.paused = true
			desk.timers[1].fire()
			helpers.assert_eq(control.paused, true)
		end)
	end)
end)

helpers.describe("timed pause on macOS: successive requests", function()
	helpers.it("lets the last request decide when to resume", function()
		with_owner(function(desk)
			local control = script_control(desk, "control")
			desk.owner.install(control)
			desk.owner.start(5)
			helpers.assert_eq(desk.owner.start(10), true)
			helpers.assert_eq(desk.timers[1].cancelled, true)
			desk.timers[1].fire()
			helpers.assert_eq(control.paused, true)
			desk.timers[2].fire()
			helpers.assert_eq(control.paused, false)
		end)
	end)

	helpers.it("ends the previous timer when a new engine load takes over", function()
		with_owner(function(desk)
			local first = script_control(desk, "first")
			desk.owner.install(first)
			desk.owner.start(5)
			local second = script_control(desk, "second")
			desk.owner.install(second)
			helpers.assert_eq(desk.timers[1].cancelled, true)
			desk.owner.start(10)
			helpers.assert_eq(desk.calls[#desk.calls], "second.pause")
			desk.owner._reset()
			helpers.assert_eq(desk.timers[2].cancelled, true)
			helpers.assert_eq(pcall(desk.owner.start, 5), false)
		end)
	end)
end)
