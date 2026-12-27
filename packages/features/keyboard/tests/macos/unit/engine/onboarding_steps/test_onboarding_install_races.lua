--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_install_races.lua

--- ==============================================================================
--- MODULE: Karabiner Install Races
--- DESCRIPTION:
--- Pins what keyboard/engine/runtime/onboarding.lua keeps, retries and answers
--- when two things happen at once: a stop while a task is created, an exit
--- inside a refused signal, a retry timer that will not let go, and a stop that
--- finds both an install and a waiting wizard.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local CANCELED = ("Installer %s."):format("cancelled")
local OWNED_TIMER = "exact installer cleanup retry timer remains scheduler-owned: false."

--- Stops the onboarding and keeps the answer in world.outcomes.
--- @param world table Scenario world.
local function stop(world)
	helpers.assert_eq(world.onboarding.stop(function(ok, detail)
		world.outcomes[#world.outcomes + 1] = { "stop", ok, detail }
	end), true)
end

--- Makes the scheduler refuse its next cancellations.
--- @param refusals number How many are refused.
local function refuse_cancels(refusals)
	local scheduler = require("core.events.timer_scheduler")
	local cancel = scheduler.cancel
	scheduler.cancel = function(handle)
		if refusals > 0 then
			refusals = refusals - 1
			return false
		end
		return cancel(handle)
	end
end





-- ==================================
-- ==================================
-- ======= 1/ Creating A Task =======
-- ==================================
-- ==================================

helpers.describe("karabiner install races: creating a task", function()
	helpers.it("does not start a task whose install was stopped while it was created", function()
		World.run({}, function(world)
			local new = hs.task.new
			hs.task.new = function(...)
				local task = new(...)
				world.onboarding.stop()
				return task
			end
			World.install(world)
			local task = World.task(world, "download")
			helpers.assert_eq(task.start_calls, 0)
			helpers.assert_eq(world.onboarding._active_tasks, {})
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			task:complete(0, "", "")
			World.assert_last_line(world, "warn", "Duplicate download completion ignored for installer epoch 1.")
			helpers.assert_eq(#world.calls.tasks, 1)
		end)
	end)

	helpers.it("ignores the completion of a task macOS said it did not create", function()
		World.run({}, function(world)
			local new, created = hs.task.new, nil
			hs.task.new = function(...) created = new(...); return nil end
			World.install(world)
			helpers.assert_eq(world.outcomes, { { false, "Download failed: Failed to create download task." } })
			created:complete(0, "", "")
			World.assert_last_line(world, "warn", "Duplicate download completion ignored for installer epoch 1.")
		end)
	end)
end)

helpers.describe("karabiner install races: stopped between two stages", function()
	helpers.it("downloads nothing more once its window stopped it", function()
		World.run({}, function(world)
			world.onboarding.open_download_progress = function()
				return { downloaded = function() world.onboarding.stop() end, finished = function() end }
			end
			os.remove = function() return nil, "busy", 13 end
			World.advance(world, "download")
			World.succeed(world, "download")
			helpers.assert_eq(#world.calls.tasks, 1)
			World.assert_logged(world, "error", "M.stop: exact installer partial cleanup failed")
			World.assert_logged(world, "error", "download successor fence: exact installer partial cleanup failed")
			World.assert_not_logged(world, "success", "Download complete.")
		end)
	end)

	helpers.it("mounts nothing once its window stopped it at the end", function()
		World.run({}, function(world)
			world.onboarding.open_download_progress = function()
				return { downloaded = function() end, finished = function() world.onboarding.stop() end }
			end
			World.advance(world, "checksum")
			World.succeed(world, "checksum")
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "mount"), 0)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
		end)
		World.run({ remove_results = { false, false } }, function(world)
			world.onboarding.open_download_progress = function()
				return { downloaded = function() end, finished = function() world.onboarding.stop() end }
			end
			World.advance(world, "download"):complete(22, "", "")
			World.assert_logged(world, "debug", "cache completion fence: exact installer partial settled for '")
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
		end)
	end)

	helpers.it("asks for no password once stopped while it looked for the package", function()
		World.run({ detach_results = { false } }, function(world)
			World.advance(world, "mount")
			local execute = hs.execute
			hs.execute = function(command)
				if command:find("/bin/ls ", 1, true) then world.onboarding.stop() end
				return execute(command)
			end
			World.succeed(world, "mount")
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "install"), 0)
			World.assert_logged(world, "error", "M.stop: exact installer mount detach failed")
			World.assert_logged(world, "debug", "privileged installer fence: exact installer mount detached from")
			helpers.assert_eq(world.notices, { { "karabiner.downloading", "info" } })
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
		end)
	end)
end)

helpers.describe("karabiner install races: what it owes", function()
	helpers.it("owns the install before it reads the pin", function()
		World.run({}, function(world)
			local seen
			world.onboarding.load_manifest = function()
				local owner = world.onboarding._install_owner
				seen = { owner.stage, owner.cleanup_debt.pending, World.install(world) }
			end
			World.install(world)
			helpers.assert_eq(seen, { "preparing", false, false })
			helpers.assert_eq(world.outcomes[1], { false, "An installer operation is already active." })
		end)
	end)

	helpers.it("owes the running task until it exits, then forgets it entirely", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			local debt = world.onboarding._install_owner.cleanup_debt
			stop(world)
			helpers.assert_eq(debt.tasks, { [task] = "download" })
			helpers.assert_eq(debt.termination_accepted, { [task] = true })
			helpers.assert_eq(debt.pending, true)
			task:complete(15, "", "")
			helpers.assert_eq({ debt.tasks, debt.termination_accepted, debt.termination_decisions }, { {}, {}, {} })
			helpers.assert_eq(debt.pending, false)
		end)
	end)

	helpers.it("owes a partial that a failed download could not remove", function()
		World.run({ remove_results = { false } }, function(world)
			local task = World.advance(world, "download")
			local debt = world.onboarding._install_owner.cleanup_debt
			task:complete(22, "", "")
			helpers.assert_eq(debt.partial, PARTIAL)
			helpers.assert_eq(debt.pending, true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Stopping Twice =======
-- =================================
-- =================================

helpers.describe("karabiner install races: stops", function()
	helpers.it("answers a refusal to the caller even when the task exits inside the signal", function()
		World.run({ complete_on_terminate = true, terminate_results = { download = { false } } }, function(world)
			World.advance(world, "download")
			stop(world)
			helpers.assert_eq(world.outcomes,
				{ { false, CANCELED }, { "stop", false, "onboarding-task-termination-refused" } })
			stop(world)
			helpers.assert_eq(world.outcomes[3], { "stop", true, "onboarding-stopped" }, "the refusal is told once")
		end)
	end)

	helpers.it("starts no install while a stop is being answered", function()
		World.run({ choices = { "karabiner.onboarding.btn_open_settings" } }, function(world)
			world.onboarding.health_check = function() return { ke_installed = true, grabber_present = true } end
			world.onboarding.open_system_extensions_pane = function() end
			world.onboarding.run_first_run_wizard()
			local scheduler = require("core.events.timer_scheduler")
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				scheduler.cancel = cancel
				helpers.assert_eq(World.install(world), false)
				return cancel(handle)
			end
			stop(world)
			helpers.assert_eq(world.outcomes,
				{ { false, "An installer operation is already active." }, { "stop", true, "onboarding-stopped" } })
			helpers.assert_eq(world.calls.tasks, {})
		end)
	end)

	helpers.it("does not answer that all is stopped while the wizard's timer stays", function()
		World.run({ choices = { "karabiner.onboarding.btn_open_settings" }, complete_on_terminate = true }, function(world)
			world.onboarding.health_check = function() return { ke_installed = true, grabber_present = true } end
			world.onboarding.open_system_extensions_pane = function() end
			world.onboarding.run_first_run_wizard()
			World.advance(world, "download")
			refuse_cancels(3)
			stop(world)
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", false, "onboarding-stop-incomplete" } })
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ A Stuck Retry Timer =======
-- ======================================
-- ======================================

helpers.describe("karabiner install races: a stuck retry timer", function()
	helpers.it("cancels the retry's own timer as it fires", function()
		World.run({}, function(world)
			World.advance(world, "download")
			stop(world)
			world.calls.timers[1].callback()
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_eq(world.calls.timers[2].cancelled, false)
			refuse_cancels(1)
			world.calls.timers[2].callback()
			World.assert_logged(world, "error", "M.stop retry delivery: " .. OWNED_TIMER)
		end)
	end)

	helpers.it("arms another retry while the first timer will not be canceled", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			world.onboarding.stop()
			refuse_cancels(2)
			task:complete(15, "", "")
			World.assert_logged(world, "error", "stale download completion: " .. OWNED_TIMER)
			helpers.assert_eq(world.outcomes, {}, "the install is not over while its timer stays")
			helpers.assert_eq(#world.calls.timers, 2)
			helpers.assert_eq(world.onboarding._install_owner.cleanup_debt.pending, true)
			helpers.assert_eq(world.onboarding.stop(), false)
			helpers.assert_eq(#world.calls.timers, 3, "the stop tries again in its turn")
			world.calls.timers[3].callback()
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_nil(world.onboarding._install_owner)
			for _, timer in ipairs(world.calls.timers) do helpers.assert_eq(timer.cancelled, true) end
		end)
	end)

	helpers.it("keeps an ended install until its last timer is canceled", function()
		World.run({ terminate_results = { download = { false } } }, function(world)
			local task = World.advance(world, "download")
			stop(world)
			helpers.assert_eq(#world.outcomes, 2)
			refuse_cancels(1)
			task:complete(15, "", "")
			local owner = world.onboarding._install_owner
			helpers.assert_not_nil(owner, "the timer is still owed")
			helpers.assert_eq(owner.cleanup_debt.pending, true)
			helpers.assert_eq(World.install(world), false)
			world.calls.timers[2].callback()
			helpers.assert_nil(world.onboarding._install_owner)
			helpers.assert_eq(#world.outcomes, 3)
		end)
	end)
end)
