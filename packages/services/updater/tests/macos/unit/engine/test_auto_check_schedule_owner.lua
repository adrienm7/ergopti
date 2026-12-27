--- tests/unit/updater/engine/test_auto_check_schedule_owner.lua

--- ==============================================================================
--- MODULE: Automatic Check Schedule Ownership (macOS)
--- DESCRIPTION:
--- The one armed timer, the pause and in-flight holds, start, stop, wake,
--- channel change and the persisted interval, each with the line it writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.auto_check_world")

local with_world, wrote, texts = World.with_world, World.wrote, World.texts

local NOT_ARMED = "The update-check timer could not be armed."
local NOT_RELEASED = "The update-check timer could not be released."

helpers.describe("automatic check: the armed timer", function()
	helpers.it("starts after the boot delay and says the interval", function()
		with_world(function(world, lines)
			local owner = world.new()
			helpers.assert_eq(owner.start(), true)
			helpers.assert_eq(world.timers[1].delay, world.timing.boot_check_delay_sec)
			wrote(lines, "start", "Starting automatic update checks…")
			wrote(lines, "success", "Automatic update checks started (every 86400s).")
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("arms nothing when checks are never due", function()
		with_world(function(world)
			world.state.update_check_interval_seconds = 0
			helpers.assert_eq(world.new().start(), true)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("re-evaluates without asking while the record cannot be read", function()
		with_world(function(world)
			world.read = function() return false end
			helpers.assert_eq(world.new().start(), true)
			helpers.assert_eq(world.timers[1].delay, world.timing.reevaluate_sec)
		end)
	end)

	helpers.it("sends nothing before the due time, and at it arms the next look first", function()
		with_world(function(world, lines)
			world.new().start()
			world.now = world.now + world.timing.boot_check_delay_sec - 1
			world.fire()
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(world.timers[2].delay, 1)
			world.now = world.now + 1
			world.fire()
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(world.timers[3].delay, world.timing.reevaluate_sec)
			wrote(lines, "info", "Background update check due (first_check, channel dev).")
		end)
	end)

	helpers.it("ignores a timer it no longer owns", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			local first = world.timers[1]
			owner.on_wake()
			first.fn()
			helpers.assert_eq(#world.timers, 2)
			owner.stop()
			world.timers[2].fn()
			helpers.assert_eq(#world.timers, 2)
		end)
	end)
end)

helpers.describe("automatic check: a refused timer", function()
	for label, after in pairs({
		uncommitted = function(handle) return handle, false end,
		truthy = function(handle) return handle, 1 end,
		no_handle = function() return nil, true end,
	}) do
		helpers.it("refuses a timer that was not admitted (" .. label .. ")", function()
			with_world(function(world, lines)
				world.after = after
				local owner = world.new()
				helpers.assert_eq(owner.start(), false)
				wrote(lines, "error", NOT_ARMED)
				wrote(lines, "error", "Automatic update checks could not start: timer admission was refused.")
				helpers.assert_eq(#world.cancels, label == "no_handle" and 0 or 1)
				helpers.assert_eq(owner.on_channel_changed(), true, "no schedule is left active")
				helpers.assert_eq(owner.stop(), true, "a canceled handle is forgotten")
				helpers.assert_eq(#world.cancels, label == "no_handle" and 0 or 1)
			end)
		end)
	end

	helpers.it("keeps a refused timer it could not cancel until a later cancel commits", function()
		with_world(function(world, lines)
			world.after = function(handle) return handle, false end
			world.cancel_answer = false
			local owner = world.new()
			helpers.assert_eq(owner.start(), false)
			wrote(lines, "error", "The refused update-check timer remains owned pending cleanup.")
			helpers.assert_eq(owner.start(), false)
			wrote(lines, "error", "Automatic update checks could not start: a previous timer is still armed.")
			wrote(lines, "error", NOT_RELEASED)
			helpers.assert_eq(#world.timers, 1, "no second timer is armed beside it")
			helpers.assert_eq(owner.stop(), false)
			world.cancel_answer = nil
			helpers.assert_eq(owner.stop(), true)
		end)
	end)

	helpers.it("sends no request when the next look cannot be armed", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.now = world.now + world.timing.boot_check_delay_sec
			world.after = function(handle) return handle, false end
			world.fire()
			helpers.assert_eq(#world.requests, 0)
		end)
	end)
end)

helpers.describe("automatic check: what holds a due check", function()
	for label, pause in pairs({ paused = true, unknown = "unknown" }) do
		helpers.it("keeps the record while the driver is " .. label, function()
			with_world(function(world, lines)
				world.paused = pause
				world.due()
				helpers.assert_eq(#world.requests, 0)
				helpers.assert_nil(world.record().last_check_at)
				if pause == true then
					wrote(lines, "debug",
						"Update check due (first_check) but the driver is paused; the record is left as it is.")
				else
					wrote(lines, "warn", "Update check deferred: the driver pause state is unavailable.")
				end
			end)
		end)
	end

	helpers.it("sends no second request while one is in flight", function()
		with_world(function(world, lines)
			world.due()
			world.fire()
			helpers.assert_eq(#world.requests, 1)
			wrote(lines, "info", "Update check due (first_check) while the previous one is in flight.")
		end)
	end)

	helpers.it("restarts the boot delay when the clock moved behind the start", function()
		with_world(function(world, lines)
			world.new().start()
			world.now = world.now - 1
			world.fire()
			helpers.assert_eq(world.timers[2].delay, world.timing.boot_check_delay_sec)
			wrote(lines, "info",
				"The wall clock moved behind startup; restarting the update-check boot delay.")
		end)
	end)

	helpers.it("keeps the first start's boot delay across a restart", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.now = world.now + 10
			owner.start()
			helpers.assert_eq(world.timers[#world.timers].delay, world.timing.boot_check_delay_sec - 10)
		end)
	end)

	helpers.it("restarts the boot delay at a wake", function()
		with_world(function(world, lines)
			local owner = world.new()
			owner.start()
			world.now = world.now + 1000
			owner.on_wake()
			helpers.assert_eq(world.timers[2].delay, world.timing.boot_check_delay_sec)
			helpers.assert_eq(world.timers[1].armed, false)
			wrote(lines, "info", "Wake: the update-check schedule is re-evaluated.")
		end)
	end)

	helpers.it("ignores a wake before the start and keeps a stuck timer at one", function()
		with_world(function(world, lines)
			local owner = world.new()
			owner.on_wake()
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(texts(lines, "info"), {})
			owner.start()
			world.cancel_answer = false
			owner.on_wake()
			helpers.assert_eq(#world.timers, 1)
			wrote(lines, "error", NOT_RELEASED)
		end)
	end)
end)

helpers.describe("automatic check: channel changes and the interval", function()
	helpers.it("drops the offer and arms the schedule again on a channel change", function()
		with_world(function(world)
			local owner = world.due()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(owner.latest().tag, World.NEW)
			helpers.assert_eq(owner.on_channel_changed(), true)
			helpers.assert_nil(owner.latest())
			helpers.assert_eq(world.timers[#world.timers].armed, true)
			helpers.assert_eq(world.timers[#world.timers - 1].armed, false)
		end)
	end)

	helpers.it("answers false for a change its stuck timer cannot follow", function()
		with_world(function(world)
			local owner = world.new()
			owner.start()
			world.cancel_answer = false
			helpers.assert_eq(owner.on_channel_changed(), false)
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	helpers.it("frees the in-flight slot on a channel change and on stop", function()
		for _, action in ipairs({ "change", "restart" }) do
			with_world(function(world)
				local owner = world.due()
				if action == "change" then
					owner.on_channel_changed()
				else
					owner.stop()
					owner.start()
				end
				world.now = world.now + world.timing.reevaluate_sec
				world.fire()
				helpers.assert_eq(#world.requests, 2, action)
			end)
		end
	end)

	helpers.it("refuses an interval that is no preset", function()
		with_world(function(world, lines)
			helpers.assert_eq(world.new().set_interval(17), false)
			helpers.assert_eq(world.saves, 0)
			helpers.assert_nil(world.state.update_check_interval_seconds)
			wrote(lines, "error", "Check interval change refused: 17 s is not a preset.")
		end)
	end)
end)

helpers.describe("automatic check: the persisted interval", function()
	helpers.it("saves a new preset once, then re-arms the running schedule", function()
		with_world(function(world, lines)
			local owner = world.new()
			owner.start()
			helpers.assert_eq(owner.set_interval(3600), true)
			helpers.assert_eq(world.state.update_check_interval_seconds, 3600)
			helpers.assert_eq(world.timers[1].armed, false)
			helpers.assert_eq(#world.timers, 2)
			wrote(lines, "info", "Check interval set to 3600s.")
			helpers.assert_eq(owner.set_interval(3600), true)
			helpers.assert_eq(world.saves, 1)
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	helpers.it("arms nothing for a new preset before the start or behind a stuck timer", function()
		with_world(function(world)
			local owner = world.new()
			helpers.assert_eq(owner.set_interval(3600), true)
			helpers.assert_eq(#world.timers, 0)
			owner.start()
			world.cancel_answer = false
			helpers.assert_eq(owner.set_interval(1800), true)
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	for _, case in ipairs({
		{ label = "refused", save = function() return false end, detail = "save refused" },
		{ label = "raised", save = function() error("disk full", 0) end, detail = "disk full" },
		{ label = "truthy", save = function() return 1 end, detail = "save refused" },
	}) do
		helpers.it("restores the interval a save did not commit (" .. case.label .. ")", function()
			with_world(function(world, lines)
				world.state.update_check_interval_seconds = 1800
				world.save = case.save
				helpers.assert_eq(world.new().set_interval(3600), false)
				helpers.assert_eq(world.state.update_check_interval_seconds, 1800)
				wrote(lines, "error", "Check interval 3600s could not be saved (" .. case.detail .. ").")
			end)
		end)
	end

	helpers.it("leaves a value the refusing save wrote itself", function()
		with_world(function(world)
			world.state.update_check_interval_seconds = 1800
			world.save = function()
				world.state.update_check_interval_seconds = 300
				return false
			end
			helpers.assert_eq(world.new().set_interval(3600), false)
			helpers.assert_eq(world.state.update_check_interval_seconds, 300)
		end)
	end)
end)
