--- tests/unit/hotstrings/ui/test_hotstring_editor_window.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Window Tests
--- DESCRIPTION:
--- How the editor window is created, reused, asked to show a hotstring, kept in
--- step with the menu's preferences and released, with each refusal and failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.editor_window_fixture")
local with_factory = Fixture.with_factory





-- ===============================
-- ===============================
-- ======= 1/ Creation ===========
-- ===============================
-- ===============================

helpers.describe("hotstring editor: creating the window", function()
	helpers.it("creates a titled window from the shared page", function()
		with_factory(function(world)
			helpers.assert_eq(world.editor.open(), true)
			local options = world.state.options[1]
			helpers.assert_eq(options.title, "editor.hotstrings.window_title")
			helpers.assert_eq(options.assets_dir, "/virtual/ui/hotstring_editor/")
			helpers.assert_eq(options.frame, { w = 10, h = 10 })
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.style_masks, 15)
			helpers.assert_eq(options.is_current(), true)
			helpers.assert_eq(world.editor.window(), world.state.views[1])
			helpers.assert_eq(world.editor.is_open(), true)
		end)
	end)

	helpers.it("adds up the window styles the system names", function()
		with_factory(function(world)
			_G.hs.webview.windowMasks.titled = 100
			_G.hs.webview.windowMasks.closable = 200
			_G.hs.webview.windowMasks.resizable = 400
			_G.hs.webview.windowMasks.miniaturizable = 800
			world.editor.open()
			helpers.assert_eq(world.state.options[1].style_masks, 1500)
		end)
	end)

	helpers.it("opens nothing without a geometry or a bridge", function()
		with_factory(function(world)
			package.loaded["core.ui.ui.builder"].get_app_geometry = function() return nil end
			local bridges = 0
			_G.hs.webview.usercontent.new = function() bridges = bridges + 1 end
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_eq(bridges, 0)
			helpers.assert_eq(#world.state.views, 0)
		end)
		for _, answer in ipairs({ function() return nil end, function() error("x") end }) do
			with_factory(function(world)
				_G.hs.webview.usercontent.new = answer
				helpers.assert_eq(world.editor.open(), false)
				helpers.assert_eq(#world.state.views, 0)
				helpers.assert_contains(world.state.errors[1], "usercontent bridge")
				helpers.assert_eq(#world.state.errors, 1)
			end)
		end
	end)

	helpers.it("releases a bridge whose callback is refused, or says it cannot", function()
		with_factory(function(world)
			local released = 0
			_G.hs.webview.usercontent.new = function()
				return { setCallback = function(_, callback)
					if callback then error("refused") end
					released = released + 1
				end }
			end
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_eq(released, 1)
			helpers.assert_contains(world.state.errors[1], "Failed to register")
			_G.hs.webview.usercontent.new = function() return {} end
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_contains(world.state.errors[#world.state.errors], "Cannot release")
			helpers.assert_eq(#world.state.views, 0)
		end)
	end)
end)

helpers.describe("hotstring editor: creating the window (2)", function()
	helpers.it("reports a window the factory does not give, and retries", function()
		with_factory(function(world)
			world.show_nil = true
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_eq(world.editor.is_open(), false)
			world.show_nil = false
			helpers.assert_eq(world.editor.open(), true)
		end)
		with_factory(function(world)
			world.state.throw_after_create = true
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_contains(world.state.errors[1], "Failed to create hotstring editor webview")
		end)
		with_factory(function(world)
			world.state.close_during_show = true
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_eq(#world.state.errors, 0, "closing it is not a failure")
		end)
	end)

	helpers.it("refuses a second opening while the first is being built", function()
		with_factory(function(world)
			local nested
			world.on_show = function()
				world.on_show = nil
				nested = world.editor.open()
			end
			helpers.assert_eq(world.editor.open(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.state.views, 1)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Reuse ==============
-- ===============================
-- ===============================

helpers.describe("hotstring editor: an open window", function()
	helpers.it("is brought forward without touching its page", function()
		with_factory(function(world)
			world.editor.open()
			helpers.assert_eq(world.editor.open("shortcut"), true)
			helpers.assert_eq(#world.state.views, 1)
			helpers.assert_eq(world.focused, { world.state.views[1] })
			helpers.assert_eq(world.raised, false, "it is not kept above other applications")
			helpers.assert_eq(world.focus_current(), true)
			helpers.assert_eq(#world.scripts, 0)
			helpers.assert_eq(world.ready().open_mode, "shortcut")
			world.editor.close()
			helpers.assert_eq(world.focus_current(), false)
		end)
	end)

	helpers.it("tells the page how it was opened, the menu by default", function()
		with_factory(function(world)
			world.editor.open(7)
			helpers.assert_eq(world.ready().open_mode, "menu")
			world.state.callbacks[1]({ body = { action = "ready", open_mode = "forged" } })
			helpers.assert_eq(world.state.encoded.open_mode, "menu")
		end)
	end)

	helpers.it("shows the import dialog in the page already open, once", function()
		with_factory(function(world)
			helpers.assert_eq(world.editor.open("import"), true)
			helpers.assert_eq(#world.scripts, 0, "a new page reads the mode it was opened with")
			helpers.assert_eq(world.ready().open_mode, "import")
			helpers.assert_eq(world.editor.open("import"), true)
			helpers.assert_contains(world.scripts[#world.scripts], "window.HotstringImportWizard.open({})")
			helpers.assert_eq(world.ready().open_mode, "menu")
			world.script_error = true
			helpers.assert_eq(world.editor.open("import"), false, "a page that fails the script did not open it")
		end)
	end)

	helpers.it("opens the palette's request in the page already open, once", function()
		with_factory(function(world)
			world.editor.open()
			local intent = { kind = "edit", trigger = "brb" }
			helpers.assert_eq(world.editor.open_with_intent(intent), true)
			helpers.assert_contains(world.scripts[1], "window.openIntent(")
			helpers.assert_eq(world.state.encoded, intent)
			helpers.assert_eq(#world.scripts, 1)
			helpers.assert_eq(world.ready().intent, nil)
		end)
	end)

	helpers.it("gives a new page the palette's request once", function()
		with_factory(function(world)
			local intent = { kind = "create", trigger = "ty", output = "thank you" }
			helpers.assert_eq(world.editor.open_with_intent(intent), true)
			helpers.assert_eq(world.ready().intent, intent)
			helpers.assert_eq(world.ready().intent, nil)
		end)
	end)

	helpers.it("refuses what is not a palette request", function()
		with_factory(function(world)
			for _, intent in ipairs({ false, "edit", {}, { kind = "drop", trigger = "a" }, { kind = "edit" },
				{ kind = "create", trigger = "a" }, { kind = "create", output = "a" } }) do
				local ok, err = pcall(world.editor.open_with_intent, intent or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "not a palette intent")
			end
			helpers.assert_eq(#world.state.views, 0)
		end)
	end)
end)

helpers.describe("hotstring editor: an open window (2)", function()
	helpers.it("follows the menu's preferences without reloading the document", function()
		with_factory(function(world)
			world.editor.set_trigger_char("§")
			helpers.assert_eq(#world.scripts, 0)
			world.editor.open()
			world.editor.set_trigger_char("!")
			helpers.assert_contains(world.scripts[1], "window.updatePreferences(")
			helpers.assert_eq(world.state.encoded,
				{ trigger_char = "!", view = "", side_form = true, auto_close = false })
			world.editor.set_trigger_char(nil)
			helpers.assert_eq(world.state.encoded.trigger_char, "★")
			world.editor.set_default_section("main")
			helpers.assert_eq(world.state.encoded.default_section, "main")
			world.editor.set_default_section(4)
			helpers.assert_eq(world.state.encoded.default_section, nil)
			world.editor.set_close_on_add(true)
			helpers.assert_eq(world.state.encoded.auto_close, true)
			world.editor.set_close_on_add("yes")
			helpers.assert_eq(world.state.encoded.auto_close, false)
			helpers.assert_eq(#world.scripts, 6)
		end)
	end)

	helpers.it("takes the stored preferences in one batch, ignoring wrong types", function()
		with_factory(function(world)
			world.editor.set_ui_prefs("nothing")
			world.editor.set_ui_prefs({ view = "text", side_form = false, auto_close = true, default_section = "s" })
			world.editor.set_ui_prefs({ view = 0, side_form = 0, auto_close = "no", default_section = 3 })
			world.editor.open()
			local sent = world.ready()
			helpers.assert_eq({ sent.view, sent.side_form, sent.auto_close, sent.default_section }, { "text", false, true, "s" })
			world.editor.set_ui_prefs({ side_form = true, auto_close = false })
			sent = world.ready()
			helpers.assert_eq({ sent.view, sent.side_form, sent.auto_close }, { "text", true, false })
			helpers.assert_eq(sent.default_section, nil)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Release ============
-- ===============================
-- ===============================

helpers.describe("hotstring editor: releasing the window", function()
	helpers.it("sends nothing to a window whose close was refused", function()
		with_factory(function(world)
			world.editor.open()
			world.state.refuse_delete = true
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_eq(world.editor.window(), nil)
			world.editor.set_trigger_char("!")
			helpers.assert_eq(#world.scripts, 0)
			helpers.assert_eq(world.editor.open(), false, "no second window beside the retained one")
			helpers.assert_eq(#world.state.views, 1)
			world.state.refuse_delete = false
			helpers.assert_eq(world.editor.open(), true)
			helpers.assert_eq(#world.state.views, 2)
		end)
	end)

	helpers.it("retains a view without delete until it has one", function()
		with_factory(function(world)
			world.editor.open()
			local view = world.state.views[1]
			local delete = view.delete
			view.delete = false
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_contains(world.state.errors[1], "no delete method")
			view.delete = delete
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq(view.deletes, 1)
		end)
	end)

	helpers.it("retains a bridge it cannot release, and opens again once it can", function()
		with_factory(function(world)
			local refuse = true
			_G.hs.webview.usercontent.new = function()
				return { setCallback = function(_, callback)
					if not callback and refuse then error("refused") end
				end }
			end
			world.editor.open()
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_eq(world.editor.is_open(), false)
			helpers.assert_eq(world.editor.open(), false)
			helpers.assert_contains(table.concat(world.state.errors, "\n"), "Failed to release")
			helpers.assert_contains(world.state.errors[#world.state.errors], "cleanup remains pending")
			helpers.assert_eq(#world.state.views, 1)
			refuse = false
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq(world.editor.open(), true)
			helpers.assert_eq(world.state.views[1].deletes, 1)
		end)
	end)

	helpers.it("refuses a second close while the first runs, and gives the keys back once", function()
		with_factory(function(world)
			world.editor.open()
			local view = world.state.views[1]
			local nested, reopened
			view.delete = function()
				nested = world.editor.close()
				reopened = world.editor.open()
			end
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq({ nested, reopened }, { false, false })
			helpers.assert_eq(world.state.recording, { "hotstring_editor=false" })
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq(#world.state.recording, 1, "no window, no focus to give back")
		end)
	end)
end)

helpers.describe("hotstring editor: releasing the window (2)", function()
	helpers.it("forgets the focus when the user closes the window", function()
		with_factory(function(world)
			world.editor.open()
			world.state.callbacks[1]({ body = { action = "window_focus", data = { focused = true } } })
			world.state.options[1].on_close()
			helpers.assert_eq(world.editor.is_editor_focused(), false)
			helpers.assert_eq(world.editor.is_open(), false)
			helpers.assert_eq(world.editor.window(), nil)
			helpers.assert_eq(world.state.views[1].deletes, 0, "the system already removed it")
		end)
	end)

	helpers.it("forgets the focus when the menu closes the window", function()
		with_factory(function(world)
			world.editor.open()
			world.state.callbacks[1]({ body = { action = "window_focus", data = { focused = true } } })
			world.editor.close()
			helpers.assert_eq(world.editor.is_editor_focused(), false)
		end)
	end)
end)
