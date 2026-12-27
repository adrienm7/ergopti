--- tests/unit/shortcuts/engine/script_control/reentry/test_reentrant_ports.lua

--- ==============================================================================
--- MODULE: Script Control Reentrant Ports
--- DESCRIPTION:
--- A port that calls back into the driver, or answers out of its contract, in
--- the middle of a transition never loses a fence, queues a stale pause, grants
--- an observer a commit that failed or makes a registration raise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

--- Binds an observer of the physical pause; `on_record` sees each record.
local function observe(desk, on_record)
	local records, ticks = {}, 0
	package.loaded["shortcuts.adapters.physical_observation_clock"].now = function()
		ticks = ticks + 1
		return 1000 + ticks
	end
	helpers.assert_true(desk.sc.bind_physical_pause_observer({}, 100, function(record)
		records[#records + 1] = record
		if on_record then on_record(record) end
		return true
	end) ~= nil)
	return records
end

helpers.describe("script control: reentrant and faulty ports", function()
	helpers.it("keeps the newer fence when an old release is acknowledged late", function()
		Desk.run(function(desk)
			desk.start()
			local input = package.loaded["platform.input.synthetic_input"]
			local release = input.release_admission_fence
			input.release_admission_fence = function(token)
				release(token)
				return true
			end
			local read = desk.karabiner.get_enabled
			desk.karabiner.get_enabled = function()
				desk.karabiner.get_enabled = function() return false end
				desk.sc.stop()
				desk.sc.pause_all()
				desk.karabiner.get_enabled = read
				error("enabled state exploded", 0)
			end
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			desk.enabled = false
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_true(desk.fence == nil, "the second pause's fence is released")
		end)
	end)

	helpers.it("queues no second pause when the observer resumes at completion", function()
		Desk.run(function(desk)
			desk.start()
			local resumed = false
			observe(desk, function(record)
				if record.source == "pause" and desk.sc.is_paused() and not resumed then
					resumed = true
					desk.sc.resume_all()
				end
			end)
			desk.sc.pause_all()
			desk.sc.resume_all()
			desk.sc.pause_all()
			desk.turn()
			desk.answer(true, "paused")
			desk.turn()
			desk.answer(true, "resumed")
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(desk.count("remapper.pause"), 1, "the resume is not undone")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("grants no commit to a pause whose announcement raised", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			local records = observe(desk)
			local notifications = package.loaded["core.ui.engine.notifications"]
			local notify = notifications.notify
			notifications.notify = function()
				notifications.notify = notify
				error("notification center exploded", 0)
			end
			desk.sc.pause_all()
			helpers.assert_eq(records[#records].source, "pause")
			helpers.assert_eq(records[#records].complete, false)
		end)
	end)
end)

helpers.describe("script control: a fence refused during the drain", function()
	helpers.it("refuses a pause whose fence is not the published one", function()
		Desk.run(function(desk)
			desk.start()
			local records = observe(desk)
			desk.defer_idle = true
			local input = package.loaded["platform.input.synthetic_input"]
			local granted = 0
			input.acquire_admission_fence = function()
				granted = granted + 1
				local token = { serial = granted }
				-- The drain is delivered again, and a second fence granted, inside
				-- the first acquisition.
				if granted == 1 then desk.idle[1]() end
				return token
			end
			desk.sc.pause_all()
			desk.idle[1]()
			helpers.assert_true(desk.logged("error",
				"synthetic input admission fence ownership changed before pause"))
			helpers.assert_eq(desk.shown(), "script_control.pause_failed/error")
			helpers.assert_eq(records[#records].source, "pause")
			helpers.assert_eq(records[#records].stage, "incomplete", "the observer is told it ended")
		end)
	end)

	helpers.it("grants no commit when the fence it asked for is refused after all", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			local records = observe(desk)
			desk.defer_idle = true
			local input = package.loaded["platform.input.synthetic_input"]
			local acquire = input.acquire_admission_fence
			local notifications = package.loaded["core.ui.engine.notifications"]
			local notify = notifications.notify
			input.acquire_admission_fence = function(owner)
				input.acquire_admission_fence = acquire
				-- The drain delivered again pauses, its announcement raises, and
				-- the first acquisition then answers no fence.
				notifications.notify = function()
					notifications.notify = notify
					error("notification center exploded", 0)
				end
				helpers.assert_eq(pcall(desk.idle[1]), false)
				return nil
			end
			desk.sc.pause_all()
			desk.idle[1]()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(records[#records].stage, "incomplete")
			helpers.assert_eq(records[#records].complete, false)
		end)
	end)
end)

helpers.describe("script control: reentrant owners and toggles", function()
	helpers.it("registers an owner whose pause resumes the driver", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			desk.sc.pause_all()
			local registered = desk.sc.register_pause_owner("llm_startup", {
				pause = function()
					desk.sc.resume_all()
					return true
				end,
				resume = function() return true end,
			})
			helpers.assert_eq(registered, true)
			helpers.assert_eq(desk.sc.is_paused(), false)
		end)
	end)

	helpers.it("keeps the debt of an owner that resumed the driver then refused", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			desk.sc.pause_all()
			local registered = desk.sc.register_pause_owner("llm_startup", {
				pause = function()
					desk.sc.resume_all()
					return false
				end,
				resume = function() return false end,
			})
			helpers.assert_eq(registered, true, "the refusing owner stays registered")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
		end)
	end)

	helpers.it("answers a toggle that raised as failed, whatever the error value", function()
		Desk.run(function(desk)
			desk.start()
			desk.enabled = false
			desk.sc.pause_all()
			package.loaded["core.ui.engine.notifications"].notify = function() error(true) end
			helpers.assert_eq(desk.sc.toggle(), false)
		end)
	end)
end)
