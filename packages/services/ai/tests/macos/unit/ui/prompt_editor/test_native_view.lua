--- tests/unit/ai/ui/prompt_editor/test_native_view.lua

--- ==============================================================================
--- MODULE: Prompt Editor Native View
--- DESCRIPTION:
--- A view the native side already collected is never deleted again, a refused
--- delete keeps the window, and what its page still sends then only retries the
--- close, never a save.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish, post = Fixture.with_editor, Fixture.publish, Fixture.post

--- Opens an editor over a view that carries native userdata behaviour.
local function native(view) setmetatable(view, { __name = "hs.webview" }) end

helpers.describe("prompt editor native view", function()
	helpers.it("does not delete a view the native side already collected", function()
		with_editor({ before_created = native }, function(editor, state)
			editor.open(nil, function() end)
			setmetatable(state.views[1], nil)
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(state.deletes, 0)
			helpers.assert_eq(editor.scope_idle(), true)
		end)
	end)

	helpers.it("deletes a view that still has its native behaviour", function()
		with_editor({ before_created = native }, function(editor, state)
			editor.open(nil, function() end)
			local view = state.views[1]
			getmetatable(view).__index = { delete = function() state.deletes = state.deletes + 1 end }
			view.delete = nil
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(state.deletes, 1)
		end)
	end)

	helpers.it("closes on a delete that raised only once the view was consumed", function()
		for _, consumed in ipairs({ true, false }) do
			with_editor({ before_created = native }, function(editor, state)
				editor.open(nil, function() end)
				local view = state.views[1]
				view.delete = function(self)
					if consumed then setmetatable(self, nil) end
					error("gone", 0)
				end
				helpers.assert_eq(editor.close(), consumed)
				helpers.assert_eq(editor.scope_idle(), consumed)
			end)
		end
	end)

	helpers.it("retries the close, without saving, on what a retained page still sends", function()
		for _, action in ipairs({ "save", "cancel" }) do
			with_editor(nil, function(editor, state, hs_stub)
				local saved = 0
				editor.open(nil, function() saved = saved + 1 end)
				local context = publish(state, hs_stub)
				local view = state.views[1]
				local delete = view.delete
				view.delete = function() error("busy", 0) end
				helpers.assert_eq(editor.close(), false)
				view.delete = delete
				post(state, context, { action = action, name = "n", prompt = "p", batch = false })
				helpers.assert_eq(saved, 0, action)
				helpers.assert_eq(editor.scope_idle(), true, action)
			end)
		end
	end)

	helpers.it("saves nothing that a replaced window still sends", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saved = 0
			local function save() saved = saved + 1 end
			editor.open(nil, save)
			local replaced = state.bridges[1].callback
			editor.close()
			editor.open(nil, save)
			local context = publish(state, hs_stub)
			replaced({ body = { edit_id = context.edit_id, epoch = context.epoch, action = "save",
				name = "n", prompt = "p", batch = false } })
			helpers.assert_eq(saved, 0)
			helpers.assert_eq(editor.scope_idle(), false)
		end)
	end)
end)
