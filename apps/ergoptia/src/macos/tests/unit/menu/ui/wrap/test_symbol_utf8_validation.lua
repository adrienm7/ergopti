--- tests/unit/menu/ui/wrap/test_symbol_utf8_validation.lua

--- ==============================================================================
--- MODULE: Wrap-Symbol UTF-8 Validation Regression
--- DESCRIPTION:
--- Drives the real custom-symbol menu action. Malformed single-character input
--- must be rejected before persistence instead of reaching the pasteboard path.
--- ==============================================================================

local helpers = require("tests.helpers")


--- Runs the real custom-symbol action with scripted prompt results.
--- @param responses table Array of {button, value} prompt results.
--- @return table result Side-effect counters and committed custom symbols.
local function run_action(responses)
	local result
	helpers.with_fresh_modules({
		"shortcuts.ui.menu.shortcuts",
		"core.logger.engine.logger",
		"core.timing.engine.deferred_work",
		"core.fs.engine.dir",
		"core.ui.engine.dialog_util",
		"shortcuts.engine",
		"shortcuts.engine.actions.text",
		"core.i18n.engine.i18n",
		"menu.ui.builder.utils",
		"menu.engine.manifest_menu",
		"shortcuts.ui.menu.utils",
		"layouts.ui.menu.keyboard_slots",
		"menu.engine.manifest_reader",
	}, function()
		local prompt_index = 0
		local allow_empty_seen = {}
		local alerts = 0
		local saves = 0
		local updates = 0
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.timing.engine.deferred_work"] = { after = function() return true end }
		package.loaded["core.fs.engine.dir"] = { entries = function() return {} end }
		package.loaded["core.ui.engine.dialog_util"] = {
			symbol_prompt = function(_, _, allow_empty)
				prompt_index = prompt_index + 1
				allow_empty_seen[prompt_index] = allow_empty
				local response = responses[prompt_index]
				if not response then error("unexpected prompt", 0) end
				return response[1], response[2]
			end,
			block_alert = function()
				alerts = alerts + 1
				return true
			end,
		}
		package.loaded["shortcuts.engine"] = {
			DEFAULT_STATE = { chatgpt_url = "https://example.test", shortcuts = true },
		}
		package.loaded["shortcuts.engine.actions.text"] = {
			WRAP_GROUPS = {},
			build_active_wrap_pairs = function() return {} end,
		}
		-- « Symboles encadrants (n) »: the count policy refuses a title that is
		-- still its key, so the wrap row's caption is translated here.
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key == "menu.shortcuts.wrap_symbols" and "Wrapping symbols" or key end,
			section = function(key) return key end,
			decorate_section = function(value) return value end,
		}
		package.loaded["menu.ui.builder.utils"] = {}
		local NativeManifestMenu = require("menu.engine.manifest_menu")
		package.loaded["menu.engine.manifest_menu"] = {
			group_receiver = NativeManifestMenu.group_receiver,
			template_rows = NativeManifestMenu.template_rows,
			build = function(_, _, _, _, _, providers)
				return providers.wrap_symbols_menu()
			end,
		}
		package.loaded["shortcuts.ui.menu.utils"] = {}
		package.loaded["layouts.ui.menu.keyboard_slots"] = {
			provide_rows = function() return {} end,
		}
		package.loaded["menu.engine.manifest_reader"] = {
			default_for = function() return "star" end,
		}

		local state = {
			shortcuts = true,
			chatgpt_url = "https://example.test",
			wrap_symbol_states = {},
			custom_wrap_symbols = {},
		}
		local MenuShortcuts = require("shortcuts.ui.menu.shortcuts")
		local item = MenuShortcuts.build({
			base_dir = "/fixture/driver/",
			shortcuts = {
				list_shortcuts = function() return {} end,
				resume_bindings = function() return true end,
				pause_bindings = function() return true end,
				set_wrap_pairs_getter = function() return true end,
			},
			state = state,
			paused = false,
			applyTriggerChar = function(value) return value end,
			save_prefs = function() saves = saves + 1; return true end,
			notify_feature = function() end,
			updateMenu = function() updates = updates + 1 end,
			commands = {},
			state_getters = {},
		})
		local wrap_row = item.submenu[1]
		helpers.assert_type(wrap_row.items, "table")
		local add_row = wrap_row.items[#wrap_row.items]
		helpers.assert_type(add_row.action, "function")
		local call_ok, committed = pcall(add_row.action)
		result = {
			call_ok = call_ok,
			committed = committed,
			alerts = alerts,
			saves = saves,
			updates = updates,
			prompts = prompt_index,
			allow_empty = allow_empty_seen,
			custom = state.custom_wrap_symbols,
		}
	end)
	return result
end





-- ==================================================
-- ==================================================
-- ======= 1/ Exact Unicode Scalar Validation =======
-- ==================================================
-- ==================================================

helpers.describe("custom wrap symbols accept one exact Unicode scalar", function()
	local invalid_values = {
		{ "isolated continuation", string.char(0x80) },
		{ "truncated two-byte sequence", string.char(0xC2) },
		{ "truncated three-byte sequence", string.char(0xE2, 0x82) },
		{ "overlong three-byte sequence", string.char(0xE0, 0x80, 0x80) },
		{ "UTF-16 surrogate", string.char(0xED, 0xA0, 0x80) },
		{ "overlong four-byte sequence", string.char(0xF0, 0x80, 0x80, 0x80) },
		{ "codepoint above U+10FFFF", string.char(0xF4, 0x90, 0x80, 0x80) },
	}

	for _, vector in ipairs(invalid_values) do
		helpers.it("rejects an invalid opening " .. vector[1], function()
			local result = run_action({
				{ "button.ok", vector[2] },
				{ "button.cancel", "" },
			})
			helpers.assert_true(result.call_ok)
			helpers.assert_eq(result.alerts, 1)
			helpers.assert_eq(result.saves, 0)
			helpers.assert_eq(result.updates, 0)
			helpers.assert_eq(#result.custom, 0)
		end)
	end

	helpers.it("rejects an invalid closing scalar instead of substituting the opener", function()
		local result = run_action({
			{ "button.ok", "(" },
			{ "button.ok", string.char(0xED, 0xA0, 0x80) },
			{ "button.cancel", "" },
		})
		helpers.assert_true(result.call_ok)
		helpers.assert_eq(result.alerts, 1)
		helpers.assert_eq(result.saves, 0)
		helpers.assert_eq(result.updates, 0)
		helpers.assert_eq(#result.custom, 0)
	end)

	helpers.it("never adds two characters, asked again after the refusal (wrap-symbol-two-chars-2026-12-20)", function()
		local result = run_action({
			{ "button.ok", "ab" },
			{ "button.cancel", "" },
		})
		helpers.assert_true(result.call_ok)
		helpers.assert_eq(result.alerts, 1, "the refusal is shown")
		helpers.assert_eq(result.prompts, 2, "the opening symbol is asked again")
		helpers.assert_eq(result.saves, 0, "two characters never reach the store")
		helpers.assert_eq(#result.custom, 0)
		local closing = run_action({
			{ "button.ok", "(" },
			{ "button.ok", "))" },
			{ "button.cancel", "" },
		})
		helpers.assert_eq(closing.alerts, 1)
		helpers.assert_eq(closing.saves, 0, "two closing characters never reach the store")
	end)

	helpers.it("asks the opening symbol with OK gated on one character, the closing one also accepting nothing", function()
		local result = run_action({
			{ "button.ok", "(" },
			{ "button.ok", "" },
		})
		helpers.assert_eq(result.allow_empty, { false, true })
		helpers.assert_eq(result.custom, { { left = "(", right = "(" } })
	end)

	helpers.it("persists one user-perceived character of several code points (wrap-symbol-grapheme)", function()
		local thumbs = "\240\159\145\141\240\159\143\189"
		local accented = "e\204\129"
		local result = run_action({
			{ "button.ok", thumbs },
			{ "button.ok", accented },
		})
		helpers.assert_eq(result.alerts, 0)
		helpers.assert_eq(result.custom, { { left = thumbs, right = accented } })
	end)

	helpers.it("persists valid ASCII and four-byte scalars exactly", function()
		local emoji = string.char(0xF0, 0x9F, 0x98, 0x80)
		local result = run_action({
			{ "button.ok", "(" },
			{ "button.ok", emoji },
		})
		helpers.assert_true(result.call_ok)
		helpers.assert_eq(result.committed, true)
		helpers.assert_eq(result.alerts, 0)
		helpers.assert_eq(result.saves, 1)
		helpers.assert_eq(result.updates, 1)
		helpers.assert_eq(result.custom, { { left = "(", right = emoji } })
	end)
end)

return true
