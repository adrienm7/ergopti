--- tests/unit/menu/ui/shortcuts/test_configured_shortcut_labels.lua

--- ==============================================================================
--- MODULE: Configured Shortcut Row Labels
--- DESCRIPTION:
--- Actual keyboard, tap-key and script-control providers must read each
--- binding's saved parameter and replace the translated marker in its row.
--- ==============================================================================

local helpers = require("tests.helpers")
local keyboard_binding = require("shortcuts.engine.keyboard_shortcuts").binding_id
local tap_binding = require("shortcuts.engine.tap_keys").binding_id
local script_prefix = require("shortcuts.engine.script_control").BINDING_PREFIX
local names = {
	"layouts.ui.menu.keyboard_slots", "tap_hold.ui.menu_tap_keys", "shortcuts.ui.menu.shortcuts",
	"shortcuts.engine", "shortcuts.engine.tap_keys", "shortcuts.engine.bindings",
	"shortcuts.engine.actions.text", "core.i18n.engine.i18n", "core.logger.engine.logger", "menu.engine.manifest_menu",
	"core.timing.engine.deferred_work", "layouts.adapters.input_source_broker", "menu.ui.builder.utils",
	"core.fs.engine.paths", "menu.engine.renderer",
}

helpers.describe("configured shortcut row labels", function()
	for _, surface in ipairs({ "keyboard", "tap", "script" }) do
		helpers.it("shows the saved parameter in the real " .. surface .. " provider", function()
			helpers.with_fresh_modules(names, function()
				local parameters = {
					[keyboard_binding("secondary_a")] = "https://keyboard.example/?q=[x]&p=50%",
					[tap_binding("number_row_left")] = "https://tap.example",
					[script_prefix .. "script_altgr_enter"] = "https://script.example",
				}
				local reads = {}
				local gestures = {
					is_assignable = function() return true end,
					get_action_label = function(action) return action == "open_url" and "Open [configurable]" or action end,
					get_action_parameter = function(binding, action)
						helpers.assert_eq(action, "open_url")
						reads[#reads + 1] = binding
						return parameters[binding] or ""
					end,
				}
				local shortcuts = {
					DEFAULT_STATE = { shortcuts = true },
					get_keyboard_slot_groups = function() return { { prefix = "secondary_", group_key = "menu.shortcuts.ctrl_group", add_key = "menu.shortcuts.ctrl_add" } } end,
					assigned_keyboard_slots = function() return { { id = "secondary_a", action = "open_url" } } end,
					get_keyboard_slot_label = function() return "Ctrl+A" end,
					get_keyboard_group_label = function(group) return group.group_key end,
					get_keyboard_group_modifiers_label = function() return "Ctrl" end,
					keyboard_binding_id = keyboard_binding,
				}
				package.loaded["shortcuts.engine"] = shortcuts
				package.loaded["shortcuts.engine.tap_keys"] = {
					ensure_loaded = function() end, keys = function() return { { id = "number_row_left" } } end,
					get_action = function() return "open_url" end, display_name = function() return "Left" end,
					binding_id = tap_binding,
				}
				package.loaded["shortcuts.engine.bindings"] = {}
				package.loaded["shortcuts.engine.actions.text"] = {}
				package.loaded["core.i18n.engine.i18n"] = {
					get = function(key)
						return key:find("right_opt", 1, true) and "%s"
							or helpers.I18N_PLACEHOLDER_FORMATS[key] or key
					end,
					section = function(key) return key end,
					decorate_section = function(label) return label end,
				}
				package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
				package.loaded["core.timing.engine.deferred_work"] = {}
				package.loaded["layouts.adapters.input_source_broker"] = { subscribe = function() return true end }
				package.loaded["menu.ui.builder.utils"] = {}
				package.loaded["core.fs.engine.paths"] = { shared = helpers.shared }
				-- The Shortcuts submenu opens the script chords' group, whose rows
				-- are its provider's.
				local actual_manifest = require("menu.engine.manifest_menu")
				package.loaded["menu.engine.manifest_menu"] = {
					group_receiver = actual_manifest.group_receiver,
					template_rows = actual_manifest.template_rows,
					build = function(key, _, _, groups, _, providers)
						if key == "shortcuts_menu" then return groups.script_control() end
						return providers.script_control_shortcuts()
					end,
				}
				local ctx = { gestures = gestures, shortcuts = shortcuts, updateMenu = function() end,
					state = { shortcuts = true, script_control_enabled = true,
						script_control_shortcuts = { script_altgr_enter = "open_url", script_altgr_backspace = "none",
							script_altgr_delete = "none", script_altgr_escape = "none" } },
					script_control = { ACTIONS = { "none", "open_url" }, SCRIPT_BINDING_PREFIX = script_prefix,
						script_chord_holder = function() return "right_option" end,
						script_chord_slots = function()
							return { { id = "script_altgr_enter" }, { id = "script_altgr_backspace" },
								{ id = "script_altgr_delete" }, { id = "script_altgr_escape" } }
						end } }
				local label, expected
				if surface == "keyboard" then
					-- The group opens with its restore, clear and separator; the
					-- assigned slot is the first row after them.
					label = require("layouts.ui.menu.keyboard_slots").provide_rows(ctx)[1].items[4].label
					expected = parameters[keyboard_binding("secondary_a")]
				elseif surface == "tap" then
					label = require("tap_hold.ui.menu_tap_keys").provide_rows(ctx)[1].label
					expected = parameters[tap_binding("number_row_left")]
				else
					local menu = require("shortcuts.ui.menu.shortcuts").build(ctx)
					label = menu.submenu[1].label
					expected = parameters[script_prefix .. "script_altgr_enter"]
				end
				helpers.assert_true(label:find("Open [" .. expected .. "]", 1, true) ~= nil, label)
				helpers.assert_true(label:find("[configurable]", 1, true) == nil, label)
				helpers.assert_true(#reads > 0, "the real provider must consult the binding owner")
			end)
		end)
	end
end)


-- Actual catalogues contain headings and actions, never the retired boundary tokens.
local catalogue_scope = require("tests.support.layouts.legacy_caption_fixture").scoped
helpers.describe("real script-action catalogue projection", function()
	for _, language in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
		helpers.it("preserves every genuine script action and heading in " .. language, catalogue_scope(function()
			-- Establish the existing controlled native environment before publishing translation.
			helpers.load_with_stubs("shortcuts.engine.actions.parameter_label")
			local Json = require("core.fs.adapters.json_codec")
			local function read(relative)
				local file = assert(io.open(helpers.shared(relative), "rb"))
				local bytes = assert(file:read("*a")); assert(file:close())
				return assert(Json.decode(bytes))
			end
			local projection = read("tests/corpus/menus/script_action_original_catalogue_projection.json")
			local expected = projection.locales[language].rows
			-- The projection keeps product names as placeholders, as the catalogue does.
			local ProductNames = require("core.i18n.engine.product_names")
			for _, row in ipairs(expected) do row[2] = ProductNames.fill(row[2]) end
			-- The real translator fills the product names at load: so does this one.
			local dictionary = require("core.i18n.engine.product_names").fill_catalogue(read("core/i18n/data/locales/" .. language .. ".json"))
			local translator = package.loaded["core.i18n.engine.i18n"]
			translator.get = function(key) return dictionary[key] or key end
			translator.format = function(key, ...)
				local result, args = translator.get(key), table.pack(...)
				for n = 1, args.n do result = result:gsub("{" .. n .. "}", function() return tostring(args[n]) end) end
				return result
			end
			translator.section = function(key) return translator.decorate_section(translator.get(key)) end
			package.loaded["gestures.engine.actions"], package.loaded["shortcuts.engine.script_control"] = nil, nil
			local actions = require("gestures.engine.actions")
			local script = require("shortcuts.engine.script_control")
			helpers.assert_eq(script.ACTIONS, actions.SG_NAMES)
			helpers.assert_eq(#script.ACTIONS, projection.entries_per_locale)
			helpers.assert_eq(#expected, projection.entries_per_locale, "every action has its row")
			for index, row in ipairs(expected) do
				helpers.assert_eq(script.ACTIONS[index], row[1], "genuine catalogue order " .. index)
				helpers.assert_true(row[1] ~= "-" and row[1] ~= "--", "original catalogue has no retired token")
			end
			package.loaded["menu.engine.manifest_menu"] = nil
			local actual = require("menu.engine.manifest_menu")
			local captured, frame
			package.loaded["menu.engine.manifest_menu"] = {
				group_receiver = actual.group_receiver, template_rows = actual.template_rows,
				build = function(key, category, dynamic, groups, context, providers)
					if key == "shortcuts_menu" then return groups.script_control() end
					if key == "script_control_group" then
						local provider = providers.script_control_shortcuts
						providers.script_control_shortcuts = function() captured = provider(); return captured end
					end
					local rows = actual.build(key, category, dynamic, groups, context, providers)
					if key == "script_control_group" then frame = rows end
					return rows
				end,
			}
			local published, saves, updates = {}, 0, 0
			local control = { ACTIONS = script.ACTIONS, SCRIPT_BINDING_PREFIX = script.BINDING_PREFIX,
				script_chord_slots = script.slots,
				script_chord_holder = function() return script.CHORD_HOLDER.RIGHT_OPTION end,
				set_shortcut_action = function(slot, action) published[#published + 1] = { slot, action }; return true end }
			local state = { shortcuts = true, script_control_enabled = true, script_control_shortcuts = {} }
			for _, slot in ipairs(control.script_chord_slots()) do state.script_control_shortcuts[slot.id] = "none" end
			local gesture_exports = { get_action_label = actions.get_label, get_sg_names = actions.get_sg_names,
				get_action_parameter = actions.get_action_parameter, get_action_parameter_spec = actions.get_action_parameter_spec }
			local context = { gestures = gesture_exports, shortcuts = {}, script_control = control, state = state,
				save_prefs = function() saves = saves + 1; return true end,
				updateMenu = function() updates = updates + 1 end }
			context.commit_script_action = function(slot, action)
				control.set_shortcut_action(slot, action)
				state.script_control_shortcuts[slot] = action
				return context.save_prefs()
			end
			-- The slot row opens the shared picker, as on Windows: the catalogue
			-- reaches the picker, not 847 inline rows per slot (menu-script-slots-picker).
			local opened = {}
			package.loaded["shortcuts.ui.action_picker"] = {
				open = function(options, on_pick) opened[#opened + 1] = { options = options, on_pick = on_pick } end,
			}
			package.loaded["shortcuts.ui.menu.shortcuts"], package.loaded["shortcuts.ui.script_action_picker"] = nil, nil
			local owner = require("shortcuts.ui.menu.shortcuts")
			for _, paused in ipairs({ false, true }) do
				context.paused = paused
				helpers.assert_true(owner.build(context) ~= nil, "actual canonical parent receives its finished frame")
				local boundaries = 0
				for _, row in ipairs(frame) do if row.title == "-" then boundaries = boundaries + 1 end end
				helpers.assert_eq(boundaries, 1, "the genuine declared controls/slots separator survives")
				helpers.assert_eq(#captured, #control.script_chord_slots())
				for _, slot in ipairs(captured) do
					helpers.assert_nil(slot.items, "a slot row must not inline the action catalogue")
					-- A slot row runs while paused: script_control keeps the change
					-- until the resume settles (paused-chord-change).
					helpers.assert_eq(slot.disabled == true, false)
					helpers.assert_eq(type(slot.action), "function")
				end
			end
			context.paused = false; owner.build(context)
			local first = control.script_chord_slots()[1].id
			captured[1].action()
			helpers.assert_eq(#opened, 1, "the slot row opens exactly one picker")
			local options = opened[1].options
			helpers.assert_eq(options.current, "none")
			helpers.assert_eq(options.title, translator.get("sg_labels.script_ropt_return"))
			-- Every genuine action and heading of the original projection, in
			-- catalogue order; the picker draws « none » itself.
			local index = 0
			for _, original in ipairs(expected) do
				if original[1] ~= "none" then
					index = index + 1
					local item = options.items[index]
					helpers.assert_true(item ~= nil, "picker item " .. index .. " for " .. original[1])
					if original[3] == "heading" then
						local hashes = original[1]:match("^#+")
						helpers.assert_eq(item.type, "heading")
						helpers.assert_eq(item.level, #hashes)
						helpers.assert_eq(item.text, original[1]:sub(#hashes + 1))
					else
						helpers.assert_eq(item.type, "action")
						helpers.assert_eq(item.id, original[1], "genuine catalogue order " .. index)
						if actions.get_action_parameter_spec(original[1]) == nil then
							helpers.assert_eq(item.label, original[2], "original native projection " .. index)
						end
					end
				end
			end
			helpers.assert_eq(#options.items, index, "the picker offers nothing beyond the catalogue")
			opened[1].on_pick("save")
			helpers.assert_eq(saves, 1); helpers.assert_eq(updates, 1)
			helpers.assert_eq(published[1], { first, "save" })
			helpers.assert_eq(state.script_control_shortcuts[first], "save")
		end))
	end
end)
