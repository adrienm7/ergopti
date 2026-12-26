--- tests/unit/menu/ui/shortcuts/test_missing_lifecycle_refusal.lua

--- ==============================================================================
--- MODULE: Regression — a missing lifecycle never runs the opposite one
--- DESCRIPTION:
--- `enabled and owner.enable or owner.disable` picks the disabling method when
--- the enabling one is missing: asked to switch on, the Shortcuts switch and a
--- shortcut row switched off, then published the choice as committed.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds the real Shortcuts submenu around a partial lifecycle owner.
--- @param shortcuts table Lifecycle owner lacking its enabling method.
--- @param master boolean Shortcuts master switch.
--- @param body function Receives the wrap row, the switch command, state and counters.
local function with_menu(shortcuts, master, body)
	helpers.with_fresh_modules({
		"shortcuts.ui.menu.shortcuts", "core.timing.engine.deferred_work", "core.fs.engine.dir",
		"core.ui.engine.dialog_util", "shortcuts.engine", "menu.ui.builder.utils",
		"menu.engine.manifest_menu", "shortcuts.ui.menu.utils", "layouts.ui.menu.keyboard_slots",
		"menu.engine.manifest_reader", "core.i18n.engine.i18n", "shortcuts.engine.actions.text",
	}, function()
		package.loaded["shortcuts.engine.actions.text"] = {
			WRAP_GROUPS = {},
			build_active_wrap_pairs = function() return {} end,
		}
		package.loaded["core.timing.engine.deferred_work"] = { after = function() return true end }
		package.loaded["core.fs.engine.dir"] = { entries = function() return {} end }
		package.loaded["core.ui.engine.dialog_util"] = {}
		package.loaded["shortcuts.engine"] = {
			DEFAULT_STATE = { chatgpt_url = "https://example.test", shortcuts = true },
		}
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key == "menu.shortcuts.wrap_symbols" and "Wrapping symbols" or key end,
			decorate_section = function(value) return value end,
			section = function(value) return value end,
		}
		package.loaded["menu.ui.builder.utils"] = {}
		local renderer = require("menu.engine.manifest_menu")
		local commands, rows
		package.loaded["menu.engine.manifest_menu"] = {
			group_receiver = renderer.group_receiver,
			template_rows = renderer.template_rows,
			build = function(_, _, _, _, ctx, lists)
				commands = ctx.commands
				rows = { lists.wrap_symbols_menu()[1] }
				return rows
			end,
		}
		package.loaded["shortcuts.ui.menu.utils"] = {}
		package.loaded["layouts.ui.menu.keyboard_slots"] = { provide_rows = function() return {} end }
		package.loaded["menu.engine.manifest_reader"] = { default_for = function() return "star" end }

		local state = { shortcuts = master, chatgpt_url = "https://example.test",
			wrap_symbol_states = {}, custom_wrap_symbols = {} }
		local counters = { saves = 0, notifications = 0 }
		require("shortcuts.ui.menu.shortcuts").build({
			shortcuts = shortcuts, state = state, paused = false,
			applyTriggerChar = function(value) return value end,
			save_prefs = function() counters.saves = counters.saves + 1; return true end,
			notify_feature = function() counters.notifications = counters.notifications + 1 end,
			updateMenu = function() end,
			commands = {}, state_getters = {},
		})
		body(rows[1], commands.shortcuts_toggle, state, counters)
	end)
end

helpers.describe("menu_shortcuts: a missing lifecycle is refused (missing-method-opposite-action)", function()
	helpers.it("never pauses the bindings when asked to resume them without resume_bindings", function()
		local pauses = 0
		with_menu({ pause_bindings = function() pauses = pauses + 1; return true end }, false,
			function(_, toggle, state, counters)
				helpers.assert_eq(toggle(), false, "switching on without resume_bindings is refused")
				helpers.assert_eq(pauses, 1, "only the rollback to the previous off posture pauses")
				helpers.assert_eq(state.shortcuts, false)
				helpers.assert_eq(counters.saves, 0)
				helpers.assert_eq(counters.notifications, 0)
			end)
	end)

	helpers.it("never disables a shortcut when asked to enable it without enable", function()
		local disables = 0
		with_menu({
			list_shortcuts = function()
				return { { id = "wrap_text_if_selected", label = "wrap", enabled = false } }
			end,
			is_enabled = function() return false end,
			disable = function() disables = disables + 1; return true end,
		}, true, function(row, _, _, counters)
			helpers.assert_eq((row.fn or row.action)(), false, "switching on without enable is refused")
			helpers.assert_eq(disables, 1, "only the rollback to the previous off posture disables")
			helpers.assert_eq(counters.saves, 0)
			helpers.assert_eq(counters.notifications, 0)
		end)
	end)
end)

return true
