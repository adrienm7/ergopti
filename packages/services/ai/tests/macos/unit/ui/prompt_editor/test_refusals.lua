--- tests/unit/ai/ui/prompt_editor/test_refusals.lua

--- ==============================================================================
--- MODULE: Prompt Editor Refusals
--- DESCRIPTION:
--- What a save with a missing field, a rebind whose push fails, a bridge that
--- cannot be bound and a message from a replaced window each leave behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish, post, messages = Fixture.with_editor, Fixture.publish, Fixture.post, Fixture.messages

--- Opens an editor whose saves are recorded.
--- @return table saved Profiles handed to on_save.
local function opened(editor, state, hs_stub)
	local saved = {}
	helpers.assert_eq(editor.open(nil, function(profile) saved[#saved + 1] = profile end), true)
	return saved, publish(state, hs_stub)
end

helpers.describe("prompt editor save refusals", function()
	helpers.it("saves nothing while a name, a prompt or the batch choice is missing", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saved, context = opened(editor, state, hs_stub)
			for _, fields in ipairs({
				{ name = "", prompt = "p", batch = true },
				{ name = "   ", prompt = "p", batch = true },
				{ name = 7, prompt = "p", batch = true },
				{ name = "n", prompt = "", batch = true },
				{ name = "n", prompt = "  ", batch = true },
				{ name = "n", prompt = 7, batch = true },
				{ name = "n", prompt = "p" },
				{ name = "n", prompt = "p", batch = "yes" },
			}) do
				fields.action = "save"
				post(state, context, fields)
			end
			helpers.assert_eq(saved, {})
			helpers.assert_eq(#messages(state, "warn"), 8)
			helpers.assert_eq(editor.scope_idle(), false)
		end)
	end)

	helpers.it("says nothing for a page that reports ready, and warns for an unknown action", function()
		with_editor(nil, function(editor, state, hs_stub)
			local _, context = opened(editor, state, hs_stub)
			post(state, context, { action = "ready" })
			helpers.assert_eq(messages(state, "warn"), {})
			post(state, context, { action = "explode" })
			helpers.assert_eq(messages(state, "warn"), { "Ignoring unknown prompt editor action 'explode'." })
			helpers.assert_eq(editor.scope_idle(), false)
		end)
	end)

	helpers.it("keeps the window of a profile opened while the previous one was saving", function()
		with_editor(nil, function(editor, state, hs_stub)
			helpers.assert_eq(editor.open(nil, function() editor.open({ id = "B" }, function() end) end), true)
			local context = publish(state, hs_stub)
			post(state, context, { action = "save", name = "n", prompt = "p", batch = false })
			helpers.assert_eq(state.deletes, 0, "the second profile stays open")
			helpers.assert_eq(editor.scope_idle(), false)
		end)
	end)

	helpers.it("ignores a replaced window's bridge even for the new target", function()
		with_editor(nil, function(editor, state, hs_stub)
			opened(editor, state, hs_stub)
			local replaced = state.bridges[1].callback
			helpers.assert_eq(editor.close(), true)
			local _, context = opened(editor, state, hs_stub)
			replaced({ body = { edit_id = context.edit_id, epoch = context.epoch, action = "cancel" } })
			helpers.assert_eq(state.deletes, 1, "only the first window was deleted")
			helpers.assert_eq(editor.scope_idle(), false)
		end)
	end)
end)

helpers.describe("prompt editor push and bridge refusals", function()
	helpers.it("refuses a rebind whose push raises or is not accepted", function()
		for _, answer in ipairs({ function() error("gone", 0) end, function() return "other" end }) do
			local options = {}
			with_editor(options, function(editor, state, hs_stub)
				opened(editor, state, hs_stub)
				options.eval = answer
				helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
				helpers.assert_eq(#state.focuses, 0, "a page that did not take the profile is not raised")
				helpers.assert_eq(#messages(state, "error"), 1)
			end)
		end
	end)

	helpers.it("owns nothing after a bridge that cannot be bound", function()
		for _, bind in ipairs({ function() error("no", 0) end, function() return "other" end }) do
			local released = 0
			local bridge = { setCallback = function(self, fn)
				if fn == nil then released = released + 1; return self end
				return bind()
			end }
			with_editor({ usercontent = function() return bridge end }, function(editor, state)
				helpers.assert_eq(editor.open(nil, function() end), false)
				helpers.assert_eq(released, 1)
				helpers.assert_eq(#state.views, 0)
				helpers.assert_eq(editor.scope_idle(), true)
				helpers.assert_eq(messages(state, "error"), { "Prompt editor bridge binding failed." })
			end)
		end
	end)

	helpers.it("serves the page from the root when the shared folder cannot be resolved", function()
		with_editor({ no_shared = true }, function(editor, state)
			editor.open(nil, function() end)
			helpers.assert_eq(state.views[1].options.assets_dir, "/")
		end)
	end)
end)
