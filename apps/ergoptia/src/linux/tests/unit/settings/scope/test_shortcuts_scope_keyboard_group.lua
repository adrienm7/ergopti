--- tests/unit/settings/scope/test_shortcuts_scope_keyboard_group.lua

--- ==============================================================================
--- MODULE: Regression — each modifier group restores and clears its own slots
--- DESCRIPTION:
--- The keyboard-slot groups (Ctrl, Ctrl+Shift, Alt, Super) listed their slots
--- and nothing else: putting one group back to Ergopti's preset or emptying it
--- took one picker per slot. Each group now opens with « ↺ Restaurer les
--- valeurs conseillées » and « ✕ Tout effacer », the Shortcuts scope narrowed
--- to that group's slots and their parameters. This applies both through the
--- real scope owner, then clicks them in the real tray.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, declared_parent, Sandbox, Codec, with_scope =
	Fixture.helpers, Fixture.declared_parent, Fixture.Sandbox, Fixture.Codec, Fixture.with_scope

local SOURCE = '[shortcuts]\nenabled = true\n'
	.. '[shortcuts.keyboard]\nprimary_j = "open_url"\nprimary_k = "enter"\nmeta_j = "enter"\nalt_k = "enter"\nforeign_slot = "keep"\n'
	.. '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n'
	.. '[gesture_parameters]\nkeyboard__primary_j__open_url = "https://ctrl.example"\n'
	.. 'tap_3__open_url = "https://gesture.example"\n'
	.. '[other]\nvalue = 42\n'

--- A scope owner narrowed to the Ctrl group, on the fixture's file.
local function ctrl_group(controls, path, backup)
	return require("shortcuts.engine.scope").new({ path = path, backup_path = backup .. ".ctrl",
		files = controls.files, is_paused = function() return controls.paused end, only = "keyboard_group:primary_" })
end

helpers.describe("Linux keyboard group scope", function()
	helpers.it("the group's clear empties its slots and parameters and leaves the other groups", function()
		with_scope(function(_, owners, controls, path, backup)
			helpers.assert_true(ctrl_group(controls, path, backup).apply("clear"))
			local config = Codec.decode(Sandbox.read_bytes(path))
			local keyboard = config.shortcuts.keyboard or {}
			helpers.assert_eq(keyboard.primary_j, nil, "a Ctrl slot is emptied")
			helpers.assert_eq(keyboard.primary_k, nil, "a Ctrl slot is emptied")
			helpers.assert_eq(config.gesture_parameters.keyboard__primary_j__open_url, nil, "its parameter goes with it")
			helpers.assert_eq(keyboard.meta_j, "enter", "the Super group is untouched")
			helpers.assert_eq(keyboard.alt_k, "enter", "the Alt group is untouched")
			helpers.assert_eq(keyboard.foreign_slot, "keep", "an unknown key stays")
			helpers.assert_eq(config.shortcuts.tap_keys.number_row_left, "send_text", "the tap keys are untouched")
			helpers.assert_eq(config.gesture_parameters.tap_3__open_url, "https://gesture.example")
			helpers.assert_eq(config.other.value, 42)
			helpers.assert_eq(owners.keyboard.get_action("primary_j") or "none", "none")
			helpers.assert_eq(owners.keyboard.get_action("meta_j"), "enter")
			os.remove(backup .. ".ctrl")
		end, SOURCE)
	end)

	helpers.it("the group's restore brings its shipped slot back and removes the user's additions", function()
		with_scope(function(_, owners, controls, path, backup)
			helpers.assert_true(ctrl_group(controls, path, backup).apply("recommended"))
			local config = Codec.decode(Sandbox.read_bytes(path))
			local keyboard = config.shortcuts.keyboard or {}
			helpers.assert_eq(keyboard.primary_j, nil, "a user Ctrl slot is removed")
			helpers.assert_eq(keyboard.primary_g, "open_chatgpt", "the shipped Ctrl+G slot takes its recommended action")
			helpers.assert_eq(keyboard.meta_j, "enter", "the Super group is untouched")
			helpers.assert_eq(keyboard.meta_space, nil, "another group's preset is not applied")
			helpers.assert_eq(owners.keyboard.get_action("primary_g"), "open_chatgpt")
			os.remove(backup .. ".ctrl")
		end, SOURCE)
	end)

	helpers.it("refuses a narrowing that names no bindable group", function()
		with_scope(function(_, _, controls, path, backup)
			for _, only in ipairs({ "keyboard_group:contextual", "keyboard_group:nope_", "keyboard" }) do
				local built = pcall(require("shortcuts.engine.scope").new, { path = path, backup_path = backup,
					files = controls.files, is_paused = function() return false end, only = only })
				helpers.assert_eq(built, false, only)
			end
		end, SOURCE)
	end)

	helpers.it("each bindable group of the tray opens with its restore and clear, which ask nothing", function()
		with_scope(function(_, _, controls, path)
			local renderer = require("menu.engine.manifest_menu")
			local root = renderer.get_root()
			local top, execute = root.top_level, os.execute
			local questions, changed = 0, 0
			-- The contextual slot reads the physical magic-key source: this test
			-- owns it rather than inheriting another test's initialized owner.
			local saved_source = package.loaded["shortcuts.engine.star_key_source"]
			local saved_magic = package.loaded["hotstrings.engine.magic_key"]
			package.loaded["shortcuts.engine.star_key_source"] = {
				source = function() return { generation = 1, status = "unavailable", candidates = {} } end,
				known_codes = function() return {} end,
			}
			package.loaded["hotstrings.engine.magic_key"] = { get = function() return "★" end, is_customised = function() return false end,
			default = function() return "★" end, marker = function() return "★" end,
			display = function(char) return char or "★" end, display_text = function(text) return text end }
			local passed, err = pcall(function()
				root.top_level = declared_parent(top, "shortcuts")
				os.execute = function(command)
					if command:find("command -v zenity", 1, true) then return 0 end
					if command:find("dialog_host.lua' --question", 1, true) then questions = questions + 1; return 1 end
					return execute(command)
				end
				local i18n = require("core.i18n.engine.i18n")
				local function groups()
					local menu = require("menu.ui.builder.builder").build({ shortcuts = require("shortcuts.engine.manager"),
						paused = false, is_paused = function() return controls.paused end,
						on_menu_changed = function() changed = changed + 1 end })
					local found = {}
					for _, item in ipairs(menu) do
						if item.title == i18n.get("menu.shortcuts.title") then
							for _, row in ipairs(item.menu or {}) do found[row.title] = row end
						end
					end
					return found
				end
				-- A modifier group is titled by its template filled with its modifiers,
				-- then how many of its slots run an action (maintainer, 2026-12-21).
				local function heading(key)
					local keyboard = require("shortcuts.engine.keyboard_shortcuts")
					for _, group in ipairs(keyboard.SLOT_GROUPS) do
						if group.group_key == key then
							local assigned = 0
							for _, slot in ipairs(keyboard.available_slots(group.prefix)) do
								if (keyboard.get_action(slot) or "none") ~= "none" then assigned = assigned + 1 end
							end
							return keyboard.get_group_label(group) .. " (" .. tostring(assigned) .. ")"
						end
					end
					return i18n.get(key)
				end
				local drawn = groups()
				for _, key in ipairs({ "menu.shortcuts.ctrl_group", "menu.shortcuts.ctrl_shift_group",
					"menu.shortcuts.alt_group", "menu.shortcuts.super_group" }) do
					local row = drawn[heading(key)]
					helpers.assert_eq(type(row), "table", key .. " is drawn")
					helpers.assert_eq(row.menu[1].title, i18n.get("common.restore_recommended"), key)
					helpers.assert_eq(row.menu[2].title, i18n.get("common.clear_to_system"), key)
					helpers.assert_eq(row.menu[3].title, "-", key)
				end
				drawn[heading("menu.shortcuts.ctrl_group")].menu[2].fn()
				helpers.assert_eq(questions, 0, "the group's clear asks nothing")
				local keyboard = Codec.decode(Sandbox.read_bytes(path)).shortcuts.keyboard or {}
				helpers.assert_eq(keyboard.primary_j, nil)
				helpers.assert_eq(keyboard.meta_j, "enter")
				groups()[heading("menu.shortcuts.super_group")].menu[1].fn()
				helpers.assert_eq(questions, 0, "the group's restore asks nothing")
				keyboard = Codec.decode(Sandbox.read_bytes(path)).shortcuts.keyboard or {}
				helpers.assert_eq(keyboard.meta_j, nil, "a user Super slot is removed")
				-- No recommendation binds AI prediction (maintainer's decision of 2026-11-22).
				helpers.assert_eq(keyboard.meta_space, nil, "the restore binds no AI prediction")
				helpers.assert_eq(changed, 2)
			end)
			root.top_level, os.execute = top, execute
			package.loaded["shortcuts.engine.star_key_source"] = saved_source
			package.loaded["hotstrings.engine.magic_key"] = saved_magic
			if not passed then error(err, 0) end
		end, SOURCE)
	end)
end)
