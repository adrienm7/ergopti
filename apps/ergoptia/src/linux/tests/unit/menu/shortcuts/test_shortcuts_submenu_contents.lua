--- tests/unit/menu/shortcuts/test_shortcuts_submenu_contents.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu Contents — Unit Tests (Linux)
--- DESCRIPTION:
--- What the user reads when the Shortcuts submenu opens: every row in its order,
--- with its counts, ticks and grayed rows, and what is left of it without a
--- shortcuts manager or without the shared menu manifest.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T, H = World.T, World.H


--- The rows of the submenu as they are drawn over the default world.
local function expected()
	return table.concat({
		T("menu.shortcuts.enable") .. "*", T("common.restore_recommended"), T("common.clear_to_system"), "-",
		H("menu.shortcuts.header_actions") .. "!", T("menu.shortcuts.user_workflows"),
		T("menu.keep_awake.title") .. " (3)", T("clipboard_history.title"),
		T("menu.caps_word.title") .. " (4)", "-",
		T("menu.shortcuts.chatgpt_url_item"), H("menu.shortcuts.header_tap_keys") .. "!",
		"Tap digit1 → " .. T("menu.shortcuts.tap_keys.unassigned"), "Tap digit2 → Action paste", "-",
		H("menu.shortcuts.header_selection") .. "!", T("shortcuts.label_wrap_text") .. "*",
		T("menu.shortcuts.wrap_symbols") .. " (2)", T("sg_actions.caps_word"), "-",
		T("menu.shortcuts.to_uppercase"), T("menu.shortcuts.to_lowercase"), T("menu.shortcuts.to_titlecase"), "-",
		T("menu.shortcuts.select_word"), T("sg_actions.select_line"), T("sg_actions.paste_plain"), "-",
		H("menu.shortcuts.header_modifier_groups") .. "!", "Group primary_ (1)", "Group meta_ (0)",
		T("menu.shortcuts.sequences.open"), "-",
		T("menu.shortcuts.key_combinations") .. " (7)*", T("menu.shortcuts.script_shortcuts") .. " (1)*",
		T("menu.shortcuts.personal") .. " (0)", T("menu.shortcuts.edit_personal_file"),
	}, "\n")
end

helpers.describe("shortcuts submenu contents (Linux)", function()
	helpers.it("draws every row in its order, with nothing to report", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.titles(w.rows), expected())
			helpers.assert_eq(table.concat(w.lines, "\n"), "", "a sound menu logs nothing")
			helpers.assert_eq(w.row.label, T("menu.shortcuts.title"))
			helpers.assert_eq(w.row.checked, true, "the parent row shows the switch")
			helpers.assert_eq(w.titles(w.find(T("menu.keep_awake.title") .. " (3)").menu), "Presets")
			for menu, category in pairs({ shortcuts_menu = "Shortcuts", script_control_group = "Shortcuts",
				personal_shortcuts_group = "Shortcuts", caps_word_auto_off_group = "Shortcuts" }) do
				helpers.assert_eq(w.categories[menu], category, menu .. " is built for its category")
			end
		end)
	end)

	helpers.it("unchecks the parent and grays the rows while the category is off", function()
		World.open(nil, function(w)
			w.manager.enabled = false
			w.build()
			helpers.assert_eq(w.row.checked, false)
			helpers.assert_eq(w.rows[1].checked, false)
			helpers.assert_eq(w.rows[1].disabled, nil, "the switch itself stays clickable")
			helpers.assert_eq(w.find(T("menu.shortcuts.chatgpt_url_item") .. " — " .. T("menu.category_off_reason")).disabled, true)
		end)
	end)

	helpers.it("says the shortcuts are unavailable when the daemon has no manager", function()
		World.open(nil, function(w)
			w.ctx.shortcuts = nil
			w.build()
			helpers.assert_eq(w.titles(w.rows), T("menu.shortcuts.unavailable") .. "!")
			helpers.assert_eq(w.row.checked, nil, "no switch, so neither on nor off")
			w.templates.linux_shortcuts_absent_rows = function() return nil end
			local built = w.menu.build(w.ctx)
			helpers.assert_eq(type(built), "table")
			helpers.assert_eq(next(built), nil, "a withdrawn notice draws nothing")
			w.templates.linux_shortcuts_absent_rows = function() return { {} } end
			w.build()
			helpers.assert_contains(w.logged("warn"), "List 'linux_shortcuts_absent_rows' produced a row with no label")
		end)
	end)
end)

helpers.describe("shortcuts submenu states (Linux)", function()
	helpers.it("draws no submenu without the shared manifest renderer", function()
		for _, renderer in ipairs({ World.BROKEN, true, "no renderer" }) do
			World.open({ modules = { ["menu.engine.manifest_menu"] = renderer } }, function(w)
				helpers.assert_nil(w.row)
				w.ctx.shortcuts = nil
				helpers.assert_nil(w.menu.build(w.ctx), "nor the absent notice")
			end)
		end
	end)

	helpers.it("draws a manifest reduced to one row", function()
		World.open({ setup = function(_, modules)
			modules["menu.engine.manifest_menu"].build = function() return { { title = "Only row" } } end
		end }, function(w)
			helpers.assert_eq(w.titles(w.rows), "Only row")
		end)
	end)

	helpers.it("shows the state each count and tick is read from", function()
		World.open({ setup = function(w, modules)
			w.chords_on, w.pairs_on = false, false
			modules["shortcuts.engine.script_chords"].set_action("quit", "quit_action")
			w.parts = { { name = "one", label = "One", checked = true }, { name = "two", label = "Two", checked = false } }
		end }, function(w)
			helpers.assert_eq(w.find(T("menu.shortcuts.key_combinations") .. " (7)").checked, false)
			helpers.assert_eq(w.find(T("menu.shortcuts.script_shortcuts") .. " (2)").checked, false)
			helpers.assert_eq(w.titles(w.find(T("menu.shortcuts.personal") .. " (1)").menu), "One*\nTwo")
			for _, getters in ipairs({ w.contexts.shortcuts_menu.state_getters, w.getters.shortcut_wrap_frame }) do
				helpers.assert_eq(getters.shortcut_count_present(), true, "a counted submenu says its count is known")
			end
			helpers.assert_eq(w.count_ctx, w.ctx, "the pairs are counted over the daemon's own context")
			w.modules["shortcuts.engine.script_chords"].get_action = function() return nil end
			helpers.assert_eq(w.contexts.shortcuts_menu.state_getters.script_control_total(), 0, "a slot without an action is not one")
		end)
	end)

	helpers.it("reads the script chords as off and absent when their engine cannot load", function()
		World.open({ modules = { ["shortcuts.engine.script_chords"] = World.BROKEN } }, function(w)
			local getters = w.contexts.shortcuts_menu.state_getters
			helpers.assert_eq(getters.script_control_enabled(), false)
			helpers.assert_eq(getters.script_control_total(), 0)
			helpers.assert_nil(w.find(T("menu.shortcuts.script_shortcuts") .. " (0)"), "no group without its engine")
			helpers.assert_contains(w.logged("error"), "Script chords unavailable")
		end)
	end)

	helpers.it("tells the user when a setting of the clipboard history was not saved", function()
		World.open(nil, function(w)
			helpers.assert_true(rawequal(w.copies.ctx, w.ctx))
			w.copies.refused()
			helpers.assert_eq(w.errors, { T("save.failed") .. "|" .. T("common.error_title") })
		end)
	end)

	helpers.it("explains the layout switch only when a bound release shortcut meets it", function()
		World.open(nil, function(w)
			local notice = T("shortcut_sequences.editor.layout_switch.both")
			helpers.assert_eq(w.met, "release pairs", "the bound pairs are what is compared")
			helpers.assert_eq(w.providers.shortcuts_menu.shortcut_sequences_notices(), {})
			helpers.assert_nil(w.find(notice))
			w.layout_switch = true
			w.build()
			helpers.assert_eq(w.find(notice).disabled, true)
			w.templates.shortcut_sequences_layout_switch_rows = function() return nil end
			w.build()
			helpers.assert_contains(w.logged("error"), "the layout switch rows are not declared")
		end)
	end)
end)
