--- hotstrings/tests/macos/unit/ui/menu/test_editor_session_edges.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Session Edges
--- DESCRIPTION:
--- What the editor asks of the page and of the user at its edges: a failure it
--- must report, a message or a reply that arrives during or after its session,
--- and what it shows before anyone opened it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Window = require("tests.support.hotstrings.editor_window_fixture")

local EMPTY = { sections_order = {}, sections = {} }

local function send(w, action, data, index)
	w.state.callbacks[index or #w.state.callbacks]({ body = { action = action, data = data } })
end

--- Records every notification the editor posts.
local function notices()
	local posted = {}
	package.loaded["core.ui.engine.notifications"].notify = function(...) posted[#posted + 1] = { ... } end
	return posted
end

--- Loads the editor again, after a test changed a boundary it reads at load.
local function reload(source)
	package.loaded["hotstrings.ui.hotstring_editor"] = nil
	local editor = require("hotstrings.ui.hotstring_editor")
	editor.init(source or "/virtual/source.toml", { reload_toml = function() return true end }, nil, nil, nil)
	return editor
end

helpers.describe("hotstring editor session: page requests", function()
	helpers.it("names the page functions and the bridge it speaks through", function()
		Window.with_factory(function(w)
			local names = {}
			local new = _G.hs.webview.usercontent.new
			_G.hs.webview.usercontent.new = function(name)
				names[#names + 1] = name
				return new(name)
			end
			helpers.assert_true(w.editor.open())
			w.ready()
			w.editor.set_default_section("x")
			helpers.assert_eq(names, { "hsEditor" })
			helpers.assert_eq(w.scripts, { "if(window.initData) window.initData({})",
				"if(window.updatePreferences) window.updatePreferences({})" })
		end)
	end)

	helpers.it("opens the palette's request in menu mode", function()
		Window.with_factory(function(w)
			helpers.assert_true(w.editor.open_with_intent({ kind = "edit", trigger = "a" }))
			helpers.assert_eq(w.ready().open_mode, "menu")
		end)
	end)

	helpers.it("answers the import row false when the page goes away while encoding", function()
		Window.with_factory(function(w)
			helpers.assert_true(w.editor.open())
			w.state.on_encode = function()
				w.state.on_encode = nil
				w.editor.close()
			end
			helpers.assert_eq(w.editor.open("import"), false)
		end)
	end)

	helpers.it("stays silent when a backup finishes after the editor closed", function()
		Window.with_factory(function(w)
			local finish
			package.loaded["metrics.adapters.transfer_host"] = { service = function()
				return { backup = { now = function(callback) finish = callback end } }
			end }
			helpers.assert_true(w.editor.open())
			send(w, "metrics.backup_now")
			helpers.assert_true(w.editor.close())
			w.state.encode_mode = "throw"
			finish({ ok = true })
			helpers.assert_eq(w.state.errors, {})
		end)
	end)

	helpers.it("ignores what the page sends while it is still being built", function()
		Window.with_factory(function(w)
			w.on_show = function() send(w, "save", EMPTY) end
			helpers.assert_true(w.editor.open())
			helpers.assert_eq(w.state.writes, 0)
		end)
	end)

	helpers.it("withdraws the session at once when the window closes while being built", function()
		Window.with_factory(function(w)
			local current
			w.on_show = function(options)
				options.on_close()
				current = options.is_current()
			end
			helpers.assert_eq(w.editor.open(), false)
			helpers.assert_eq(current, false)
		end)
	end)
end)

helpers.describe("hotstring editor session: reports", function()
	helpers.it("tells the user an unreadable source cannot be saved", function()
		Window.with_factory(function(w)
			local posted = notices()
			package.loaded["core.fs.adapters.file_system"].read_with_status = function() return nil, "denied" end
			local editor = reload()
			helpers.assert_eq(#w.state.errors, 1, "the unreadable source is logged")
			helpers.assert_true(editor.open())
			send(w, "save", EMPTY)
			helpers.assert_eq(posted, { { "editor.hotstrings.save_error", "editor.hotstrings.err_write", "error" } })
		end)
	end)

	helpers.it("logs a source that does not parse", function()
		Window.with_factory(function(w)
			package.loaded["core.text.engine.toml.reader"].parse = function() return nil, false end
			helpers.assert_true(w.editor.open())
			w.ready()
			helpers.assert_true(table.concat(w.state.errors, "\n"):find("parse failed", 1, true) ~= nil)
		end)
	end)

	helpers.it("warns of a draft store that could not be written", function()
		Window.with_factory(function(w)
			local posted = notices()
			package.loaded["core.fs.adapters.file_system"].write = function() return false end
			helpers.assert_true(w.editor.open())
			send(w, "store_write", { content = '{"drafts":[]}' })
			helpers.assert_eq(posted[#posted], { "editor.hotstrings.save_error", nil, "error" })
		end)
	end)

	helpers.it("logs a close the window refused", function()
		Window.with_factory(function(w)
			helpers.assert_true(w.editor.open())
			w.state.refuse_delete = true
			helpers.assert_eq(w.editor.close(), false)
			helpers.assert_true(w.state.errors[1]:find("did not commit", 1, true) ~= nil)
		end)
	end)

	helpers.it("writes nothing for a session that closed while the document was built", function()
		Window.with_factory(function(w)
			helpers.assert_true(w.editor.open())
			local i18n = package.loaded["core.i18n.engine.i18n"]
			i18n.get = function(key)
				i18n.get = function(other) return other end
				w.editor.close()
				return key
			end
			send(w, "save", EMPTY)
			helpers.assert_eq(w.state.writes, 0)
		end)
	end)
end)

helpers.describe("hotstring editor session: before and outside a window", function()
	helpers.it("records no trigger field focus before any window", function()
		Window.with_factory(function(w)
			helpers.assert_eq(w.editor.is_editor_focused(), false)
		end)
	end)

	helpers.it("points the page at no folder when the shared tree is unknown", function()
		Window.with_factory(function(w)
			package.loaded["core.fs.engine.paths"].shared = function() return nil end
			local editor = reload()
			helpers.assert_true(editor.open())
			helpers.assert_eq(w.state.options[#w.state.options].assets_dir, "/")
		end)
	end)

	helpers.it("ignores preferences that are not a table", function()
		Window.with_factory(function(w)
			w.editor.set_ui_prefs({ compact_view = true })
			w.editor.set_ui_prefs(nil)
			w.editor.set_ui_prefs("compact")
			helpers.assert_true(w.editor.open())
			helpers.assert_eq(w.ready().compact_view, true)
		end)
	end)
end)

helpers.describe("hotstring editor session: window size", function()
	helpers.it("sizes the window from the editor's own manifest entry", function()
		Window.with_factory(function(w)
			package.loaded["core.ui.ui.builder"].get_app_geometry = function(id)
				return id == "hotstring_editor" and { width = 30, height = 20 } or nil
			end
			helpers.assert_true(w.editor.open())
			helpers.assert_eq(w.state.options[1].frame, { w = 30, h = 20 })
		end)
	end)
end)
