--- tests/unit/menu/ui/shortcuts/test_missing_lifecycle_refusal.lua

--- ==============================================================================
--- MODULE: Regression — a missing lifecycle never runs the opposite one
--- DESCRIPTION:
--- `enabled and owner.enable or owner.disable` picks the disabling method when
--- the enabling one is missing: asked to switch on, the Shortcuts switch and a
--- shortcut row switched off, then published the choice as committed.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The modules replaced around the real Shortcuts submenu and its renderer.
local FRESH = {
	"shortcuts.ui.menu.shortcuts", "shortcuts.engine", "shortcuts.ui.menu.utils",
	"shortcuts.engine.actions.text", "layouts.ui.menu.keyboard_slots", "menu.engine.manifest_menu",
	"menu.engine.manifest_reader", "menu.ui.builder.utils", "core.i18n.engine.i18n",
	"core.ui.engine.dialog_util", "core.fs.engine.dir", "core.timing.engine.deferred_work",
}

--- Echoes a translation key, except the one row whose caption the count policy
--- refuses while it is still its key.
--- @param key string
--- @return string
local function translate(key)
	if key == "menu.shortcuts.wrap_symbols" then return "Wrapping symbols" end
	return key
end

--- @param value any
--- @return any value
local function same(value) return value end

--- Every double but the renderer, which needs the real one.
--- @return table doubles Module name -> double.
local function doubles()
	return {
		["core.i18n.engine.i18n"] = { get = translate, section = same, decorate_section = same },
		["shortcuts.engine"] = { DEFAULT_STATE = { shortcuts = true, chatgpt_url = "u" } },
		["shortcuts.engine.actions.text"] = { WRAP_GROUPS = {}, build_active_wrap_pairs = function() return {} end },
		["shortcuts.ui.menu.utils"] = {},
		["menu.ui.builder.utils"] = {},
		["core.ui.engine.dialog_util"] = {},
		["core.fs.engine.dir"] = { entries = function() return {} end },
		["core.timing.engine.deferred_work"] = { after = function() return true end },
		["layouts.ui.menu.keyboard_slots"] = { provide_rows = function() return {} end },
		["menu.engine.manifest_reader"] = { default_for = function() return "star" end },
	}
end

--- Builds the real Shortcuts submenu around a partial lifecycle owner.
--- @param shortcuts table Lifecycle owner lacking its enabling method.
--- @param master boolean Shortcuts master switch.
--- @param body function Receives the wrap row, the switch command, state and counters.
local function with_menu(shortcuts, master, body)
	helpers.with_fresh_modules(FRESH, function()
		for name, double in pairs(doubles()) do package.loaded[name] = double end
		local renderer = require("menu.engine.manifest_menu")
		local commands, rows
		local recording = { group_receiver = renderer.group_receiver, template_rows = renderer.template_rows }
		recording.build = function(_, _, _, _, ctx, lists)
			commands = ctx.commands
			rows = { lists.wrap_symbols_menu()[1] }
			return rows
		end
		package.loaded["menu.engine.manifest_menu"] = recording

		local state = { shortcuts = master, chatgpt_url = "u", wrap_symbol_states = {}, custom_wrap_symbols = {} }
		local counters = { saves = 0, notifications = 0 }
		local context = { shortcuts = shortcuts, state = state, paused = false, commands = {}, state_getters = {} }
		context.applyTriggerChar, context.updateMenu = same, function() end
		context.save_prefs = function() counters.saves = counters.saves + 1; return true end
		context.notify_feature = function() counters.notifications = counters.notifications + 1 end
		require("shortcuts.ui.menu.shortcuts").build(context)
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
