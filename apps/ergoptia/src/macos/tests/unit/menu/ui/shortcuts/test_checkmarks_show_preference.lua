--- tests/unit/menu/ui/shortcuts/test_checkmarks_show_preference.lua

--- ==============================================================================
--- MODULE: Shortcut Row Checkmarks Show The Preference
--- DESCRIPTION:
--- Each named-shortcut row read its checkmark from the live native binding, so
--- while the Shortcuts layer was off or paused every row showed unchecked and
--- nothing told the user which shortcuts would come back. The rows are drawn
--- here from the real Bindings registry behind a real pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcut_bindings_fixture")

-- The wrap tap is the named built-in left since Cmd+★ → Cmd+S left (2026-11-21).
local DISABLED_ID = "wrap_text_if_selected"

--- Builds the real Shortcuts submenu around the given registry and returns
--- the named wrap row, the only one the stubbed renderer hands back.
--- @param bindings table Real Bindings module.
--- @param state_shortcuts boolean Shortcuts master switch.
--- @param paused boolean|nil Whether the script is paused.
--- @return table rows Menu rows.
local function build_cmd_rows(bindings, state_shortcuts, paused)
	return helpers.with_fresh_modules({
		"shortcuts.ui.menu.shortcuts", "core.timing.engine.deferred_work", "core.fs.engine.dir",
		"core.ui.engine.dialog_util", "shortcuts.engine", "menu.ui.builder.utils",
		"menu.engine.manifest_menu", "shortcuts.ui.menu.utils", "layouts.ui.menu.keyboard_slots",
		"menu.engine.manifest_reader", "core.i18n.engine.i18n",
	}, function()
		local text = package.loaded["shortcuts.engine.actions.text"]
		text.WRAP_GROUPS = {}
		text.build_active_wrap_pairs = function() return {} end
		package.loaded["core.timing.engine.deferred_work"] = { after = function() return true end }
		package.loaded["core.fs.engine.dir"] = { entries = function() return {} end }
		package.loaded["core.ui.engine.dialog_util"] = {}
		package.loaded["shortcuts.engine"] = {
			DEFAULT_STATE = { chatgpt_url = "https://example.test", shortcuts = true },
		}
		-- « Symboles encadrants (n) »: the count policy refuses a title that is
		-- still its key, so the wrap row's caption is translated here.
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key == "menu.shortcuts.wrap_symbols" and "Wrapping symbols" or key end,
			decorate_section = function(value) return value end,
			section = function(value) return value end,
		}
		package.loaded["menu.ui.builder.utils"] = {}
		local native_renderer = require("menu.engine.manifest_menu")
		assert(type(native_renderer.template_rows) == "function")
		package.loaded["menu.engine.manifest_menu"] = {
			group_receiver = native_renderer.group_receiver,
			template_rows = native_renderer.template_rows,
			build = function(_, _, _, _, _, lists) return { lists.wrap_symbols_menu()[1] } end,
		}
		package.loaded["shortcuts.ui.menu.utils"] = {}
		package.loaded["layouts.ui.menu.keyboard_slots"] = {
			provide_rows = function(_, _, fixed_by_prefix) return fixed_by_prefix.primary_ end,
		}
		package.loaded["menu.engine.manifest_reader"] = { default_for = function() return "star" end }

		local item = require("shortcuts.ui.menu.shortcuts").build({
			shortcuts = bindings,
			state = {
				shortcuts = state_shortcuts,
				chatgpt_url = "https://example.test",
				wrap_symbol_states = {},
				custom_wrap_symbols = {},
			},
			paused = paused == true,
			applyTriggerChar = function(value) return value end,
			save_prefs = function() return true end,
			notify_feature = function() end,
			updateMenu = function() end,
			commands = {},
			state_getters = {},
		})
		return item.submenu
	end)
end

--- Asserts the checkmark of the named wrap shortcut.
--- @param bindings table Real Bindings module.
--- @param rows table Rendered rows.
--- @param context string Diagnostic context.
local function assert_checkmarks(bindings, rows, context)
	local compared = 0
	for _, entry in ipairs(bindings.list_shortcuts()) do
		if entry.id == DISABLED_ID then
			compared = compared + 1
			local row = rows[compared]
			helpers.assert_true(type(row) == "table", context .. ": a row is drawn for " .. entry.id)
			helpers.assert_eq(row.checked == true, entry.id ~= DISABLED_ID,
				context .. ": row checkmark for " .. entry.id)
		end
	end
	helpers.assert_true(compared == 1, "the wrap row must be rendered, or nothing was compared")
	helpers.assert_eq(#rows, compared, context .. ": one row for the named shortcut")
end





-- ======================================================
-- ======================================================
-- ======= 1/ Checkmarks Survive A Released Layer =======
-- ======================================================
-- ======================================================

helpers.describe("menu_shortcuts: row checkmarks show the preference (shortcut-preference-vs-binding)", function()
	helpers.it("keeps the checkmarks while the Shortcuts layer is off", function()
		Fixture.with_recommended_bindings(function(bindings)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.disable(DISABLED_ID), true)
			assert_checkmarks(bindings, build_cmd_rows(bindings, true), "running")
			helpers.assert_eq(bindings.pause(), true)
			assert_checkmarks(bindings, build_cmd_rows(bindings, false), "layer off")
		end)
	end)

	-- A pause stops typing, not configuration (EDD-1): behind the pause fence a
	-- row records its preference and binds nothing until resume.
	helpers.it("switches a shortcut row while paused without binding it (edd1-paused-writes)", function()
		Fixture.with_recommended_bindings(function(bindings)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(bindings.disable(DISABLED_ID), true)
			helpers.assert_eq(bindings.pause(), true)
			local rows = build_cmd_rows(bindings, true, true)
			local target
			for _, row in ipairs(rows) do if row.checked ~= true then target = row end end
			helpers.assert_true(type(target) == "table" and target.disabled ~= true)
			helpers.assert_eq((target.fn or target.action)(), true, "the row commits while paused")
			for _, entry in ipairs(bindings.list_shortcuts()) do
				if entry.id == DISABLED_ID then helpers.assert_eq(entry.enabled, true) end
			end
			helpers.assert_eq(bindings.is_started(), false, "nothing binds behind the pause fence")
		end)
	end)
end)

return true
