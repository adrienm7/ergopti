--- tests/unit/shortcuts/engine/script_control/test_pause_split_state.lua

--- ==============================================================================
--- MODULE: Script Control Split-State Recovery
--- DESCRIPTION:
--- When the remapper committed but a local surface then refused, the remapper is
--- sent back before anything is published; a failure of that return leaves the
--- transaction open and says why. A refused reopening of synthetic input pauses
--- the surfaces again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local function started(scenario)
	Desk.run(function(desk)
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end)
end

--- Leaves a resume whose local half failed, waiting for the native re-pause.
local function failed_resume(desk)
	desk.pause()
	desk.notifications = {}
	desk.fail["gestures.resume"] = "false"
	desk.resume()
end

--- Leaves a pause whose local half failed, waiting for the native resume.
local function failed_pause(desk)
	desk.fail["gestures.suspend"] = "false"
	desk.pause()
end

local DIRECTIONS = {
	{
		name = "resume", inverse = "pause", paused = true, start = failed_resume,
		cause = "Local resume activation failed; restoring native PAUSED before publication: gestures.resume",
		settled = "native re-pause settled fail-closed: fenced",
		missing = "native re-pause API is unavailable; failure remains unpublished.",
		raised = "native re-pause raised (remapper pause exploded); failure remains unpublished.",
		rejected = "native re-pause was rejected without a safety callback; failure remains unpublished.",
	},
	{
		name = "pause", inverse = "resume", paused = false, start = failed_pause,
		cause = "Local pause quiescence failed; restoring native RESUMED before publication: gestures.suspend",
		settled = "native resume rollback settled fail-closed: fenced",
		missing = "native resume API is unavailable; failure remains unpublished.",
		raised = "native resume raised (remapper resume exploded); failure remains unpublished.",
		rejected = "native resume was rejected without a safety callback; failure remains unpublished.",
	},
}

helpers.describe("script control: the remapper is sent back after a local failure", function()
	for _, direction in ipairs(DIRECTIONS) do
		helpers.it("publishes the failed " .. direction.name .. " only once the remapper is back", function()
			started(function(desk)
				direction.start(desk)
				helpers.assert_true(desk.logged("error", direction.cause))
				helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
				helpers.assert_eq(desk.logged("error", "settled state preserved"), false)
				desk.answer(true, "back")
				helpers.assert_eq(desk.sc.is_paused(), direction.paused)
				helpers.assert_true(desk.logged("error",
					"Script " .. direction.name .. " transaction failed; settled state preserved: gestures"))
				helpers.assert_eq(desk.logged("error", "fail-closed"), false)
				helpers.assert_eq(desk.shown(), "script_control." .. direction.name .. "_failed/error")
			end)
		end)

		helpers.it("adds why the remapper could not go back after a failed " .. direction.name, function()
			started(function(desk)
				direction.start(desk)
				desk.answer(false, "fenced")
				helpers.assert_true(desk.logged("error", direction.settled))
				helpers.assert_eq(desk.sc.is_paused(), direction.paused)
			end)
		end)

		helpers.it("keeps the " .. direction.name .. " open when the remapper cannot be sent back", function()
			local cases = {
				{ setup = function(desk) desk.karabiner[direction.inverse] = nil end, line = direction.missing },
				{ setup = function(desk) desk.fail["remapper." .. direction.inverse] = "throw" end,
					line = direction.raised },
				{ setup = function(desk) desk.fail["remapper." .. direction.inverse] = "false" end,
					line = direction.rejected },
			}
			for _, case in ipairs(cases) do
				started(function(desk)
					-- The preparing pause of a resume needs the whole remapper.
					if direction.name == "resume" then
						desk.pause()
						desk.fail["gestures.resume"] = "false"
						desk.sc.resume_all()
						desk.turn()
						case.setup(desk)
						desk.answer(true, "resumed")
					else
						desk.fail["gestures.suspend"] = "false"
						desk.sc.pause_all()
						desk.turn()
						case.setup(desk)
						desk.answer(true, "paused")
					end
					helpers.assert_true(desk.logged("error", case.line), case.line)
					helpers.assert_true(desk.logged("error", "gestures."), "the cause is kept")
					helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
					helpers.assert_eq(desk.sc.stop(), false, "an owned transaction cannot be dropped")
					helpers.assert_true(desk.logged("error", "Script control stop deferred while pause transaction native-"
						.. direction.name .. "-rollback remains owned."))
				end)
			end
		end)
	end
end)

helpers.describe("script control: answers while the remapper goes back", function()
	for _, direction in ipairs(DIRECTIONS) do
		helpers.it("takes the answer given before rejecting the return of a " .. direction.name, function()
			started(function(desk)
				if direction.name == "resume" then
					desk.pause()
					desk.fail["gestures.resume"] = "false"
					desk.sc.resume_all()
					desk.turn()
				else
					desk.fail["gestures.suspend"] = "false"
					desk.sc.pause_all()
					desk.turn()
				end
				local answer = desk.native[#desk.native].done
				desk.sync_callback = { ok = true }
				desk.fail["remapper." .. direction.inverse] = "false"
				answer(true, "committed")
				helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
				helpers.assert_eq(desk.logged("error", "rejected without a safety callback"), false)
			end)
		end)

		helpers.it("retries the request repeated while the " .. direction.name .. " returns", function()
			started(function(desk)
				direction.start(desk)
				local method = direction.name == "pause" and desk.sc.pause_all or desk.sc.resume_all
				method()
				helpers.assert_true(desk.logged("debug", "Queued script pause target"))
				desk.fail = {}
				desk.answer(true, "back")
				desk.turn()
				desk.answer(true, "committed")
				helpers.assert_eq(desk.sc.is_paused(), direction.name == "pause")
			end)
		end)

		helpers.it("ignores late answers while and after the " .. direction.name .. " returns", function()
			started(function(desk)
				direction.start(desk)
				local original = desk.native[#desk.native - 1].done
				local back = desk.native[#desk.native].done
				desk.clear()
				original(true, "again")
				original(false, "again")
				helpers.assert_eq(#desk.calls, 0, "the first answer cannot be replayed")
				back(true, "back")
				back(false, "again")
				helpers.assert_eq(#desk.notifications > 0 and desk.sc.is_paused(), direction.paused)
				helpers.assert_eq(desk.logged("error", "fail-closed: again"), false)
			end)
		end)
	end
end)

helpers.describe("script control: owed re-pauses", function()
	helpers.it("settles a queued pause by restoring the surfaces a failed resume left open", function()
		started(function(desk)
			desk.pause()
			desk.fail["gestures.resume"] = "false"
			desk.fail["keymap.pause"] = "false"
			desk.sc.resume_all()
			desk.turn()
			desk.answer(true, "resumed")
			desk.sc.pause_all()
			desk.fail = {}
			desk.clear()
			desk.answer(true, "re-paused")
			helpers.assert_eq(desk.count("keymap.pause"), 1, "the queued pause settles the owed re-pause")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)

	helpers.it("reports an owed re-pause that still refuses and keeps it", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail["gestures.resume"] = "false"
			desk.fail["keymap.pause"] = "false"
			desk.sc.resume_all()
			desk.forget_logs()
			desk.notifications = {}
			helpers.assert_eq(desk.sc.pause_all(), false)
			helpers.assert_eq(desk.shown(), "script_control.pause_failed/error")
			helpers.assert_true(desk.logged("error", "keymap.resume_processing retained rollback returned false"))
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_true(desk.logged("error", "retained resume rollback debt: keymap.resume_processing retained"))
		end)
	end)
end)

helpers.describe("script control: synthetic input that does not reopen", function()
	helpers.it("pauses every resumed surface again and stays paused", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.clear()
			desk.fail["input.release"] = "false"
			helpers.assert_eq(desk.sc.resume_all(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.published[#desk.published], true, "resumed is never published")
			for _, name in ipairs({ "keymap.pause", "shortcuts.pause_bindings", "gestures.suspend", "mlx.pause" }) do
				helpers.assert_eq(desk.count(name), 1, name)
			end
			helpers.assert_eq(desk.count("keymap.reset_for_pause") + desk.count("tooltip.hide"), 0)
			helpers.assert_true(desk.logged("error", "synthetic-input admission fence release was refused."))
			desk.fail = {}
			desk.clear()
			helpers.assert_eq(desk.sc.resume_all(), true)
			helpers.assert_eq(desk.count("keymap.resume"), 1)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("says which surface could not be paused again", function()
		started(function(desk)
			desk.enabled = false
			desk.sc.pause_all()
			desk.fail["input.release"] = "false"
			desk.fail["gestures.suspend"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error",
				"release was refused; local pause rollback failed: gestures.resume retained rollback returned false"))
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
		end)
	end)
end)

helpers.describe("script control: owners that register during a transaction", function()
	local function owner(desk, name)
		return {
			pause = function() desk.calls[#desk.calls + 1] = name .. ".pause"; return true end,
			resume = function() desk.calls[#desk.calls + 1] = name .. ".resume"; return true end,
		}
	end

	helpers.it("aborts a pause whose owner inventory changed under it", function()
		started(function(desk)
			desk.enabled = false
			desk.hooks["keymap.pause"] = function() desk.sc.register_pause_owner("llm_startup", owner(desk, "late")) end
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_true(desk.logged("error", "pause-owner registry changed during pause quiescence"))
			helpers.assert_eq(desk.count("keymap.resume"), 1)
		end)
	end)

	helpers.it("aborts a resume during which an owner registered", function()
		for _, at in ipairs({ "keymap.resume", "keystats.resync" }) do
			started(function(desk)
				desk.enabled = false
				desk.sc.pause_all()
				desk.hooks[at] = function()
					desk.hooks[at] = nil
					desk.sc.register_pause_owner("llm_startup", owner(desk, "late"))
				end
				helpers.assert_eq(desk.sc.resume_all(), false, at)
				helpers.assert_eq(desk.sc.is_paused(), true)
				helpers.assert_true(desk.logged("error", at == "keymap.resume"
					and "pause-owner ledger changed during resume activation"
					or "pause-owner ledger changed during optional resume finalization"), at)
				desk.clear()
				helpers.assert_eq(desk.sc.resume_all(), true)
				helpers.assert_eq(desk.count("late.resume"), 1)
			end)
		end
	end)

	helpers.it("treats the keystats refresh as optional", function()
		started(function(desk)
			desk.enabled = false
			for _, mode in ipairs({ "false", "throw" }) do
				desk.sc.pause_all()
				desk.fail = { ["keystats.resync"] = mode }
				helpers.assert_eq(desk.sc.resume_all(), true)
				helpers.assert_true(desk.logged("warn",
					"keystats.resync_context failed without blocking activation: "
						.. (mode == "false" and "false" or "keystats.resync exploded")), mode)
				desk.fail = {}
				desk.forget_logs()
			end
		end)
	end)
end)
