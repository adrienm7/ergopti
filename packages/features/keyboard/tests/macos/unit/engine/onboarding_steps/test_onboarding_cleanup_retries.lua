--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_cleanup_retries.lua

--- ==============================================================================
--- MODULE: Karabiner Install Cleanup Retries
--- DESCRIPTION:
--- Pins how keyboard/engine/runtime/onboarding.lua gives back a mounted volume,
--- a partial download and its own retry timer when macOS refuses at first: how
--- many times it tries, when, what it answers and what it logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local VOLUME = "/Volumes/Karabiner Test"
local CANCELED = ("Installer %s."):format("cancelled")
local RETRY_DELAY_SEC = 0.25

--- Stops the onboarding and keeps the answer in world.outcomes.
--- @param world table Scenario world.
local function stop(world)
	helpers.assert_eq(world.onboarding.stop(function(ok, detail)
		world.outcomes[#world.outcomes + 1] = { "stop", ok, detail }
	end), true)
end

--- Fires every armed retry until none is left.
--- @param world table Scenario world.
--- @return number fired
local function fire_all(world)
	local fired = 0
	while fired < 10 and world.calls.fire_next_timer() do fired = fired + 1 end
	return fired
end

--- The log lines of one level that start with a message.
--- @param world table Scenario world.
--- @param level string Level.
--- @param start string Start of the message.
--- @return table messages Messages, without level and tag.
local function messages(world, level, start)
	local prefix, out = level .. "|" .. World.TAG .. "|", {}
	for _, line in ipairs(world.lines) do
		local message = line:sub(1, #prefix) == prefix and line:sub(#prefix + 1) or nil
		if message and message:sub(1, #start) == start then out[#out + 1] = message end
	end
	return out
end





-- =====================================
-- =====================================
-- ======= 1/ Volume And Partial =======
-- =====================================
-- =====================================

helpers.describe("karabiner install cleanup: volume and partial", function()
	helpers.it("ejects again a volume macOS refused to eject", function()
		for _, refusal in ipairs({ { false, "detach refused" }, { "throw", "" } }) do
			World.run({ detach_results = { refusal[1] } }, function(world)
				local task = World.advance(world, "install")
				stop(world)
				task:complete(15, "", "")
				helpers.assert_eq(world.outcomes, {}, "nothing is answered while the volume stays")
				World.assert_logged(world, "error", "stale package completion: exact installer mount detach failed for '"
					.. VOLUME .. "': " .. refusal[2])
				local owner = world.onboarding._install_owner
				helpers.assert_eq(owner.cleanup_debt.mount_point, VOLUME)
				helpers.assert_eq(owner.cleanup_debt.pending, true)
				helpers.assert_eq(world.calls.fire_next_timer(), true)
				helpers.assert_eq(#world.calls.detaches, 2)
				helpers.assert_nil(owner.cleanup_debt.mount_point)
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
				helpers.assert_eq(world.calls.fire_next_timer(), false)
			end)
		end
	end)

	helpers.it("removes again a partial macOS refused to remove", function()
		for _, refusal in ipairs({ { false, "remove refused" }, { "throw", "" } }) do
			World.run({ remove_results = { refusal[1] } }, function(world)
				local task = World.advance(world, "download")
				stop(world)
				task:complete(15, "", "")
				World.assert_logged(world, "error", "stale download completion: exact installer partial cleanup failed for '"
					.. PARTIAL .. "': " .. refusal[2])
				local owner = world.onboarding._install_owner
				helpers.assert_eq(owner.cleanup_debt.partial, PARTIAL)
				helpers.assert_eq(owner.unique_partial, PARTIAL)
				helpers.assert_eq(world.outcomes, {})
				helpers.assert_eq(world.calls.fire_next_timer(), true)
				helpers.assert_eq(world.calls.removes, { PARTIAL, PARTIAL })
				helpers.assert_nil(owner.cleanup_debt.partial)
				helpers.assert_nil(world.onboarding._install_owner)
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
			end)
		end
	end)

	helpers.it("takes a partial that is already gone as removed", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			os.remove = function() return nil, "No such file or directory", 2 end
			task:complete(22, "", "")
			helpers.assert_nil(world.onboarding._install_owner)
			World.assert_logged(world, "debug", "download failure: exact installer partial settled for '" .. PARTIAL .. "'.")
			helpers.assert_eq(messages(world, "error", "download failure:"), {})
		end)
	end)

	helpers.it("cleans up a failed install by itself, without anyone stopping it", function()
		World.run({ remove_results = { false } }, function(world)
			World.advance(world, "download"):complete(22, "", "")
			helpers.assert_eq(#world.outcomes, 1)
			helpers.assert_eq(world.calls.timers[1].delay, RETRY_DELAY_SEC)
			World.assert_last_line(world, "debug",
				"installer terminal cleanup: installer cleanup retry 1/3 armed in 0.25s.")
			world.calls.fire_next_timer()
			World.assert_logged(world, "debug",
				"installer terminal cleanup: exact installer partial settled for '" .. PARTIAL .. "'.")
			helpers.assert_nil(world.onboarding._install_owner)
			helpers.assert_eq(#world.outcomes, 1)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ The Deadline =======
-- ===============================
-- ===============================

helpers.describe("karabiner install cleanup: deadline", function()
	helpers.it("answers after three retries that a task never exited, and keeps it", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			stop(world)
			helpers.assert_eq(messages(world, "debug", "M.stop: installer cleanup"),
				{ "M.stop: installer cleanup retry 1/3 armed in 0.25s." })
			helpers.assert_eq(fire_all(world), 3)
			helpers.assert_eq(messages(world, "debug", "M.stop: installer cleanup"), {
				"M.stop: installer cleanup retry 1/3 armed in 0.25s.",
				"M.stop: installer cleanup retry 2/3 armed in 0.25s.",
				"M.stop: installer cleanup retry 3/3 armed in 0.25s." })
			World.assert_last_line(world, "error", "M.stop: installer cleanup deadline reached after 3 retry attempt(s).")
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", false, "onboarding-cleanup-timeout" } })
			helpers.assert_eq(world.onboarding._active_tasks, { [task] = true })
			helpers.assert_eq(world.onboarding._install_owner.cleanup_debt.partial, PARTIAL)
			task:complete(15, "", "")
			helpers.assert_eq(#world.outcomes, 2)
			helpers.assert_eq(world.calls.removes, { PARTIAL })
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)

	helpers.it("answers that a volume never let go, and keeps its name", function()
		World.run({ detach_failures = 20 }, function(world)
			local task = World.advance(world, "install")
			stop(world)
			helpers.assert_eq(world.onboarding._install_owner.cleanup_debt.mount_point, VOLUME,
				"the volume is owed while the task still uses it")
			helpers.assert_eq(#world.calls.detaches, 0)
			task:complete(15, "", "")
			fire_all(world)
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", false, "onboarding-cleanup-timeout" } })
			helpers.assert_eq(world.onboarding._install_owner.mount_point, VOLUME)
		end)
	end)

	helpers.it("answers a later stop at once from an install already given up", function()
		World.run({}, function(world)
			World.advance(world, "download")
			world.onboarding.stop()
			fire_all(world)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_eq(world.onboarding._install_owner.stage, "failed")
			stop(world)
			helpers.assert_eq(world.outcomes[2], { "stop", false, "onboarding-cleanup-timeout" })
			helpers.assert_eq(world.onboarding._install_owner.stage, "failed", "an ended install does not become stopping")
			World.assert_last_line(world, "error",
				"Onboarding stop incomplete; exact cleanup debt retained for retry.")
			helpers.assert_eq(#world.outcomes, 2)
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ The Retry Timer Itself =======
-- =========================================
-- =========================================

helpers.describe("karabiner install cleanup: its timer", function()
	helpers.it("tries the next one when a retry timer is refused", function()
		for _, refusal in ipairs({ { false, "false" }, { "nil", "nil" }, { "throw", "synthetic timer arm failure" } }) do
			World.run({ timer_after_results = { refusal[1] } }, function(world)
				local task = World.advance(world, "download")
				stop(world)
				local message = messages(world, "error", "M.stop: installer cleanup retry timer was not committed: ")[1]
				helpers.assert_true(message:find(refusal[2], 1, true) ~= nil, message)
				helpers.assert_eq(messages(world, "debug", "M.stop: installer cleanup"),
					{ "M.stop: installer cleanup retry 2/3 armed in 0.25s." })
				helpers.assert_eq(world.outcomes, {})
				task:complete(15, "", "")
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
				for _, timer in ipairs(world.calls.timers) do helpers.assert_eq(timer.cancelled, true) end
			end)
		end
	end)

	helpers.it("answers that it cannot retry when every timer is refused", function()
		World.run({ timer_after_results = { false, false, false } }, function(world)
			World.advance(world, "download")
			stop(world)
			helpers.assert_eq(#messages(world, "error", "M.stop: installer cleanup retry timer was not committed"), 3)
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", false, "onboarding-cleanup-timer-refused" } })
			helpers.assert_eq(next(world.onboarding._install_owner.cleanup_debt.retry_timer_owners), nil)
		end)
	end)

	helpers.it("keeps a refused timer it could not cancel until it can", function()
		for _, refusal in ipairs({ { false, "false" }, { "throw", "" } }) do
			World.run({ timer_after_results = { false }, timer_cancel_results = { refusal[1], refusal[1] } }, function(world)
				local task = World.advance(world, "download")
				stop(world)
				World.assert_logged(world, "error", "M.stop acquisition rollback: "
					.. "exact installer cleanup retry timer remains scheduler-owned: " .. refusal[2])
				task:complete(15, "", "")
				fire_all(world)
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
				helpers.assert_nil(world.onboarding._install_owner)
				for _, timer in ipairs(world.calls.timers) do helpers.assert_nil(timer.timer) end
			end)
		end
	end)

	helpers.it("ignores a retry that fires before its timer is confirmed or after it was canceled", function()
		World.run({}, function(world)
			local scheduler = require("core.events.timer_scheduler")
			local after = scheduler.after
			scheduler.after = function(delay, fn) fn(); return after(delay, fn) end
			local task = World.advance(world, "download")
			stop(world)
			helpers.assert_eq(messages(world, "debug", "M.stop: installer stage"), {},
				"an early tick signals nothing again")
			local stale = world.calls.timers[1].callback
			task:complete(15, "", "")
			local lines, outcomes = #world.lines, #world.outcomes
			stale()
			helpers.assert_eq(#world.lines, lines)
			helpers.assert_eq(#world.outcomes, outcomes)
		end)
	end)

	helpers.it("signals again only the task of the install that armed the retry", function()
		World.run({ terminate_results = { download = { false, false } } }, function(world)
			local task = World.advance(world, "download")
			stop(world)
			world.calls.fire_next_timer()
			helpers.assert_eq(task.terminate_calls, 2)
			helpers.assert_eq(#messages(world, "error", "M.stop: termination signal refused"), 2)
			helpers.assert_eq(world.outcomes,
				{ { false, CANCELED }, { "stop", false, "onboarding-task-termination-refused" } })
			world.calls.fire_next_timer()
			helpers.assert_eq(task.terminate_calls, 3)
			World.assert_logged(world, "debug", "M.stop: termination signal accepted for installer stage 'download'")
			task:complete(15, "", "")
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)
end)
