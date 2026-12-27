--- tests/unit/gestures/engine/actions/apple_shortcuts/test_action_output.lua

--- ==============================================================================
--- MODULE: Input and Output of a Shortcut Run (macOS)
--- DESCRIPTION:
--- The selection a shortcut receives and the text it returns, each through a
--- private file: delivered once, refused past the bound, removed at the end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcut_action_fixture")

local TAG, PARENT = Fixture.TAG, Fixture.PARENT
local TOO_LARGE = { "user_actions.command_output_too_large", 100 }

--- Runs a shortcut that writes one text output, up to its end.
local function finish_with(world, text)
	helpers.assert_eq(world.start({ output = "type" }), true)
	world.list()
	world.files[world.current_run().output_path] = text
	world.finish(true, "completed")
end

helpers.describe("the text a shortcut returns (macOS)", function()
	helpers.it("is delivered the way the binding asks, then its file is removed", function()
		Fixture.with(function(world, log)
			finish_with(world, string.rep("t", 100))
			helpers.assert_eq(world.delivered, { { string.rep("t", 100), "type", 500, "A shortcut run" } })
			helpers.assert_eq({ world.reads, world.writes, world.files, world.removals }, { { 100 }, {}, {}, { "/tmp/1" } })
			helpers.assert_eq({ world.outcomes, world.notices, log.at("error", TAG) }, { { { true, "completed" } }, {}, {} })
			helpers.assert_eq(world.classifications, 0, "a removed file is not looked for")
		end)
	end)

	helpers.it("is refused past the bound, from its size or from its bytes", function()
		for label, configure in pairs({
			size = function(world) world.attributes = { size = 101 } end,
			["no size"] = function(world) world.attributes = {} end,
			bytes = function(world) world.read_error = "too_large" end,
		}) do
			Fixture.with(function(world, log)
				configure(world)
				finish_with(world, "text")
				helpers.assert_eq({ world.delivered, world.notices }, { {}, { TOO_LARGE } }, label)
				helpers.assert_eq(#world.reads, label == "bytes" and 1 or 0, label)
				log.assert_one("error", TAG, "100 bytes")
			end)
		end
	end)

	helpers.it("may be missing or unreadable, which only the log keeps", function()
		for _, case in ipairs({ { "warn", "no text output", "path_state", "absent" },
			{ "warn", "no text output", "attributes", "directory" }, { "error", "could not be read", "read_error", "denied" } }) do
			Fixture.with(function(world, log)
				world[case[3]] = case[4]
				finish_with(world, "text")
				helpers.assert_eq({ world.delivered, world.notices }, { {}, {} }, case[4])
				log.assert_one(case[1], TAG, case[2])
				helpers.assert_eq(world.files, {})
			end)
		end
	end)

	helpers.it("stays undelivered once its parent is paused, at any step", function()
		for step, reads in pairs({ before = 0, on_stat = 0, on_read = 1 }) do
			Fixture.with(function(world, log)
				local function pause() world.paused[PARENT] = true end
				if step == "before" then
					world.start({ output = "type" })
					world.list()
					pause()
					helpers.assert_eq(world.invocations[1].admitted(), false)
					world.finish(true, "completed")
					helpers.assert_eq(world.stats, 0)
				else
					world[step] = pause
					world.read_error = "too_large"
					finish_with(world, "text")
				end
				helpers.assert_eq({ #world.delivered, #world.reads, world.notices, log.at("error", TAG) }, { 0, reads, {}, {} }, step)
			end)
		end
	end)
end)

helpers.describe("the selection a shortcut receives (macOS)", function()
	helpers.it("is written to a private file before the library is read", function()
		Fixture.with(function(world)
			helpers.assert_eq(world.start({ input = "selection", output = "copy" }), true)
			helpers.assert_eq({ #world.discoveries, world.selections[1].parent }, { 0, PARENT })
			world.selections[1].on_text("selected words")
			local run = world.current_run()
			helpers.assert_eq({ run.output_path, run.input_path, world.files["/tmp/2"] }, { "/tmp/1", "/tmp/2", "selected words" })
			world.list()
			world.finish(false, "transport_refused")
			helpers.assert_eq({ world.files, world.removals }, { {}, { "/tmp/2", "/tmp/1" } })
		end)
	end)

	helpers.it("is asked for the parent that was given, even none", function()
		Fixture.with(function(world)
			world.Action.run({ id = Fixture.ID, name = "Resize", input = "selection", output = "none" }, nil, 500)
			helpers.assert_nil(world.selections[1].parent)
			helpers.assert_eq(#world.selections, 1)
		end)
	end)

	helpers.it("may be nothing, which the user is told", function()
		Fixture.with(function(world, log)
			world.start({ input = "selection" })
			world.selections[1].on_empty()
			helpers.assert_eq({ world.notices, world.outcomes }, { { { "user_actions.no_selection" } }, { { false, "no_selection" } } })
			log.assert_one("warn", TAG, "Nothing was selected")
			helpers.assert_eq({ #world.discoveries, world.Action.busy() }, { 0, false })
			world.start({ input = "selection" })
			world.selections[1].on_empty()
			helpers.assert_eq({ #world.notices, world.Action.busy() }, { 1, true }, "an old answer does not end the next run")
			world.selections[1].on_text("old words")
			helpers.assert_eq({ world.writes, #world.discoveries }, { {}, 0 })
		end)
	end)

	helpers.it("may be impossible to ask for: the run did not start", function()
		for _, answer in ipairs({ false, 1 }) do
			Fixture.with(function(world, log)
				world.selection_answer = answer
				helpers.assert_eq(world.start({ input = "selection" }), false)
				if answer == false then
					log.assert_one("error", TAG, "selection")
					helpers.assert_eq({ world.outcomes, world.Action.busy() }, { {}, false })
				end
			end)
		end
	end)

	helpers.it("that cannot be written ends the run, and leaves no file", function()
		for label, configure in pairs({ refused = function(world) world.write_answer = false end,
			created = function(world) world.create_error = "disk full" end,
			raised = function(world) world.on_write = function() error("disk full") end end }) do
			Fixture.with(function(world, log)
				configure(world)
				world.start({ input = "selection" })
				world.selections[1].on_text("private words")
				helpers.assert_eq({ world.outcomes, world.notices }, { { { false, "input_refused" } },
					{ { "user_actions.shortcuts_unavailable" } } }, label)
				helpers.assert_eq({ world.files, #world.discoveries, world.Action.busy() }, { {}, 0, false }, label)
				log.assert_one("error", TAG, label == "refused" and "written" or "disk full")
				helpers.assert_nil(log.at("error", TAG)[1]:find("private", 1, true))
			end)
		end
	end)
end)

helpers.describe("the output file that cannot be made (macOS)", function()
	helpers.it("refuses the run before it starts", function()
		for _, raised in ipairs({ false, true }) do
			Fixture.with(function(world, log)
				if raised then world.on_create = function() error("disk full") end else world.create_error = "disk full" end
				helpers.assert_eq(world.start({ output = "copy" }), false)
				helpers.assert_eq({ world.outcomes, world.notices }, { {}, { { "user_actions.shortcuts_unavailable" } } })
				helpers.assert_eq({ #world.discoveries, world.Action.busy(), log.at("start", TAG) }, { 0, false, {} })
				log.assert_one("error", TAG, "disk full")
			end)
		end
	end)
end)
