--- tests/unit/ai/ui/prompt_editor/test_stale_sessions.lua

--- ==============================================================================
--- MODULE: Prompt Editor Stale Sessions
--- DESCRIPTION:
--- A closed editor keeps nothing of its caller alive and hears nothing of its
--- old page, and a context is never pushed to a window closed or not yet built.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish, post, messages = Fixture.with_editor, Fixture.publish, Fixture.post, Fixture.messages

--- Opens an editor over a callback only the editor holds, watched weakly.
--- @param editor table Module under test.
--- @param watched table Weak-valued table receiving the callback.
local function open_watched(editor, watched)
	local owner = {}
	local function on_save() return owner end
	watched[1] = on_save
	assert(editor.open(nil, on_save))
end

helpers.describe("prompt editor closed session", function()
	helpers.it("releases the save callback of the closed window", function()
		with_editor(nil, function(editor)
			local watched = setmetatable({}, { __mode = "v" })
			open_watched(editor, watched)
			helpers.assert_eq(editor.close(), true)
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(watched[1])
		end)
	end)

	helpers.it("reports nothing for a message of the closed window's page", function()
		with_editor(nil, function(editor, state, hs_stub)
			assert(editor.open(nil, function() end))
			local context = publish(state, hs_stub)
			local retired = state.bridges[1].callback
			post(state, context, { action = "cancel" })
			retired({ body = { action = "bogus" } })
			helpers.assert_eq(messages(state, "warn"), {})
		end)
	end)
end)

helpers.describe("prompt editor push refusals", function()
	for _, refused in ipairs({ false, true }) do
		helpers.it("fails a rebind closed while announced, delete refused=" .. tostring(refused), function()
			local options = {}
			with_editor(options, function(editor, state, hs_stub)
				assert(editor.open({ id = "A" }, function() end))
				publish(state, hs_stub)
				if refused then
					state.views[1].delete = function() error("delete refused") end
				end
				options.on_log = function(level, message)
					if level == "debug" and message:find("Rebinding", 1, true) then
						options.on_log = nil
						editor.close()
					end
				end
				helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
				helpers.assert_eq(#state.views[1].scripts, 1)
				helpers.assert_eq(#state.focuses, 0)
			end)
		end)
	end

	helpers.it("waits for the view when navigation finishes before it is handed over", function()
		local options = { before_created = function(_, spec) spec.on_navigation("didFinishNavigation") end }
		with_editor(options, function(editor, state)
			helpers.assert_eq(editor.open(nil, function() end), true)
			helpers.assert_eq(#state.views[1].scripts, 0)
			helpers.assert_eq(messages(state, "error"), {})
		end)
	end)
end)
