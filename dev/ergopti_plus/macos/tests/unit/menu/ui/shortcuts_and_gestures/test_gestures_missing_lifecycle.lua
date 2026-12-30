--- tests/unit/menu/ui/shortcuts_and_gestures/test_gestures_missing_lifecycle.lua

--- ==============================================================================
--- MODULE: Regression — the gestures switch never runs the opposite lifecycle
--- DESCRIPTION:
--- `enabled and gestures.enable_all or gestures.disable_all` picks disable_all
--- when enable_all is missing: switching gestures on switched them off, then
--- saved and announced them as on.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu_gestures: a missing lifecycle is refused (missing-method-opposite-action)", function()
	helpers.it("never calls disable_all to switch on without enable_all", function()
		helpers.with_fresh_modules({
			"gestures.ui.menu.gestures", "gestures.engine", "menu.ui.builder.utils",
			"core.ui.engine.dialog_util", "core.i18n.engine.i18n", "menu.engine.manifest_menu",
			"shortcuts.ui.action_picker", "shortcuts.ui.menu.utils",
		}, function()
			local disables, saves, commands = 0, 0, nil
			local gestures = {
				DEFAULT_STATE = { gestures = false },
				disable_all = function() disables = disables + 1; return true end,
			}
			package.loaded["gestures.engine"] = gestures
			package.loaded["menu.ui.builder.utils"] = {}
			package.loaded["core.ui.engine.dialog_util"] = { block_alert = function() return "button.activate" end }
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) return key end, section = function(key) return key end,
			}
			package.loaded["menu.engine.manifest_menu"] = {
				group_receiver = require("tests.support.declared_menu_parent_fixture").new().group_receiver,
				build = function(_, _, _, _, ctx) commands = ctx.commands; return {} end,
			}
			package.loaded["shortcuts.ui.action_picker"] = {}
			package.loaded["shortcuts.ui.menu.utils"] = {}

			local state = { gestures = false }
			require("gestures.ui.menu.gestures").build({
				gestures = gestures, state = state, paused = false,
				save_prefs = function() saves = saves + 1; return true end,
				notify_feature = function() end,
				updateMenu = function() end,
			})
			helpers.assert_eq(commands.gestures_toggle(), false, "switching on without enable_all is refused")
			helpers.assert_eq(disables, 1, "only the rollback to the previous off posture disables")
			helpers.assert_eq(state.gestures, false)
			helpers.assert_eq(saves, 0)
		end)
	end)
end)

return true
