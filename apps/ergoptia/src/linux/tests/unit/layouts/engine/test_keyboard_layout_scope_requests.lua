--- tests/unit/layouts/engine/test_keyboard_layout_scope_requests.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Scope Requests (Linux)
--- DESCRIPTION:
--- The scope never starts over an unsettled rollback, never forgets a layout
--- the session still owes, and tells its caller which of those refused it. The
--- real transaction is exercised by tests/unit/settings/scope/; here each of
--- its answers, and the session's, is set by the case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")
local Stage = require("tests.support.layouts.engine.keyboard_layout_scope_stage")

local SETTLING = { false, "the layout scope request is still settling" }
local NO_COMMIT = { false, "no committed scope to revert" }

--- Applies the recommended rows and has the session load them.
--- @return table participant
local function applied(Scope, stage)
	local participant = Scope.participant()
	participant.apply("recommended", function() end)
	stage.answer(true)
	return participant
end

local function direct_requests()
	helpers.it("publishes each mode through its own dated backup", function()
		Stage.run(function(Scope, stage)
			helpers.assert_eq({ Scope.apply("recommended") }, { true })
			helpers.assert_eq({ Scope.apply("clear") }, { true })
			helpers.assert_eq(stage.calls, { "apply keyboard_layout recommended", "apply keyboard_layout clear" })
			for sequence, options in ipairs(stage.built) do
				helpers.assert_eq(options.path, "/cfg/config.toml")
				helpers.assert_true(options.backup_path:match("^/cfg/config%.toml%.layout%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-"
					.. sequence .. "%.bak$") ~= nil, options.backup_path)
			end
			helpers.assert_eq(Logged.counts(stage.logged, "start", "success", "error"), { 2, 2, 0 })
			Scope._reset_for_test()
			Scope.apply("clear")
			helpers.assert_true(stage.built[3].backup_path:match("%-1%.bak$") ~= nil, "a fresh owner counts from one")
		end)
	end)

	helpers.it("refuses an unknown mode and reports a refused publication", function()
		Stage.run(function(Scope, stage)
			helpers.assert_eq({ Scope.apply("defaults") }, { false, "invalid keyboard layout scope mode" })
			helpers.assert_eq(#stage.built, 0)
			stage.apply = { false, "the file changed" }
			helpers.assert_eq({ Scope.apply("clear") }, { false, "the file changed" })
			helpers.assert_eq(Logged.counts(stage.logged, "start", "success", "error"), { 1, 0, 1 })
		end)
	end)

	helpers.it("settles an owed rollback before a new write, or refuses the write", function()
		Stage.run(function(Scope, stage)
			Scope.apply("clear")
			stage.pending = true
			for _, unsettled in ipairs({ false, "later" }) do
				stage.retry = unsettled
				helpers.assert_eq({ Scope.apply("clear") }, { false, "keyboard layout rollback is pending" })
			end
			helpers.assert_eq(#stage.built, 1, "no second transaction over an owed one")
			stage.retry = true
			helpers.assert_eq({ Scope.apply("clear") }, { true })
			helpers.assert_eq(#stage.built, 2)
			stage.pending, stage.calls = false, {}
			Scope.apply("clear")
			helpers.assert_eq(stage.calls, { "apply keyboard_layout clear" }, "nothing owed, nothing retried")
		end)
	end)

	helpers.it("tells Quit about a pending write only", function()
		Stage.run(function(Scope, stage)
			helpers.assert_eq(stage.probe_name, "keyboard_layout_scope")
			helpers.assert_eq(stage.probe(), false, "no request yet")
			Scope.apply("clear")
			for _, case in ipairs({ { true, true }, { false, false }, { "unknown", false } }) do
				stage.pending = case[1]
				helpers.assert_eq(stage.probe(), case[2], tostring(case[1]))
			end
		end)
	end)

	helpers.it("needs its options and a settlement callback", function()
		Stage.run(function(Scope)
			for problem, call in pairs({
				["requires its options"] = function() Scope.new(nil) end,
				["needs its settlement callback"] = function() Scope.request("clear", nil) end,
			}) do
				local called, raised = pcall(call)
				helpers.assert_eq(called, false, problem)
				helpers.assert_contains(tostring(raised), problem)
			end
		end)
	end)
end

local function participant_apply()
	helpers.it("refuses to start over a write nobody settled", function()
		Stage.run(function(Scope, stage)
			Scope.apply("clear")
			stage.pending = true
			local participant = Scope.participant()
			helpers.assert_eq(participant.pending(), true)
			local answers, done = Stage.answers()
			participant.apply("clear", done)
			helpers.assert_eq(answers, { { false, "the layout scope retains an unsettled request" } })
			helpers.assert_eq(#stage.built, 1)
		end)
	end)

	helpers.it("answers for its own request once it has one", function()
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			-- The menu's next request is not this participant's debt.
			local Transaction = package.loaded["settings.engine.scope.transaction"]
			local new = Transaction.new
			Transaction.new = function(options)
				local owner = new(options)
				owner.pending = function() return true end
				return owner
			end
			Scope.apply("clear")
			helpers.assert_eq(stage.probe(), true)
			helpers.assert_eq(participant.pending(), false)
		end)
	end)

	helpers.it("hands on why nothing was committed, and can be asked again", function()
		for _, case in ipairs({ { "raise", "the disk is gone" }, { { false, "the file changed" }, "the file changed" } }) do
			Stage.run(function(Scope, stage)
				stage.apply = case[1]
				local participant = Scope.participant()
				local answers, done = Stage.answers()
				participant.apply("clear", done)
				helpers.assert_eq(answers, { { false, case[2] } })
				helpers.assert_eq(participant.pending(), false)
				helpers.assert_eq({ stage.reloads, stage.loads }, { 0, 0 })
			end)
		end
	end)

	helpers.it("loads the layout when either row moved, and only then", function()
		for _, case in ipairs({ { "digits", true, 0 }, { "native", true, 1 }, { "digits", false, 1 } }) do
			Stage.run(function(Scope, stage)
				stage.rows = { { order = "digits", edges = true }, { order = case[1], edges = case[2] } }
				local participant = Scope.participant()
				participant.apply("clear", function() end)
				helpers.assert_eq(stage.loads, case[3])
				helpers.assert_eq(participant.pending(), case[3] == 1)
			end)
		end
	end)

	helpers.it("puts the rows back when the layout manager refuses the load", function()
		for _, case in ipairs({ { { true }, 2 }, { { false, "the file changed" }, 1 } }) do
			Stage.run(function(Scope, stage)
				stage.dispatched, stage.revert = false, case[1]
				local answers, done = Stage.answers()
				Scope.participant().apply("clear", done)
				helpers.assert_eq(answers, { { false,
					"the session did not load the layout: the layout manager refused the request" } })
				helpers.assert_eq(stage.calls[2], "revert")
				helpers.assert_eq(#stage.logged.error, 1)
				helpers.assert_contains(stage.logged.error[1], case[2] == 2 and "true" or "the file changed")
				helpers.assert_eq(stage.reloads, case[2], "the emulation follows the rows only when they moved back")
			end)
		end
	end)
end

local function participant_revert()
	helpers.it("refuses a rollback while the session answers, or without a commit", function()
		Stage.run(function(Scope, stage)
			local participant = Scope.participant()
			local answers, done = Stage.answers()
			participant.revert(done)
			helpers.assert_eq(answers[1], NO_COMMIT)
			participant.apply("clear", function() end)
			participant.revert(done)
			participant.retry_restore(done)
			helpers.assert_eq({ answers[2], answers[3] }, { SETTLING, SETTLING })
			helpers.assert_eq(stage.calls, { "apply keyboard_layout clear" })
		end)
	end)

	helpers.it("brings the session back once, and waits for it", function()
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			local answers, done = Stage.answers()
			participant.revert(done)
			helpers.assert_eq(answers, {})
			helpers.assert_eq(participant.pending(), true)
			participant.revert(done)
			helpers.assert_eq(answers, { SETTLING })
			stage.answer(true)
			helpers.assert_eq(answers[2], { true })
			participant.revert(done)
			helpers.assert_eq(answers[3], { true })
			helpers.assert_eq(stage.loads, 2, "one load for the commit, one for its rollback")
		end)
	end)

	helpers.it("owes the session the old layout when the rows could not be put back", function()
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			local answers, done = Stage.answers()
			stage.revert = { false, "the file changed" }
			participant.revert(done)
			helpers.assert_eq(answers, { { false, "the file changed" } })
			helpers.assert_eq({ stage.reloads, stage.loads }, { 1, 1 }, "the rows stand, so does the keyboard")
			helpers.assert_eq(participant.pending(), true)
			helpers.assert_eq(participant.release(), false)
			stage.revert = { true }
			participant.revert(done)
			helpers.assert_eq({ answers[2], stage.loads }, { { true }, 1 }, "the retry owns the owed load")
		end)
	end)
end

local function participant_release()
	helpers.it("forgets a settled commit, and nothing before it settled", function()
		Stage.run(function(Scope, stage)
			helpers.assert_nil(Scope.participant().release(), "nothing to forget")
			local participant = applied(Scope, stage)
			for _, unsettled in ipairs({ true, "unknown" }) do
				stage.pending = unsettled
				helpers.assert_eq(participant.release(), false)
			end
			helpers.assert_eq(#stage.calls, 1)
			stage.pending = false
			helpers.assert_nil(participant.release())
			helpers.assert_eq(stage.calls[2], "release")
			local answers, done = Stage.answers()
			participant.revert(done)
			helpers.assert_eq(answers, { NO_COMMIT })
		end)
	end)

	helpers.it("carries no moved rows over to a request that committed nothing", function()
		local endings = {
			fresh = function() end,
			release = function(participant) participant.release() end,
			retry = function(participant) participant.retry_restore(function() end) end,
			reload = function(participant, stage)
				participant.revert(function() end)
				stage.answer(false, "not_loaded")
				participant.retry_restore(function() end)
				stage.answer(true)
			end,
		}
		for name, ending in pairs(endings) do
			Stage.run(function(Scope, stage)
				local participant = name == "fresh" and Scope.participant() or applied(Scope, stage)
				ending(participant, stage)
				local loads = stage.loads
				stage.apply = { false, "the file changed" }
				participant.apply("clear", function() end)
				participant.revert(function() end)
				helpers.assert_eq(stage.loads, loads, name)
				helpers.assert_eq(participant.pending(), false, name)
			end)
		end
	end)
end

local function participant_retry()
	helpers.it("retries a pending rollback of the rows before anything else", function()
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			local answers, done = Stage.answers()
			local STILL_PENDING = { false, "the layout rows rollback is still pending" }
			stage.pending = true
			for _, refused in ipairs({ false, "later" }) do
				stage.retry = refused
				participant.retry_restore(done)
			end
			helpers.assert_eq(answers, { STILL_PENDING, STILL_PENDING })
			stage.retry = true
			participant.retry_restore(done)
			helpers.assert_eq(answers[3], { true })
			participant.revert(done)
			helpers.assert_eq(answers[4], NO_COMMIT, "a settled retry forgets the commit")
		end)
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			stage.retry = false
			local answers, done = Stage.answers()
			participant.retry_restore(done)
			helpers.assert_eq(answers, { { true } }, "nothing pending, nothing refused")
			helpers.assert_eq(#stage.calls, 1)
		end)
	end)

	helpers.it("keeps the owed layout until the session loads it", function()
		Stage.run(function(Scope, stage)
			local participant = applied(Scope, stage)
			participant.revert(function() end)
			stage.answer(false, "not_loaded")
			local answers, done = Stage.answers()
			participant.retry_restore(done)
			helpers.assert_eq(answers, {})
			participant.retry_restore(done)
			helpers.assert_eq(answers, { SETTLING })
			stage.answer(false, "stale_keymap")
			helpers.assert_eq(answers[2], { false, "stale_keymap" })
			helpers.assert_eq(participant.pending(), true)
			participant.revert(done)
			helpers.assert_eq(answers[3], { true }, "the commit is still known")
			participant.retry_restore(done)
			stage.answer(true)
			helpers.assert_eq(answers[4], { true })
			participant.revert(done)
			helpers.assert_eq(answers[5], NO_COMMIT)
		end)
	end)

	helpers.it("warns that the rows are stored where no session can load them", function()
		Stage.run(function(Scope, stage)
			package.loaded["layouts.engine.emulation.number_row_live"].available = function() return false, "session_unsupported" end
			local answers, done = Stage.answers()
			Scope.request("clear", done)
			helpers.assert_eq(answers, { { true, "session_unsupported" } })
			helpers.assert_eq({ #stage.logged.warn, stage.loads }, { 1, 0 })
		end)
	end)

	helpers.it("releases a menu request that succeeded, and only that one", function()
		for _, loaded in ipairs({ true, false }) do
			Stage.run(function(Scope, stage)
				local answers, done = Stage.answers()
				Scope.request("clear", done)
				stage.answer(loaded, "stale_keymap")
				helpers.assert_eq(answers, { loaded and { true }
					or { false, "the session did not load the layout: stale_keymap" } })
				helpers.assert_eq(stage.calls[2], loaded and "release" or "revert")
				helpers.assert_eq(#stage.calls, 2)
			end)
		end
	end)
end

helpers.describe("keyboard layout scope: direct requests", direct_requests)
helpers.describe("keyboard layout scope: participant apply", participant_apply)
helpers.describe("keyboard layout scope: participant revert", participant_revert)
helpers.describe("keyboard layout scope: participant release and retry", participant_release)
helpers.describe("keyboard layout scope: participant retry", participant_retry)
