--- tests/unit/gestures/engine/actions/apple_shortcuts/test_action_runs.lua

--- ==============================================================================
--- MODULE: One Run of the Shortcut Action (macOS)
--- DESCRIPTION:
--- The listing of the editor, then a run from its binding to its end: what the
--- owner receives, what the user is told and what the text output becomes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcut_action_fixture")

local TAG, PARENT = Fixture.TAG, Fixture.PARENT
local OTHER = "22222222-2222-2222-2222-222222222222"

helpers.describe("the library listed for the editor (macOS)", function()
	helpers.it("pairs each identifier with the name of its choice", function()
		Fixture.with(function(world)
			world.rows = { { id = Fixture.ID, name = "Resize" }, { id = OTHER, name = "Translate" }, { id = "x", name = "cut" } }
			local answer
			helpers.assert_eq(world.Action.list(function(...) answer = { ... } end), true)
			world.discoveries[1]({ choices = { { key = "a", label = "Resize" }, { key = "b", label = "Translate" } } })
			helpers.assert_eq(answer, { { { id = Fixture.ID, name = "Resize" }, { id = OTHER, name = "Translate" } } })
		end)
	end)

	helpers.it("says why there is none", function()
		Fixture.with(function(world)
			local rows, reason
			local function finish(...) rows, reason = ... end
			world.Action.list(finish)
			world.discoveries[1](nil, "query_refused")
			helpers.assert_nil(rows)
			helpers.assert_eq(reason, "query_refused")
			world.rows = {}
			world.discoveries[1]({ choices = { { key = "a", label = "Resize" } } })
			helpers.assert_nil(rows)
			helpers.assert_eq(reason, "invalid_reply")
			world.accepts_discovery, world.refusal = false, "busy"
			helpers.assert_eq({ world.Action.list(finish) }, { false, "busy" })
		end)
	end)

	helpers.it("has one owner over the command line, asked for again when it could not be made", function()
		Fixture.with(function(world)
			world.owner_error = "ports_unavailable"
			helpers.assert_eq({ world.Action.list(function() end) }, { false, "ports_unavailable" })
			world.owner_error = nil
			world.Action.list(function() end)
			world.Action.list(function() end)
			helpers.assert_eq(world.created, { "command line", "command line" })
			world.Action._set_ports({ "tests" })
			world.Action.list(function() end)
			helpers.assert_eq(world.created[3], { "tests" })
		end)
	end)

	helpers.it("blames the caller that gives no callback", function()
		Fixture.with(function(world)
			local ok, message = pcall(function() world.Action.list(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:find("test_action_runs.lua:%d+: .*finish must be a function") ~= nil, message)
		end)
	end)
end)

helpers.describe("a run of a stored shortcut (macOS)", function()
	helpers.it("invokes the choice that holds its identifier, within the run's bounds", function()
		Fixture.with(function(world, log)
			world.rows = { { id = OTHER, name = "Translate" }, { id = Fixture.ID, name = "Resize" } }
			helpers.assert_eq(world.Action.busy(), false)
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(world.Action.busy(), true)
			world.list()
			local invocation = world.invocations[1]
			helpers.assert_eq({ invocation.key, invocation.consumer, invocation.admitted() }, { "key 2", "run_apple_shortcut", true })
			local run = world.current_run()
			helpers.assert_eq({ run.timeout_sec, run.max_bytes, run.input_path, run.output_path }, { 60, 100 })
			log.assert_one("start", TAG)
			world.finish(true, "completed")
			log.assert_one("success", TAG, "completed")
			helpers.assert_eq(world.outcomes, { { true, "completed" } })
			helpers.assert_eq({ world.Action.busy(), invocation.admitted(), world.stats }, { false, false, 0 })
			helpers.assert_eq({ world.notices, log.at("warn", TAG), log.at("error", TAG) }, { {}, {}, {} })
		end)
	end)

	helpers.it("refuses another one while it lasts", function()
		Fixture.with(function(world, log)
			world.start()
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq({ #world.discoveries, world.notices, #world.outcomes }, { 1, { { "user_actions.shortcut_busy" } }, 0 })
			log.assert_one("warn", TAG, "in flight")
		end)
	end)

	helpers.it("names an end the owner left without a category", function()
		for success, category in pairs({ [true] = "completed", [false] = "refused" }) do
			Fixture.with(function(world)
				world.start()
				world.list()
				world.finish(success, nil)
				helpers.assert_eq(world.outcomes, { { success, category } })
			end)
		end
	end)

	helpers.it("reports an observer that raises, and is over all the same", function()
		Fixture.with(function(world, log)
			local fields = { id = Fixture.ID, name = "Resize", input = "none", output = "none" }
			world.Action.run(fields, PARENT, 500, function() error("observer gone") end)
			world.list()
			world.finish(true)
			log.assert_one("error", TAG, "observer", "observer gone")
			helpers.assert_eq(world.Action.run(fields, PARENT, 500), true, "a run needs no observer")
			world.list()
			world.finish(true)
			helpers.assert_eq(world.Action.busy(), false)
		end)
	end)

	helpers.it("belongs to the gestures when its parent has no name", function()
		for _, parent in ipairs({ "", 5, false }) do
			Fixture.with(function(world)
				world.Action.run({ id = Fixture.ID, name = "Resize", input = "none", output = "none" }, parent, 500)
				world.pause(PARENT)
				helpers.assert_eq(world.Action.busy(), true)
				world.pause("gestures")
				helpers.assert_eq(world.Action.busy(), false)
			end)
		end
	end)
end)

helpers.describe("a run that is refused (macOS)", function()
	--- Ends one run with a category and checks what the user and the log are told.
	local function assert_told(category, notice, level, word, run_state)
		Fixture.with(function(world, log)
			world.start()
			world.list()
			for key, value in pairs(run_state or {}) do world.current_run()[key] = value end
			world.finish(false, category)
			helpers.assert_eq(world.notices, { notice }, category)
			log.assert_one(level, TAG, word)
			helpers.assert_eq(world.outcomes, { { false, category } })
		end)
	end

	helpers.it("tells the user the reason that names the shortcut", function()
		assert_told("missing", { "user_actions.shortcut_missing", "Resize" }, "warn", "missing")
		assert_told("renamed", { "user_actions.shortcut_renamed", "Resize" }, "warn", "renamed")
		assert_told("stale_discovery", { "user_actions.shortcut_renamed", "Resize" }, "warn", "stale_discovery")
		assert_told("transport_refused", { "user_actions.shortcuts_unavailable" }, "error", "transport_refused")
	end)

	helpers.it("tells the user what the tool ended with", function()
		assert_told("execution_refused", { "user_actions.shortcut_failed_detail", "Resize", "Error: no image" }, "error", "4",
			{ code = 4, stderr = "Error: no image\nmore" })
		assert_told("execution_refused", { "user_actions.shortcut_failed", "Resize" }, "error", "4", { code = 4, stderr = "" })
		assert_told("execution_refused", { "user_actions.shortcut_timeout", "Resize", "60" }, "error", "60 seconds",
			{ timed_out = true })
		assert_told("execution_refused", { "user_actions.command_output_too_large", 100 }, "error", "100 bytes",
			{ overflow = true })
	end)

	helpers.it("tells the user nothing when it was no longer admitted", function()
		assert_told("admission_refused", nil, "info", "no longer admitted")
	end)
end)

helpers.describe("a run that never reaches the tool (macOS)", function()
	helpers.it("tells the user before it runs what the library no longer holds", function()
		for category, rows in pairs({ missing = { { id = OTHER, name = "Resize" } }, renamed = { { id = Fixture.ID, name = "Size" } } }) do
			Fixture.with(function(world)
				world.rows = rows
				world.start()
				world.list()
				helpers.assert_eq({ #world.invocations, world.outcomes }, { 0, { { false, category } } })
				helpers.assert_eq(world.notices, { { "user_actions.shortcut_" .. category, "Resize" } })
			end)
		end
	end)

	helpers.it("cannot run a shortcut listed after the owner's choices", function()
		Fixture.with(function(world, log)
			world.start()
			world.discoveries[1]({ choices = {} })
			helpers.assert_eq({ #world.invocations, world.outcomes }, { 0, { { false, "catalogue_limit" } } })
			helpers.assert_eq(world.notices, { { "user_actions.shortcuts_unavailable" } })
			log.assert_one("error", TAG, "catalogue_limit")
		end)
	end)

	helpers.it("keeps the reason of the owner that cannot be made, or refuses", function()
		Fixture.with(function(world)
			world.owner_error = "ports_unavailable"
			helpers.assert_eq(world.start(), true)
			world.owner_error, world.accepts_discovery, world.refusal = nil, false, "cleanup_pending"
			world.start()
			world.accepts_discovery, world.accepts_invocation, world.refusal = true, false, "admission_refused"
			world.start()
			world.list()
			world.accepts_invocation = true
			world.start()
			world.discoveries[#world.discoveries](nil, "query_refused")
			helpers.assert_eq(world.outcomes, { { false, "ports_unavailable" }, { false, "cleanup_pending" },
				{ false, "admission_refused" }, { false, "query_refused" } })
			helpers.assert_eq(#world.notices, 3)
			helpers.assert_eq(world.Action.busy(), false)
		end)
	end)

	helpers.it("tells the user once, however many times the owner answers", function()
		Fixture.with(function(world)
			world.start()
			world.discoveries[1](nil, "query_refused")
			world.discoveries[1](nil, "query_refused")
			world.accepts_discovery, world.refusal = false, "busy"
			world.start()
			world.discoveries[2](nil, "query_refused")
			world.on_discover = function(finish) finish(nil, "query_refused") end
			world.start()
			world.on_discover, world.accepts_discovery = nil, true
			world.start()
			world.list()
			world.finish(false, "native_refused")
			world.finish(false, "native_refused")
			world.accepts_invocation = false
			world.start()
			world.list()
			world.finish(false, "native_refused")
			world.on_invoke = function(finish) finish(false, "native_refused") end
			world.start()
			world.list()
			helpers.assert_eq({ #world.outcomes, #world.notices }, { 6, 6 })
		end)
	end)

	helpers.it("runs a library listed twice only once", function()
		Fixture.with(function(world)
			world.start()
			world.list()
			world.list()
			helpers.assert_eq(#world.invocations, 1)
		end)
	end)
end)
