--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_stop_joins.lua

--- ==============================================================================
--- MODULE: Karabiner Install Stop
--- DESCRIPTION:
--- Pins what keyboard/engine/runtime/onboarding.lua answers to whoever stops a
--- running install: the outcome and reason each caller receives, once and in
--- order, what is cleaned, and the log line of each case.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local REFUSED = "onboarding-task-termination-refused"
local CANCELED = ("Installer %s."):format("cancelled")

--- Stops the onboarding and keeps every answer, in order, in world.outcomes.
--- @param world table Scenario world.
--- @param name string|nil Name of the caller in the answers.
--- @return any accepted
local function stop(world, name)
	return world.onboarding.stop(function(ok, detail)
		world.outcomes[#world.outcomes + 1] = { name or "stop", ok, detail }
	end)
end

helpers.describe("karabiner install stop: settled", function()
	helpers.it("answers at once when nothing runs", function()
		World.run({}, function(world)
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(stop(world), true)
			helpers.assert_eq(world.outcomes, { { "stop", true, "onboarding-stopped" } })
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("answers nobody when it is given no function to call", function()
		World.run({}, function(world)
			helpers.assert_eq(world.onboarding.stop("later"), true)
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("tells two installs apart in the log", function()
		World.run({}, function(world)
			local first = World.advance(world, "download")
			world.onboarding.stop()
			first:complete(15, "", "")
			first:complete(15, "", "")
			local second = World.advance(world, "download")
			second:complete(22, "", "")
			second:complete(22, "", "")
			local warnings = World.level(world.lines, "warn")
			helpers.assert_eq(#warnings, 2)
			helpers.assert_true(warnings[1] ~= warnings[2], warnings[1])
		end)
	end)
end)

helpers.describe("karabiner install stop: a running stage", function()
	helpers.it("waits for the running stage to exit, then tells the install and every caller", function()
		for _, case in ipairs({
			{ "download", "stale download completion" }, { "checksum", "stale checksum completion" },
			{ "mount", "stale mount completion" }, { "install", "stale package completion" },
		}) do
			World.run({}, function(world)
				local stage, context = case[1], case[2]
				local task = World.advance(world, stage)
				local owner = world.onboarding._install_owner
				helpers.assert_eq(stop(world, "first"), true)
				helpers.assert_eq(stop(world, "second"), true)
				helpers.assert_eq(world.onboarding.stop(), false, "a caller without a callback reads it is not settled")
				helpers.assert_eq(owner.stage, "stopping")
				helpers.assert_eq(world.outcomes, {}, stage)
				helpers.assert_eq(task.terminate_calls, 1, stage)
				World.assert_logged(world, "debug", "M.stop: termination signal accepted for installer stage '" .. stage
					.. "'; awaiting exact exit.")
				World.assert_logged(world, "debug", "M.stop: installer stage '" .. stage
					.. "' already accepted its termination signal; awaiting exact exit.")
				World.assert_last_line(world, "debug", "Onboarding stop is awaiting exact installer cleanup settlement.")
				task:complete(15, "", "")
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "first", true, "onboarding-stopped" },
					{ "second", true, "onboarding-stopped" } }, stage)
				if stage == "download" or stage == "checksum" then
					helpers.assert_eq(world.calls.removes, { PARTIAL })
					World.assert_logged(world, "debug", context .. ": exact installer partial settled for '" .. PARTIAL .. "'.")
				elseif stage == "install" then
					World.assert_logged(world, "debug", context .. ": exact installer mount detached from")
				end
				helpers.assert_eq(World.level(world.lines, "error"), {})
				helpers.assert_nil(world.onboarding._install_owner)
				helpers.assert_eq(world.calls.fire_next_timer(), false, "no retry stays armed")
				helpers.assert_eq(World.install(world), true, "a new install can start")
			end)
		end
	end)

	helpers.it("ejects a volume mounted by a stage that ended after the stop", function()
		World.run({}, function(world)
			World.advance(world, "mount")
			stop(world)
			World.succeed(world, "mount")
			World.assert_logged(world, "debug",
				"stale mount completion: exact installer mount detached from '/Volumes/Karabiner Test'.")
			helpers.assert_eq(#world.calls.detaches, 1)
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "install"), 0)
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
		end)
	end)

	helpers.it("removes the partial of a download that ended well after the stop", function()
		World.run({}, function(world)
			World.advance(world, "download")
			stop(world)
			World.succeed(world, "download")
			helpers.assert_eq(world.calls.removes, { PARTIAL })
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "checksum"), 0)
		end)
	end)
end)

helpers.describe("karabiner install stop: callers", function()
	helpers.it("refuses a new install until the stop is answered", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			stop(world)
			helpers.assert_eq(World.install(world), false)
			helpers.assert_eq(world.outcomes, { { false, "An installer operation is already active." } })
			task:complete(15, "", "")
			helpers.assert_eq(World.install(world), true)
		end)
	end)

	helpers.it("answers a caller that stops again from its own answer, and survives one that raises", function()
		World.run({}, function(world)
			local answers = {}
			local task = World.advance(world, "download")
			world.onboarding.stop(function()
				answers[#answers + 1] = "first"
				world.onboarding.stop(function(ok, detail) answers[#answers + 1] = { ok, detail } end)
			end)
			world.onboarding.stop(function() error("caller gone", 0) end)
			world.onboarding.stop(function() answers[#answers + 1] = "third" end)
			task:complete(15, "", "")
			helpers.assert_eq(answers, { "first", { true, "onboarding-stopped" }, "third" })
			World.assert_logged(world, "error", "Onboarding stop continuation failed: caller gone")
		end)
	end)

	helpers.it("logs an install callback that raises", function()
		World.run({}, function(world)
			world.onboarding.load_manifest = function() return nil end
			world.onboarding.install_karabiner_elements(function() error("menu gone", 0) end)
			World.assert_logged(world, "error", "Karabiner installer terminal callback failed: menu gone")
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)
end)

helpers.describe("karabiner install stop: refused", function()
	helpers.it("answers at once that a task refused to stop, then retries by itself", function()
		for answer, printed in pairs({ [false] = "false", ["nil"] = "nil", throw = "" }) do
			World.run({ terminate_results = { download = { answer } } }, function(world)
				local task = World.advance(world, "download")
				helpers.assert_eq(stop(world), true)
				helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", false, REFUSED } })
				World.assert_logged(world, "error",
					"M.stop: termination signal refused for installer stage 'download': " .. printed)
				World.assert_last_line(world, "error",
					"Onboarding stop incomplete; exact cleanup debt retained for retry.")
				helpers.assert_eq(world.calls.fire_next_timer(), true)
				helpers.assert_eq(task.terminate_calls, 2)
				task:complete(15, "", "")
				helpers.assert_eq(#world.outcomes, 2)
				helpers.assert_eq(world.calls.removes, { PARTIAL })
				helpers.assert_nil(world.onboarding._install_owner)
			end)
		end
	end)

	helpers.it("answers false to a caller without a callback", function()
		World.run({ terminate_results = { download = { false, false } } }, function(world)
			World.advance(world, "download")
			helpers.assert_eq(world.onboarding.stop(), false)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_eq(stop(world, "late"), true)
			helpers.assert_eq(world.outcomes[2], { "late", false, REFUSED })
		end)
	end)

	helpers.it("settles inside a signal that ends the task at once", function()
		World.run({ complete_on_terminate = true }, function(world)
			World.advance(world, "download")
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)
end)

helpers.describe("karabiner install stop: exits inside the signal", function()
	helpers.it("reports a refusal even when the task ended inside the refused signal", function()
		World.run({ complete_on_terminate = true, terminate_results = { download = { false } } }, function(world)
			World.advance(world, "download")
			helpers.assert_eq(world.onboarding.stop(), false)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_nil(world.onboarding._install_owner)
			helpers.assert_eq(stop(world), true)
			helpers.assert_eq(world.outcomes[2], { "stop", true, "onboarding-stopped" })
		end)
	end)

	helpers.it("ignores a second completion inside one signal", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			task.terminate = function(self)
				self:complete(15, "", "first")
				self:complete(15, "", "second")
				return self
			end
			stop(world)
			World.assert_logged(world, "warn",
				"Duplicate synchronous download termination completion ignored for installer epoch 1.")
			helpers.assert_eq(world.outcomes, { { false, CANCELED }, { "stop", true, "onboarding-stopped" } })
		end)
	end)

	helpers.it("ends an install once when it is stopped while its task fails to start", function()
		World.run({ start_results = { mount = { false } }, terminate_results = { mount = { false, false, false, false } } },
			function(world)
				World.advance(world, "checksum")
				local new = hs.task.new
				hs.task.new = function(...)
					local task = new(...)
					local start = task.start
					task.start = function(self) world.onboarding.stop(); return start(self) end
					return task
				end
				World.succeed(world, "checksum")
				helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			end)
	end)
end)

helpers.describe("karabiner install stop: completions", function()
	helpers.it("ignores a second completion before the task's start is known", function()
		World.run({}, function(world)
			local new = hs.task.new
			hs.task.new = function(...)
				local task = new(...)
				local start = task.start
				task.start = function(self)
					self:complete(22, "", "first")
					self:complete(0, "", "")
					return start(self)
				end
				return task
			end
			World.install(world)
			World.assert_logged(world, "warn",
				"Duplicate pre-commit download completion ignored for installer epoch 1.")
			helpers.assert_eq(world.outcomes, { { false, "Download failed: curl rc=22 stderr=first" } })
		end)
	end)

	helpers.it("ignores a second completion of a stage that ended", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			task:complete(0, "", "")
			task:complete(0, "", "")
			World.assert_last_line(world, "warn", "Duplicate download completion ignored for installer epoch 1.")
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "checksum"), 1)
		end)
	end)

	helpers.it("gives no authority to an owner that is not the running install", function()
		World.run({}, function(world)
			local function refused(owner)
				local answer
				helpers.assert_eq(world.onboarding.ensure_dmg_cached({}, "/cache/x.dmg", function(...) answer = { ... } end, owner),
					false)
				helpers.assert_eq(answer, { false, "Installer authority is unavailable." })
			end
			refused(nil)
			refused("owner")
			local task = World.advance(world, "download")
			local owner = world.onboarding._install_owner
			refused({ epoch = owner.epoch })
			world.onboarding.stop()
			refused(owner)
			task:complete(15, "", "")
			refused(owner)
			helpers.assert_eq(#world.calls.tasks, 1)
		end)
	end)
end)
