--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_stage_refusals.lua

--- ==============================================================================
--- MODULE: Transform Stage Refusals
--- DESCRIPTION:
--- A refused admission, timer, clipboard call, key stroke or native terminal ends
--- the transform with the user's clipboard back and names the stage in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

--- Asserts a transform that ended cleanly at one stage.
local function ended(f, stage)
	helpers.assert_eq(f.restored(), true, stage)
	helpers.assert_eq(#f.live(), 0, stage)
	helpers.assert_eq(f.text.has_pending_text_action(), false, stage)
	helpers.assert_eq(f.logged("error: Text transform aborted at " .. stage .. ":"), 1,
		stage .. "\n" .. table.concat(f.logs, "\n"))
end

helpers.describe("text transform: refused admission", function()
	helpers.it("refuses an unclassified destination before any clipboard access", function()
		Fixture.run(function(f)
			f.destination.revoke()
			helpers.assert_eq(f.text.toggle_uppercase(), false)
			helpers.assert_eq(f.events, {})
			helpers.assert_eq(f.logged("warn: Text transform refused: destination is not classified."), 1)
		end)
	end)

	helpers.it("answers false for a revoked continuation or a paused parent", function()
		Fixture.run(function(f)
			helpers.assert_eq(f.text.wrap_copied_selection("(", ")"), true)
			f.complete()
			f.app_copies("x")
			f.text.pause_text_actions("gestures")
			helpers.assert_eq(f.text.toggle_uppercase("gestures"), false)
			helpers.assert_eq(f.logged("debug: Text transform ignored"), 0)
		end)
		Fixture.run(function(f)
			helpers.assert_eq(f.text.read_copied_selection(nil, function() end, nil,
				function() return false end), false)
			helpers.assert_eq(f.events, {})
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("refuses a second or sibling transform while one owns the clipboard", function()
		Fixture.run(function(f)
			helpers.assert_eq(f.text.toggle_uppercase("shortcut_bindings"), true)
			local events = #f.events
			helpers.assert_eq(f.text.toggle_uppercase("shortcut_bindings"), false)
			helpers.assert_eq(f.text.toggle_uppercase("gestures"), false)
			helpers.assert_eq(f.logged("debug: Text transform ignored — a previous one still owns the clipboard."), 2)
			helpers.assert_eq(#f.events, events)
			f.advance("restore", "ab")
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("yields to another kind of clipboard owner", function()
		Fixture.run(function(f)
			helpers.assert_eq(f.text.paste_as_plain_text("gestures"), true)
			local events = #f.events
			helpers.assert_eq(f.text.toggle_uppercase("gestures"), false)
			helpers.assert_eq(f.text.toggle_uppercase("shortcut_bindings"), false)
			helpers.assert_eq(#f.events, events)
			helpers.assert_eq(f.logged("debug: Text transform ignored"), 0)
		end)
	end)

	helpers.it("releases a transform whose snapshot is refused", function()
		Fixture.run(function(f)
			f.snapshot_raises = true
			helpers.assert_eq(f.text.toggle_uppercase(), false)
			helpers.assert_eq(f.events, {})
			helpers.assert_eq(f.logged("error: Text transform clipboard snapshot failed:"), 1)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
			f.snapshot_raises = false
			helpers.assert_eq(f.text.toggle_uppercase(), true)
		end)
	end)
end)

helpers.describe("text transform: refused admission, part 2", function()
	helpers.it("releases a transform whose failsafe timer is refused", function()
		Fixture.run(function(f)
			f.refused_delays[f.FAILSAFE] = true
			helpers.assert_eq(f.text.toggle_uppercase(), false)
			helpers.assert_eq(f.events, {})
			helpers.assert_eq(f.logged("error: Text transform failsafe timer was refused:"), 1)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
			f.refused_delays = {}
			helpers.assert_eq(f.text.toggle_uppercase(), true)
		end)
	end)
end)

--- One refusal per stage, with how the run reaches it.
local REFUSALS = {
	{ stage = "clipboard clear", arrange = function(f) f.clear_raises = true end, started = false },
	{ stage = "selection copy dispatch", arrange = function(f) f.emit_mode = "false" end, started = false },
	{ stage = "selection copy timer", arrange = function(f) f.refused_delays[f.COPY] = true end,
		run = function(f) f.complete() end },
	{ stage = "selection copy dispatch", run = function(f) f.complete("failed") end },
	{ stage = "paste timer", arrange = function(f) f.refused_delays[f.PASTE] = true end,
		run = function(f) f.advance("read", "ab") end },
	{ stage = "clipboard write", arrange = function(f) f.write_mode = "false" end,
		run = function(f) f.advance("read", "ab") end },
	{ stage = "clipboard write", arrange = function(f) f.write_mode = "raise" end,
		run = function(f) f.advance("read", "ab") end },
	{ stage = "ownership timeout", run = function(f) f.complete(); f.fire(f.FAILSAFE) end,
		detail = true },
}

helpers.describe("text transform: a refused stage gives the clipboard back", function()
	for index, case in ipairs(REFUSALS) do
		helpers.it(case.stage .. " (case " .. index .. ")", function()
			Fixture.run(function(f)
				if case.arrange then case.arrange(f) end
				helpers.assert_eq(f.text.toggle_uppercase(), case.started ~= false)
				if case.run then case.run(f) end
				ended(f, case.stage)
				if case.stage == "clipboard write" then
					helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" })
				end
				if case.detail then
					helpers.assert_eq(f.logged("pipeline did not complete"), 1)
				end
			end)
		end)
	end

	helpers.it("keeps the pasted clipboard through the grace after a failed paste", function()
		-- A native Down or a handoff may have reached the application.
		local shapes = {
			{ name = "native down", options = { down = true, handoff = "failed" } },
			{ name = "handed off", options = { handoff = "dispatched" } },
		}
		for _, shape in ipairs(shapes) do
			Fixture.run(function(f)
				f.text.toggle_uppercase()
				f.advance("read", "ab")
				f.fire(f.PASTE)
				f.complete("failed", shape.options)
				helpers.assert_eq(f.clipboard["public.utf8-plain-text"], "AB", shape.name)
				helpers.assert_eq(f.text.toggle_uppercase(), false, shape.name)
				f.fire(f.RESTORE)
				helpers.assert_eq(f.restored(), true, shape.name)
				helpers.assert_eq(f.text.has_pending_text_action(), false, shape.name)
				helpers.assert_eq(f.logged("error: Text transform aborted at reselection dispatch:"), 1)
			end)
		end
	end)

	helpers.it("restores at once after a paste that never left", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.fire(f.PASTE)
			f.complete("failed", { handoff = "failed" })
			ended(f, "reselection dispatch")
		end)
	end)

	helpers.it("ends on a refused paste or reselection stroke", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.emit_mode = "false"
			f.fire(f.PASTE)
			ended(f, "reselection dispatch")
		end)
		for _, refused in ipairs({ { "left", "left" }, { "shift+right", "right" } }) do
			Fixture.run(function(f)
				f.text.toggle_uppercase()
				f.advance("paste", "ab")
				-- A held cancellation leaves the build refusal as the only report.
				f.batch_refuses, f.cancel_mode = refused[1], "hold"
				f.fire(f.RESELECT)
				helpers.assert_eq(f.logged("error: Text transform aborted at clipboard restore dispatch:"), 1)
				helpers.assert_eq(f.logged("synthetic " .. refused[2] .. " reselection stroke was refused"), 1)
			end)
		end
	end)
end)

helpers.describe("text transform: a refused stage gives the clipboard back, part 2", function()
	helpers.it("ends when the clipboard restore timer is refused", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("paste", "ab")
			f.fire(f.RESELECT)
			f.refused_delays[f.RESTORE] = true
			f.complete()
			helpers.assert_eq(f.logged("error: Text transform aborted at clipboard restore timer:"), 1)
			f.refused_delays = {}
			f.clock = f.clock + 1
			for _ = 1, 4 do
				if f.live(f.RESTORE)[1] then f.fire(f.RESTORE) end
			end
			f.text.pause_text_actions()
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("names a stage that raises inside its timer", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("paste", "ab")
			require("shortcuts.engine.actions.text_dispatch").start = function() error("stage exploded") end
			f.fire(f.RESELECT)
			helpers.assert_eq(f.logged("error: Text transform reselection callback failed:"), 1)
			helpers.assert_eq(f.logged("error: Text transform aborted at reselection callback:"), 1)
			f.fire(f.RESTORE)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)
end)
