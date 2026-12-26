--- tests/unit/ai/ui/prompt_editor/test_retired_sessions.lua

--- ==============================================================================
--- MODULE: Prompt Editor Retired Sessions
--- DESCRIPTION:
--- A bridge whose window closed owns no action of the next window, a reopening
--- made while the rebinding is announced supersedes it, and a view closed
--- during its own construction is deleted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish = Fixture.with_editor, Fixture.publish

local function accepting(saved) return function(value) saved[#saved + 1] = value; return true end end

helpers.describe("prompt editor retired sessions", function()
	helpers.it("saves nothing for the bridge of a closed window", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saved = {}
			helpers.assert_eq(editor.open(nil, accepting(saved)), true)
			local old = publish(state, hs_stub)
			local retired = state.bridges[1].callback
			Fixture.post(state, old, { action = "cancel" })
			helpers.assert_eq(editor.open(nil, accepting(saved)), true)
			local context = publish(state, hs_stub)
			retired({ body = { edit_id = context.edit_id, epoch = context.epoch,
				action = "save", name = "n", prompt = "p", batch = false } })
			helpers.assert_eq(saved, {})
			helpers.assert_eq(state.deletes, 1)
		end)
	end)

	helpers.it("yields to an opening made while the rebinding is announced", function()
		local options = {}
		with_editor(options, function(editor, state, hs_stub)
			helpers.assert_eq(editor.open(nil, accepting({})), true)
			publish(state, hs_stub)
			local inner
			options.on_log = function(level, message)
				if level == "debug" and message:find("Rebinding", 1, true) then
					options.on_log = nil
					inner = editor.open(nil, accepting({}))
				end
			end
			helpers.assert_eq(editor.open(nil, accepting({})), false)
			helpers.assert_eq(inner, true)
			helpers.assert_eq(#state.focuses, 1)
		end)
	end)

	helpers.it("deletes a refused candidate the factory never returns", function()
		local options = { no_view = true,
			before_created = function(_, spec) spec.on_close() end }
		with_editor(options, function(editor, state)
			helpers.assert_eq(editor.open(nil, accepting({})), false)
			helpers.assert_eq(state.created_answer, false)
			helpers.assert_eq(state.deletes, 1)
		end)
	end)

	helpers.it("deletes a view its construction refused but still returned", function()
		local options = { during_show = function(view, spec)
			spec.on_close()
			view.kept = true
		end }
		with_editor(options, function(editor, state)
			helpers.assert_eq(editor.open(nil, accepting({})), false)
			helpers.assert_eq(state.deletes, 1)
		end)
	end)
end)
