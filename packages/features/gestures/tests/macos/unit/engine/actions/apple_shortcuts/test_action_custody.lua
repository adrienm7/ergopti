--- tests/unit/gestures/engine/actions/apple_shortcuts/test_action_custody.lua

--- ==============================================================================
--- MODULE: Pause and Cleanup of a Shortcut Run (macOS)
--- DESCRIPTION:
--- A run stopped by the pause of its parent at each step, and the private files
--- it leaves only when the system refuses to remove them, until a retry does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcut_action_fixture")

local TAG, PARENT = Fixture.TAG, Fixture.PARENT
local CANCELLED = { { false, "cancelled" } }

helpers.describe("the pause of a shortcut run (macOS)", function()
	helpers.it("concerns only the runs of its own parent", function()
		Fixture.with(function(world, log)
			helpers.assert_eq(world.listener_id, "run_apple_shortcut")
			world.pause(PARENT)
			log.assert_silent(TAG)
			world.start()
			world.pause("gestures")
			helpers.assert_eq({ world.invalidations, world.Action.busy(), log.at("info", TAG) }, { 0, true, {} })
			world.pause(PARENT)
			helpers.assert_eq({ world.invalidations, world.Action.busy(), world.outcomes }, { 1, false, CANCELLED })
			log.assert_one("info", TAG, "by the pause of its parent")
		end)
	end)

	helpers.it("before any owner exists only ends the run", function()
		Fixture.with(function(world)
			world.start({ input = "selection" })
			world.pause(PARENT)
			helpers.assert_eq({ world.invalidations, world.outcomes }, { 0, CANCELLED })
			world.selections[1].on_text("late words")
			world.selections[1].on_empty()
			helpers.assert_eq({ world.writes, world.notices, #world.discoveries }, { {}, {}, 0 })
		end)
	end)

	helpers.it("leaves the next run alone when the old library arrives", function()
		Fixture.with(function(world)
			world.start()
			world.pause(PARENT)
			world.start()
			world.list(1)
			helpers.assert_eq({ world.Action.busy(), #world.invocations, world.outcomes }, { true, 0, CANCELLED })
			world.list(2)
			helpers.assert_eq(#world.invocations, 1)
		end)
	end)

	helpers.it("leaves the next run alone when the old run ends", function()
		Fixture.with(function(world)
			world.start()
			world.list()
			world.pause(PARENT)
			world.start({ output = "type" })
			world.invocations[1].finish(true, "completed")
			helpers.assert_eq({ world.Action.busy(), world.invocations[1].admitted(), world.outcomes }, { true, false, CANCELLED })
		end)
	end)

	helpers.it("still in force when the library arrives refuses the run silently", function()
		Fixture.with(function(world, log)
			world.start()
			world.paused[PARENT] = true
			world.list()
			helpers.assert_eq({ #world.invocations, world.outcomes }, { 0, { { false, "admission_refused" } } })
			helpers.assert_eq({ world.notices, log.at("error", TAG) }, { {}, {} })
		end)
	end)
end)

helpers.describe("the pause of a parent during another step (macOS)", function()
	helpers.it("while a file is made or written keeps nothing and says nothing", function()
		for _, step in ipairs({ "on_create", "on_write" }) do
			Fixture.with(function(world, log)
				world.start({ input = "selection" })
				world[step] = function() world.pause(PARENT) end
				world.write_answer = false
				world.selections[1].on_text("words")
				helpers.assert_eq({ world.files, world.outcomes, world.notices }, { {}, CANCELLED, {} }, step)
				helpers.assert_eq({ #world.writes, #world.discoveries }, { step == "on_write" and 1 or 0, 0 }, step)
				helpers.assert_eq({ log.at("error", TAG), world.Action.busy() }, { {}, false }, step)
			end)
		end
	end)

	helpers.it("while the output file is made refuses the start", function()
		Fixture.with(function(world)
			world.on_create = function() world.pause(PARENT) end
			helpers.assert_eq(world.start({ output = "copy" }), false)
			helpers.assert_eq({ world.files, world.outcomes, world.notices }, { {}, CANCELLED, {} })
			helpers.assert_eq({ #world.discoveries, world.Action.busy() }, { 0, false })
		end)
	end)

	helpers.it("while the start is logged runs nothing", function()
		Fixture.with(function(world)
			local logger = package.loaded["core.logger.engine.logger"]
			logger.start = function() world.pause(PARENT) end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq({ #world.discoveries, world.outcomes }, { 0, CANCELLED })
		end)
	end)

	helpers.it("while a file is removed wins over the end of the run, told once", function()
		Fixture.with(function(world)
			world.start({ output = "copy" })
			world.list()
			world.on_remove = function() world.on_remove = nil; world.pause(PARENT) end
			world.finish(true, "completed")
			helpers.assert_eq({ world.outcomes, #world.removals, world.Action.busy() }, { CANCELLED, 1, false })
		end)
	end)
end)

helpers.describe("a private file that stays (macOS)", function()
	helpers.it("holds the end of the run until a retry removes it", function()
		for how, detail in pairs({ refuse = "busy", raise = "volume gone" }) do
			Fixture.with(function(world, log)
				world.start({ input = "selection", output = "copy" })
				world.selections[1].on_text("words")
				world.list()
				world.keep = function(path) return path == "/tmp/2" and how end
				world.finish(true, "completed")
				helpers.assert_eq({ world.outcomes, world.Action.busy() }, { {}, true }, how)
				log.assert_one("error", TAG, "temporary file", detail)
				helpers.assert_eq(world.start(), false, "the file is still there")
				world.keep, world.removals = nil, {}
				helpers.assert_eq(world.start(), true)
				helpers.assert_eq({ world.outcomes, world.removals, world.files }, { { { true, "completed" } }, { "/tmp/2" }, {} }, how)
			end)
		end
	end)

	helpers.it("is over when the system proves that it is gone", function()
		Fixture.with(function(world, log)
			world.start({ output = "copy" })
			world.list()
			world.keep, world.classified = function() return "refuse" end, "absent"
			world.finish(true, "completed")
			helpers.assert_eq({ world.outcomes, world.Action.busy(), log.at("error", TAG) }, { { { true, "completed" } }, false, {} })
		end)
	end)

	helpers.it("is not gone when nothing can be proved", function()
		Fixture.with(function(world, log)
			world.start({ output = "copy" })
			world.list()
			world.keep, world.classify_error = function() return "refuse" end, true
			world.finish(true, "completed")
			helpers.assert_eq({ world.outcomes, world.Action.busy() }, { {}, true })
			log.assert_one("error", TAG, "temporary file")
		end)
	end)
end)

helpers.describe("a stopped run whose private file stays (macOS)", function()
	local function keep(world) world.keep = function() return "refuse" end end

	--- Lets the file go, starts the next run and checks the only end the old one had.
	local function assert_ended(world, outcome)
		world.keep = nil
		helpers.assert_eq(world.start(), true)
		helpers.assert_eq({ world.outcomes, world.files }, { { outcome }, {} })
	end

	helpers.it("stays canceled when the tool ends well afterwards", function()
		Fixture.with(function(world)
			world.start({ output = "copy" })
			world.list()
			keep(world)
			world.pause(PARENT)
			world.finish(true, "completed")
			helpers.assert_eq({ world.outcomes, world.delivered }, { {}, {} })
			assert_ended(world, CANCELLED[1])
		end)
	end)

	helpers.it("runs nothing when it was stopped as its start was logged", function()
		Fixture.with(function(world)
			keep(world)
			local logger = package.loaded["core.logger.engine.logger"]
			logger.start = function() logger.start = function() end; world.pause(PARENT) end
			helpers.assert_eq(world.start({ output = "copy" }), false)
			helpers.assert_eq({ #world.discoveries, world.Action.busy() }, { 0, true })
			assert_ended(world, CANCELLED[1])
		end)
	end)

	helpers.it("ignores a library that arrives after its refusal", function()
		Fixture.with(function(world)
			keep(world)
			world.accepts_discovery, world.refusal = false, "busy"
			world.start({ output = "copy" })
			world.list()
			helpers.assert_eq({ #world.invocations, #world.notices }, { 0, 1 })
			world.accepts_discovery = true
			assert_ended(world, { false, "busy" })
		end)
	end)

	helpers.it("admits no other run while its second file is being made", function()
		Fixture.with(function(world)
			local successor
			world.start({ input = "selection", output = "copy" })
			world.on_create = function()
				world.on_create = nil
				world.pause(PARENT)
				successor = world.start()
			end
			world.selections[1].on_text("words")
			helpers.assert_eq(successor, false)
			helpers.assert_eq({ world.files, world.outcomes, world.Action.busy() }, { {}, CANCELLED, false })
		end)
	end)
end)
