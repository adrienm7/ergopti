--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_second_overlaps.lua

--- ==============================================================================
--- MODULE: Karabiner Install Stops That Overlap Another Step
--- DESCRIPTION:
--- A stop can arrive while a task is being started, while the verified file is
--- being moved or from inside another stop, and the wizard can start again before
--- a stop is answered: every caller is still told once, and nothing is left over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local CANCELED = { false, "Installer cancelled." }
local STOPPED = { true, "onboarding-stopped" }

--- Stops the onboarding and keeps the answers in the world.
--- @param world table Scenario world.
local function stop(world)
	world.answered = world.answered or {}
	world.onboarding.stop(function(ok, detail) world.answered[#world.answered + 1] = { ok, detail } end)
end

--- Runs something inside the start of the next task macOS creates, which then
--- refuses to start.
--- @param during function fn()
local function refuse_next_start(during)
	local new = hs.task.new
	hs.task.new = function(...)
		hs.task.new = new
		local task = new(...)
		task.start = function() during(); return false end
		return task
	end
end

helpers.describe("an install stopped while a task is being started", function()
	helpers.it("answers the stop once the retry finds nothing left", function()
		World.run({}, function(world)
			World.advance(world, "checksum")
			refuse_next_start(function() stop(world) end)
			World.succeed(world, "checksum")
			helpers.assert_eq(world.outcomes, { { false, "Mount failed: Failed to start mount task." } })
			helpers.assert_eq(world.answered, {}, "the retry still owns the answer")
			while world.calls.fire_next_timer() do end
			helpers.assert_eq(world.answered, { STOPPED })
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)

	helpers.it("downloads nothing when the check of the cached DMG was the one stopped", function()
		World.run({ files = { [World.CACHE_PATH] = true } }, function(world)
			refuse_next_start(function() stop(world) end)
			helpers.assert_eq(World.install(world), true)
			helpers.assert_eq(world.notices, {}, "no download is announced")
			helpers.assert_eq(#world.calls.tasks, 1)
			while world.calls.fire_next_timer() do end
			helpers.assert_eq(world.outcomes, { CANCELED })
			helpers.assert_eq(world.answered, { STOPPED })
		end)
	end)

	helpers.it("says that the fetch did not start when it was stopped while the cache was read", function()
		World.run({}, function(world)
			local ensure, started = world.onboarding.ensure_dmg_cached, nil
			world.onboarding.ensure_dmg_cached = function(...) started = ensure(...) end
			io.open = function() stop(world); return nil, "No such file" end
			World.install(world)
			helpers.assert_eq(started, false)
			helpers.assert_eq(#world.calls.tasks, 0)
			helpers.assert_eq(world.outcomes, { CANCELED })
			helpers.assert_eq(world.answered, { STOPPED })
		end)
	end)
end)

helpers.describe("an install stopped while its verified file is being moved", function()
	helpers.it("owes no partial once the file has left its place", function()
		World.run({ remove_refuses = true }, function(world)
			World.advance(world, "checksum")
			local rename = os.rename
			os.rename = function(...) stop(world); return rename(...) end
			World.succeed(world, "checksum")
			helpers.assert_eq(world.outcomes, { CANCELED })
			helpers.assert_eq(world.answered, { STOPPED })
			helpers.assert_nil(world.onboarding._install_owner, "a new install may start")
		end)
	end)
end)

helpers.describe("a stop inside a stop", function()
	helpers.it("runs the end of a task once, and logs the second one", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			local signals = 0
			task.terminate = function(self)
				signals = signals + 1
				self:complete(15, "", "")
				if signals == 1 then world.onboarding.stop() end
				return self
			end
			stop(world)
			helpers.assert_eq(signals, 2)
			helpers.assert_eq(World.level(world.lines, "warn"),
				{ "warn|" .. World.TAG .. "|Duplicate download completion ignored for installer epoch 1." })
			helpers.assert_eq(world.outcomes, { CANCELED })
			helpers.assert_eq(world.answered, { STOPPED })
		end)
	end)

	helpers.it("numbers the next install after the stop", function()
		World.run({}, function(world)
			World.advance(world, "download"):complete(22, "", "")
			world.onboarding.stop()
			local second = World.advance(world, "download")
			second:complete(22, "", "")
			second:complete(22, "", "")
			helpers.assert_eq(World.level(world.lines, "warn"),
				{ "warn|" .. World.TAG .. "|Duplicate download completion ignored for installer epoch 3." })
		end)
	end)
end)
