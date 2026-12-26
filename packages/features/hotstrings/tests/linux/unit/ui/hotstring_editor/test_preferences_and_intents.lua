--- tests/unit/hotstrings/ui/hotstring_editor/test_preferences_and_intents.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Preferences And Open Requests (Linux)
--- DESCRIPTION:
--- The preferences the page and the tray share, the open mode and the palette
--- intent the next opening shows, and the import dialog.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

helpers.describe("hotstring editor preferences", function()
	helpers.it("answers the declared defaults for unset or mistyped values", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.bridge_name, "hsEditor")
			helpers.assert_eq(w.bridge.get_pref("compact_view"), false)
			helpers.assert_eq(w.bridge.get_pref("auto_close"), false)
			helpers.assert_eq(w.bridge.get_pref("default_section"), "")
			w.stored["hotstring_editor.compact_view"] = "false"
			helpers.assert_eq(w.bridge.get_pref("compact_view"), false, "a text is not a switch")
			w.stored["hotstring_editor.compact_view"] = true
			helpers.assert_eq(w.bridge.get_pref("compact_view"), true)
		end)
	end)

	helpers.it("refuses a preference it does not declare and says which", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.get_pref("bogus"), nil)
			helpers.assert_true(w.logged("error bridge.hsEditor get_pref(): 'bogus' is not an editor preference."))
			w.stored["hotstring_editor.bogus"] = "x"
			helpers.assert_eq(w.bridge.get_pref("bogus"), nil)
			helpers.assert_eq(w.bridge.set_pref("bogus", "y"), false)
			helpers.assert_true(w.logged("error bridge.hsEditor set_pref(): 'bogus' is not an editor preference."))
			helpers.assert_eq(w.stored["hotstring_editor.bogus"], "x", "nothing is written")
		end)
	end)

	helpers.it("stores a typed value and refuses another type or a failing store", function()
		World.with(function(w)
			helpers.assert_eq(w.bridge.set_pref("auto_close", "true"), false)
			helpers.assert_true(w.logged("'auto_close' expects a boolean, got string."))
			helpers.assert_eq(w.stored["hotstring_editor.auto_close"], nil)
			helpers.assert_eq(w.bridge.set_pref("default_section", "s"), true)
			helpers.assert_eq(w.stored["hotstring_editor.default_section"], "s")
			helpers.assert_true(w.logged("debug bridge.hsEditor Editor preference default_section: s."))
			w.refuse_storage = true
			helpers.assert_eq(w.bridge.set_pref("auto_close", true), false)
			helpers.assert_true(w.logged("error bridge.hsEditor Editor preference 'auto_close' could not be persisted."))
		end)
	end)

	helpers.it("saves only declared preferences sent by the page", function()
		World.with(function(w)
			helpers.assert_eq(w.send("save_pref", { key = "compact_view", value = true }), { saved = true })
			helpers.assert_eq(w.stored["hotstring_editor.compact_view"], true)
			helpers.assert_eq(w.send("save_pref", { key = "compact_view", value = 1 }), { saved = false })
			helpers.assert_eq(w.send("save_pref", { key = "evil", value = true }), { saved = false })
			helpers.assert_true(w.logged("warn bridge.hsEditor Refusing unknown editor preference 'evil'."))
			helpers.assert_eq(w.stored["hotstring_editor.evil"], nil)
		end)
	end)
end)

helpers.describe("hotstring editor open mode and intent", function()
	local function mode_after(w)
		helpers.assert_true(w.ready())
		return w.payload().open_mode
	end

	helpers.it("shows the pending mode once, then the menu's", function()
		World.with(function(w)
			for _, mode in ipairs({ "shortcut", "import", "menu" }) do
				w.bridge.set_pending_mode("shortcut")
				w.bridge.set_pending_mode(mode)
				helpers.assert_true(w.logged("debug bridge.hsEditor Editor open mode: " .. mode .. "."))
				helpers.assert_eq(mode_after(w), mode)
				helpers.assert_eq(mode_after(w), "menu")
			end
		end)
	end)

	helpers.it("keeps the mode when asked for one that does not exist", function()
		World.with(function(w)
			w.bridge.set_pending_mode("import")
			w.bridge.set_pending_mode("bogus")
			helpers.assert_true(w.logged("error bridge.hsEditor set_pending_mode(): 'bogus' is not an open mode."))
			helpers.assert_eq(mode_after(w), "import")
		end)
	end)

	helpers.it("hands a copy of the palette intent to one opening", function()
		World.with(function(w)
			local intent = { kind = "create", trigger = "t", output = "o", source = "selection", too_long = true }
			w.bridge.set_pending_intent(intent)
			helpers.assert_true(w.logged("debug bridge.hsEditor Editor open intent: create."))
			intent.trigger = "changed"
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().intent,
				{ kind = "create", trigger = "t", output = "o", source = "selection", too_long = true })
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().intent, nil)
			w.bridge.set_pending_intent({ kind = "edit", trigger = "e" })
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().intent, { kind = "edit", trigger = "e" })
		end)
	end)

	helpers.it("raises in the caller on anything that is not a palette intent", function()
		World.with(function(w)
			local refused = { "create", { kind = "drop", trigger = "" }, { kind = "edit", trigger = 1 },
				{ kind = "create", trigger = "t" }, { kind = "create", trigger = "t", output = 3 } }
			for index, intent in ipairs(refused) do
				local ok, problem = pcall(function() w.bridge.set_pending_intent(intent) end)
				helpers.assert_eq(ok, false, "intent " .. index)
				helpers.assert_true(problem:find("set_pending_intent(): not a palette intent", 1, true) ~= nil, problem)
				helpers.assert_true(problem:find("test_preferences_and_intents", 1, true) ~= nil,
					"the error names the caller: " .. problem)
			end
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().intent, nil)
		end)
	end)
end)

helpers.describe("hotstring editor import dialog", function()
	local function manager(eval, shown)
		local seen = {}
		return { eval_js = eval, show = function(app) seen[#seen + 1] = app; return shown end }, seen
	end

	helpers.it("opens the dialog in an editor already open", function()
		World.with(function(w)
			local evaluated
			local open, shown = manager(function(app, code) evaluated = { app, code }; return true end, "answer")
			helpers.assert_eq(w.bridge.open_import(open), "answer")
			helpers.assert_eq(shown, { "hotstring_editor" })
			helpers.assert_eq(evaluated, { "hotstring_editor", "HotstringImportWizard.open()" })
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().open_mode, "menu")
		end)
	end)

	helpers.it("opens a new editor on the dialog, or forgets it when refused", function()
		World.with(function(w)
			local absent, shown = manager(nil, true)
			helpers.assert_eq(w.bridge.open_import(absent), true)
			helpers.assert_eq(shown, { "hotstring_editor" })
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().open_mode, "import")
			local closed = manager(function() return 1 end, true)
			helpers.assert_eq(w.bridge.open_import(closed), true)
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().open_mode, "import", "only true means the page took it")
			local refused = manager(function() return false end, false)
			helpers.assert_eq(w.bridge.open_import(refused), false)
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().open_mode, "menu")
		end)
	end)
end)
