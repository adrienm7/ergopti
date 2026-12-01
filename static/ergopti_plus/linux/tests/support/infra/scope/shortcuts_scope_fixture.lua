--- tests/support/infra/scope/shortcuts_scope_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for test_shortcuts_scope
--- DESCRIPTION:
--- Prelude shared by the test_shortcuts_scope_* test files: their modules, stubs and
--- helpers. Each part loads it fresh, so no state leaks from one file to the
--- next.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Filters this positive scenario to the actual canonical parent, retaining every field.
--- A copied id-only row no longer declares the parent that receives native children.
local function declared_parent(top, id)
	local selected
	for _, row in ipairs(top) do
		if row.id == id then
			assert(selected == nil, "canonical fixture parent must be unique")
			selected = row
		end
	end
	assert(type(selected) == "table" and selected.type == "group"
		and type(selected.i18n) == "string", "actual canonical fixture parent unavailable")
	return { selected }
end

local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local Writer = require("core.text.engine.toml_codec.writer")

local Codec = require("core.text.engine.toml_codec")

local Manifest = require("menu.engine.manifest_reader")

local SOURCE = '[shortcuts]\nenabled = true\nwrap_text_if_selected = true\nchatgpt_url = "https://old.example"\nunknown = "keep"\n'
	.. '[shortcuts.keyboard]\nprimary_j = "open_url"\nprimary_k = "enter"\nprimary_p = "script_reload"\nforeign_slot = "keep"\n'
	.. '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\nunknown = "keep"\n'
	.. '[gesture_parameters]\nkeyboard__primary_j__open_url = "https://old.example"\ntap_key__number_row_left__send_text = "typed"\n'
	.. 'tap_3__open_url = "https://gesture.example"\ntap_hold__caps_lock__open_url = "https://hold.example"\nunknown = "keep"\n'
	.. '[linux.action_parameters]\nkeyboard__primary_k__open_url = "https://legacy.example"\nunknown = "keep"\n'
	.. '[gestures]\nenabled = false\ntap_3 = "enter"\n[metrics]\nenabled = true\n[llm]\nenabled = true\n[other]\nvalue = 42\n'

--- Uses real state owners and only controlled native/file publication ports.
--- @param body function Test body.
--- @param source string|nil config.toml content; SOURCE by default.
--- @param options table|nil Explicit uninitialized-pair negative fixture.
local function with_scope(body, source, options)
	local loaded = {}
	for name, value in pairs(package.loaded) do loaded[name] = value end
	local ok, err = pcall(function()
		Sandbox.with_config(source or SOURCE, function(path)
			for _, name in ipairs({ "modules.shortcuts.manager", "modules.shortcuts.keyboard_shortcuts", "modules.shortcuts.tap_keys",
				"modules.shortcuts.chatgpt", "modules.shortcuts.script_chords", "modules.shortcuts.key_combinations", "gestures.engine.manager",
				"infra.shortcuts_scope", "menu.ui.builder.builder" }) do
				package.loaded[name] = nil
			end
			local controls = { backups = {}, queued = {}, executed = {}, paused = false, device_calls = 0, runtime_calls = 0, pair_changes = 0 }
			package.loaded["settings.engine.paths"] = { config = function() return path end }
			package.loaded["core.fs.adapters.storage"] = {
				get = function(_, default) return default end,
				set = function() error("shortcut scope must not write legacy storage") end,
			}
			package.loaded["platform.input.evdev_reader"] = {
				TOUCHPAD = "touchpad", close = function() controls.device_calls = controls.device_calls + 1; return false end,
				open = function() controls.device_calls = controls.device_calls + 1; return false end,
			}
			package.loaded["gestures.ui.conflicts"] = { notify_boot = function() end }
			package.loaded["core.process.adapters.shell_runner"] = {
				has_command = function() return true end,
				quote = function(value) return "'" .. value .. "'" end,
				run = function(command) controls.executed[#controls.executed + 1] = command; return true end,
			}
			-- The tap-hold owner starts the host's Wayland copy watcher (wl-paste)
			-- in a Wayland session: the scope under test owns no host process.
			package.loaded["clipboard.adapters.wayland_selection_counter"] = { start = function() return false end,
				stop = function() end, read = function() return nil, "unsupported" end }
			local gestures = require("gestures.engine.manager")
			gestures.init({ persist = true, config_path = path, enabled = false })
			gestures.execute_action = function(action, binding)
				controls.executed[#controls.executed + 1] = action .. "@" .. binding
			end
			local manager = require("modules.shortcuts.manager")
			manager.init({ persist = true, config_path = path })
			local keyboard, taps = require("modules.shortcuts.keyboard_shortcuts"), require("modules.shortcuts.tap_keys")
			keyboard.get_assignments()
			taps.init({ is_active = function() return manager.is_enabled() and not controls.paused end,
				defer = function(callback) controls.queued[#controls.queued + 1] = callback; return true end })
			taps.get_action("number_row_left")
			local url = require("modules.shortcuts.chatgpt")
			local files = {
				read_with_status = function(target) return Writer.read_classified(target) end,
				write = function() error("unconditional configuration publication") end,
				write_if_unchanged = function(target, content, expected)
					if target ~= path then controls.backups[#controls.backups + 1] = target end
					if controls.before_publish then controls.before_publish(target) end
					if controls.refuse == target then return false, "injected publication refusal" end
					return Writer.publish_if_unchanged(target, content, nil, expected)
				end,
			}
			package.loaded["core.fs.adapters.file_system"] = files
			-- The global shortcut scope now includes the daemon's canonical pair
			-- owner. Build its actual policy from the physical catalogue; only
			-- native retirement/installation acknowledgements are controlled here.
			local combinations = require("modules.shortcuts.key_combinations")
			if not options or options.initialize_pairs ~= false then
				local Loader = require("platform.remap.tap_hold_loader")
				local defaults = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
				local loaded_pairs = Loader.load_document(defaults,
					{ tap_hold = { inherit_defaults = true } }, nil, path .. ".tap_hold.toml", nil, { tap_holds = { enabled = false } })
				helpers.assert_true(combinations.install({ keys = loaded_pairs.catalog, hold_picker = loaded_pairs.hold_picker,
					files = files, route = function() return path end, is_paused = function() return controls.paused end,
					actions = { is_assignable = function(action)
						return action ~= "one_shot_shift" and gestures.is_assignable(action) == true
					end },
					changed = function() controls.pair_changes = controls.pair_changes + 1; return true end }))
			end
			local apply_keyboard = keyboard.apply_configuration
			keyboard.apply_configuration = function(token, state)
				controls.runtime_calls = controls.runtime_calls + 1
				local accepted = apply_keyboard(token, state)
				if controls.refuse_runtime then controls.refuse_runtime = false; return false end
				return accepted
			end
			local apply_parameters = gestures.apply_parameter_configuration
			gestures.apply_parameter_configuration = function(token, state)
				if controls.refuse_restore and state.keyboard__primary_j__open_url then return false end
				return apply_parameters(token, state)
			end
			local chords = require("modules.shortcuts.script_chords")
			chords.init({ is_paused = function() return controls.paused end,
				defer = function(callback) controls.queued[#controls.queued + 1] = callback; return true end })
			local backup = path .. ".shortcuts-test-backup"
			local scope = require("infra.shortcuts_scope").new({ path = path, backup_path = backup,
				files = files, is_paused = function() return controls.paused end })
			controls.files = files
			local owners = { manager = manager, keyboard = keyboard, taps = taps, url = url, gestures = gestures,
				chords = chords, combinations = combinations }
			local passed, failure = pcall(body, scope, owners, controls, path, backup)
			for _, created in ipairs(controls.backups) do os.remove(created); os.remove(created .. ".tmp") end
			os.remove(backup)
			if not passed then error(failure, 0) end
		end)
	end)
	for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(loaded) do package.loaded[name] = value end
	if not ok then error(err, 0) end
end

-- script-chords-three-os-2026-09-30: an absent chord starts with its preset, so
-- every clear writes "none" in each slot and « Restaurer » deletes them; the
-- submenu's own restore and clear touch the chords and nothing else.
local SLOTS = { "script_altgr_enter", "script_altgr_backspace", "script_altgr_delete", "script_altgr_escape" }

local CHORDS_SOURCE = SOURCE .. '[shortcuts.script_control]\nchords_enabled = false\nscript_altgr_enter = "open_url"\n'
	.. 'script_altgr_escape = "none"\n'

local CHORD_PARAMETER = "script__script_altgr_enter__open_url"

return {
	helpers = helpers,
	declared_parent = declared_parent,
	Sandbox = Sandbox,
	Writer = Writer,
	Codec = Codec,
	Manifest = Manifest,
	SOURCE = SOURCE,
	with_scope = with_scope,
	SLOTS = SLOTS,
	CHORDS_SOURCE = CHORDS_SOURCE,
	CHORD_PARAMETER = CHORD_PARAMETER,
}
