--- _shared/tests/lua/hotstrings/language_menu_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Language Menu Rows Contract
--- DESCRIPTION:
--- Builds `hotstrings.engine.language_menu`'s rows from given settings with
--- recording ports and checks the rows, their ticks and the value each click
--- writes, and `language_conflicts.fired_entry`, which names the last
--- correction. The Windows rows (menu/ui/builder/language_rows.ahk) are held to
--- the same cases by tests/unit/menu/builder/test_language_rows.ahk. Both Lua
--- drivers register it.
--- ==============================================================================

local M = {}

--- Registers the cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Conflicts = require("hotstrings.engine.language_conflicts")
	local Menu = require("hotstrings.engine.language_menu")
	local default_for = require("menu.engine.manifest_reader").default_for

	-- The label-value template answers with its key, which composes as « label: value ».
	local function t(key) return key == "common.label_value" and key or "<" .. key .. ">" end
	local function name(code) return "N:" .. code end
	local function label(code) return "L:" .. code end
	local function settings(hotstrings) return Conflicts.resolve({ hotstrings = hotstrings }, default_for) end
	local function find(rows, wanted)
		for _, row in ipairs(rows) do
			if row.label == wanted then return row end
		end
		error("No row labelled " .. wanted)
	end

	local function typed(state, app, writes)
		return Menu.typed_languages_rows({
			t = t, settings = state, platform = "linux", label = label, name = name, app = app, app_name = app,
			set_languages = function(list) writes[#writes + 1] = { "global", list } return true end,
			set_app_languages = function(list) writes[#writes + 1] = { "app", list } return true end,
		})
	end

	helpers.describe("hotstring language menu rows (shared)", function()
		helpers.it("(language-rows-global) each language row ticks and writes its own code", function()
			local writes = {}
			local rows = typed(settings({ typed_languages = { "en" } }), nil, writes)
			helpers.assert_eq(#rows, 1, "one submenu row")
			local items = rows[1].items
			helpers.assert_eq(#items, #Conflicts.LANGUAGES, "a row per language, and no application part before one is known")
			helpers.assert_eq(find(items, "L:en").checked, true)
			helpers.assert_eq(find(items, "L:de").checked, false)
			find(items, "L:de").action()
			find(items, "L:it").action()
			find(items, "L:en").action()
			helpers.assert_eq(table.concat(writes[1][2], ","), "de,en", "each row writes its own language")
			helpers.assert_eq(table.concat(writes[2][2], ","), "en,it")
			helpers.assert_eq(table.concat(writes[3][2], ","), "", "a ticked language is switched off")
			helpers.assert_true(rows[1].label:find("N:en", 1, true) ~= nil, "the title shows the languages")
			local none = typed(settings({}), nil, {})
			helpers.assert_true(none[1].label:find("<menu.hotstrings.typed_languages_none>", 1, true) ~= nil,
				"no language: « aucune autre langue »")
		end)

		helpers.it("(language-rows-application) the application's own list", function()
			local writes = {}
			local state = settings({ typed_languages = { "en" }, typed_languages_apps = { code = { "de" } } })
			local items = typed(state, "Code", writes)[1].items
			local app_items = items[#items].items
			helpers.assert_eq(app_items[1].checked, false, "« like the other applications » is not ticked")
			helpers.assert_eq(find(app_items, "L:de").checked, true)
			helpers.assert_eq(find(app_items, "L:en").checked, false, "the global list does not tick here")
			find(app_items, "L:es").action()
			app_items[1].action()
			helpers.assert_eq(table.concat(writes[1][2], ","), "de,es")
			helpers.assert_eq(writes[2][2], nil, "following the global list again")
			local follow = typed(settings({ typed_languages = { "en" } }), "gedit", writes)[1].items
			local follow_items = follow[#follow].items
			helpers.assert_eq(follow_items[1].checked, true, "an application without a list follows the others")
			find(follow_items, "L:de").action()
			helpers.assert_eq(table.concat(writes[3][2], ","), "de,en", "its first list starts from the global one")
		end)

		helpers.it("(language-rows-disabled) the last correction and the entries to turn back on", function()
			local writes = {}
			local state = settings({ disabled_entries = { "french_autocorrection/accents/diner",
				"french_magickey/rolls/diner", "french_autocorrection/accents/cote" } })
			local function set(key, disabled) writes[#writes + 1] = { key, disabled } return true end
			local rows = Menu.disabled_entries_rows({ t = t, settings = state, set_disabled = set,
				last = { key = "french_autocorrection/accents/bete", trigger = "bete" } })
			helpers.assert_eq(rows[1].label, "<menu.hotstrings.disable_last_entry>")
			rows[1].action()
			helpers.assert_eq(writes[1][1], "french_autocorrection/accents/bete")
			helpers.assert_eq(writes[1][2], true)
			helpers.assert_eq(rows[2].label, "<menu.hotstrings.disabled_entries> (3)")
			local labels = Menu.disabled_labels(state.disabled)
			helpers.assert_eq(labels["french_autocorrection/accents/cote"], "cote")
			helpers.assert_eq(labels["french_autocorrection/accents/diner"], "diner (french_autocorrection/accents)",
				"two entries with one trigger are told apart")
			rows[2].items[3].action()
			helpers.assert_eq(writes[2][1], "french_magickey/rolls/diner", "each row turns its own entry back on")
			helpers.assert_eq(writes[2][2], false)
			local again = Menu.disabled_entries_rows({ t = t, settings = state, set_disabled = set,
				last = { key = "french_autocorrection/accents/cote", trigger = "cote" } })
			helpers.assert_eq(#again, 1, "an entry already off is not offered again")
			helpers.assert_eq(type(again[1].items), "table", "only the list remains")
			local empty = Menu.disabled_entries_rows({ t = t, settings = settings({}), set_disabled = set })
			helpers.assert_eq(#empty, 0, "nothing fired and nothing off: no row at all")
		end)

		helpers.it("(language-rows-window) the settings window's list turns each entry back on by its key", function()
			local function t2(key) return key == "menu.hotstrings.disabled_entry_enable" and "again {1}" or "<" .. key .. ">" end
			local view = Menu.disabled_entries_view(t2, settings({ disabled_entries = {
				"french_magickey/rolls/diner", "french_autocorrection/accents/diner", "french_autocorrection/accents/cote" } }))
			helpers.assert_eq(view.title, "<menu.hotstrings.disabled_entries>")
			helpers.assert_eq(view.none, "<menu.hotstrings.disabled_entries_none>")
			helpers.assert_eq(#view.entries, 3)
			helpers.assert_eq(view.entries[1].key, "french_autocorrection/accents/cote", "sorted as the list is")
			helpers.assert_eq(view.entries[1].label, "again cote")
			helpers.assert_eq(view.entries[2].label, "again diner (french_autocorrection/accents)",
				"two entries with one trigger are told apart")
			helpers.assert_eq(#Menu.disabled_entries_view(t2, settings({})).entries, 0)
		end)

		helpers.it("(language-rows-fired-entry) only a bundled entry is offered", function()
			local entry = Conflicts.fired_entry("french_autocorrection", "accents", "bete")
			helpers.assert_eq(entry.key, "french_autocorrection/accents/bete")
			helpers.assert_eq(entry.trigger, "bete")
			helpers.assert_eq(Conflicts.fired_entry("ext:demo", "phrases", "x"), nil, "an extension pack is not")
			helpers.assert_eq(Conflicts.fired_entry("french_autocorrection", nil, "x"), nil, "no section, no entry")
			helpers.assert_eq(Conflicts.fired_entry("french_autocorrection", "accents", ""), nil)
		end)
	end)
end

return M
