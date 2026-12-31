--- tests/unit/hotstrings/ui/test_hotstring_editor_callbacks.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Callback Tests
--- DESCRIPTION:
--- Messages and native callbacks that arrive out of turn, the release of the
--- page bridge, and a page that fails the scripts it is sent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.editor_window_fixture")
local with_factory = Fixture.with_factory
local watched_bridge = Fixture.watched_bridge





-- ===============================
-- ===============================
-- ======= 1/ Out Of Turn ========
-- ===============================
-- ===============================

helpers.describe("hotstring editor: messages and native callbacks out of turn", function()
	helpers.it("releases the bridge once, on a failed build and on a user close", function()
		with_factory(function(world)
			watched_bridge(world)
			world.show_nil = true
			world.editor.open()
			helpers.assert_eq(world.releases, 1)
			world.show_nil = false
			world.editor.open()
			helpers.assert_eq(world.state.options[1].on_webview_created(world.state.views[1]), true)
			world.state.options[1].on_close()
			helpers.assert_eq(world.releases, 2)
			world.editor.close()
			helpers.assert_eq(world.releases, 2)
			helpers.assert_eq(world.state.recording[#world.state.recording], "hotstring_editor=false")
		end)
	end)

	helpers.it("keeps a bridge that lost its release method", function()
		with_factory(function(world)
			watched_bridge(world)
			world.editor.open()
			world.bridge.setCallback = nil
			helpers.assert_eq(world.editor.close(), false)
		end)
	end)

	helpers.it("refuses a close made while the bridge is being released", function()
		with_factory(function(world)
			watched_bridge(world)
			world.editor.open()
			local nested
			world.on_release = function()
				world.on_release = nil
				nested = world.editor.close()
			end
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq({ nested, world.releases }, { false, 1 })
		end)
	end)

	helpers.it("ignores messages while building, malformed ones and a closed window's", function()
		with_factory(function(world)
			local closed
			world.on_show = function()
				world.on_show = nil
				world.state.callbacks[1]({ body = { action = "window_focus", data = { focused = true } } })
				closed = world.editor.close()
			end
			helpers.assert_eq(world.editor.open(), false, "a canceled window is not shown")
			helpers.assert_eq(closed, false)
			helpers.assert_eq(world.editor.is_editor_focused(), false)
			world.editor.open()
			local bridge = world.state.callbacks[#world.state.callbacks]
			bridge(nil)
			bridge({ body = "ready" })
			helpers.assert_eq(#world.scripts, 0)
		end)
	end)

	helpers.it("ignores the late close of a window it already replaced", function()
		with_factory(function(world)
			world.editor.open()
			world.editor.close()
			world.editor.open()
			world.state.options[1].on_close()
			helpers.assert_eq(world.editor.is_open(), true)
			helpers.assert_eq(world.state.views[2].deletes, 0)
		end)
	end)
end)

helpers.describe("hotstring editor: messages and native callbacks out of turn (2)", function()
	helpers.it("keeps a window whose delete reports the close and then fails", function()
		with_factory(function(world)
			world.editor.open()
			local view = world.state.views[1]
			view.delete = function()
				world.state.options[1].on_close()
				error("refused")
			end
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_eq(world.editor.open(), false, "the window is still there")
			helpers.assert_eq(#world.state.views, 1)
			world.state.options[1].on_close()
			helpers.assert_eq(world.editor.open(), true, "the user closed it since")
		end)
	end)

	helpers.it("says only once per try that a window has no delete method", function()
		with_factory(function(world)
			world.editor.open()
			world.state.views[1].delete = false
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_eq(#world.state.errors, 1)
		end)
	end)

	helpers.it("reports the closed window's late callbacks once", function()
		with_factory(function(world)
			local debugged = 0
			package.loaded["core.logger.engine.logger"].debug = function() debugged = debugged + 1 end
			world.editor.open()
			local bridge = world.state.callbacks[1]
			world.editor.close()
			bridge({ body = { action = "ready" } })
			bridge({ body = { action = "ready" } })
			helpers.assert_eq(debugged, 1)
		end)
	end)

	helpers.it("sends no late answer to a window whose close was refused", function()
		with_factory(function(world)
			local done
			package.loaded["metrics.adapters.transfer_host"] = { service = function()
				return { backup = { now = function(callback) done = callback end } }
			end }
			world.editor.open()
			world.state.callbacks[1]({ body = { action = "metrics.backup_now" } })
			world.state.refuse_delete = true
			world.editor.close()
			done({ ok = true })
			package.loaded["metrics.adapters.transfer_host"] = nil
			helpers.assert_eq(#world.scripts, 0)
		end)
	end)

	helpers.it("reports each failed page script once and says the dialog did not open", function()
		local cases = {
			{ kind = "encoding failed", arrange = function(world) world.state.encode_mode = "nil" end },
			{ kind = "encoding failed", arrange = function(world) world.state.encode_mode = "throw" end },
			{ kind = "submission raised", arrange = function(world)
				world.state.views[1].evaluateJavaScript = function() error("private") end end },
			{ kind = "submission refused", arrange = function(world)
				world.state.views[1].evaluateJavaScript = function() return nil end end },
			{ kind = "execution failed", arrange = function(world) world.script_error = true end },
		}
		for _, case in ipairs(cases) do
			with_factory(function(world)
				world.editor.open()
				case.arrange(world)
				helpers.assert_eq(world.editor.open("import"), false, case.kind)
				helpers.assert_eq(world.editor.open("import"), false, case.kind)
				helpers.assert_eq(#world.state.errors, 1)
				helpers.assert_contains(world.state.errors[1], case.kind)
			end)
		end
	end)
end)

helpers.describe("hotstring editor: messages and native callbacks out of turn (3)", function()
	helpers.it("does not say the import dialog opened when the window closed on its way to the front", function()
		with_factory(function(world)
			world.editor.open()
			local builder = package.loaded["core.ui.ui.builder"]
			local focus = builder.force_focus
			builder.force_focus = function() world.editor.close() end
			local opened = world.editor.open("import")
			builder.force_focus = focus
			helpers.assert_eq(world.editor.is_open(), false)
			helpers.assert_eq(opened, false)
			helpers.assert_eq(#world.scripts, 0, "no script reaches the closed window")
		end)
	end)

	helpers.it("names the caller of a request that is not one", function()
		with_factory(function(world)
			local ok, err = pcall(function() world.editor.open_with_intent(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "test_hotstring_editor_callbacks")
		end)
	end)
end)
