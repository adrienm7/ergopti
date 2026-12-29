--- tests/support/shortcuts/scope_owners_desk.lua

--- ==============================================================================
--- MODULE: Shortcuts Scope Owners Desk
--- DESCRIPTION:
--- The owners shortcuts/ui/menu/scope.lua drives, answering from memory: the
--- bindings, keyboard, tap keys, script control and CapsWord owners, plus the
--- manifest defaults and the two transaction seams it hands its ports to.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local STUBBED = {
	"shortcuts.ui.menu.scope",
	"menu.engine.manifest_reader",
	"settings.engine.preferences.preferences",
	"settings.engine.scope.preferences_scope",
	"settings.ui.menu.scoped_preferences",
	"keyboard.engine.capsword_auto_off",
	"shortcuts.engine.personal_features",
	"shortcuts.engine.physical_slots",
	"shortcuts.engine.script_control",
	"shortcuts.engine.sequences",
	"core.timing.engine.deferred_work",
}

local CAPS_KEYS = { "caps_word_idle", "caps_word_terminators", "caps_word_pointer", "caps_word_keys" }

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, child in pairs(value) do out[key] = copy(child) end
	return out
end

--- The defaults the manifest declares for this desk's rows.
local DEFAULTED = {
	["shortcuts.keys.ctrl_g"] = true, ["shortcuts.keys.ctrl_h"] = true,
	["shortcuts.script_control.script_altgr_enter"] = true,
}

--- Spoils one native answer so the candidate cannot be applied.
local function refuse(name) return function(world) world.refuse[name] = true end end

M.NATIVE_REFUSALS = {
	{ name = "script control will not stop", spoil = refuse("script_stop") },
	{ name = "the bindings will not pause", spoil = refuse("pause") },
	{ name = "script control stays started", spoil = refuse("script_stays") },
	{ name = "the bindings stay started", spoil = refuse("bindings_stay") },
	{ name = "the keyboard stays started", spoil = refuse("keyboard_stays") },
	{ name = "the keyboard refuses the configuration", spoil = refuse("keyboard_apply") },
	{ name = "the tap keys refuse the configuration", spoil = refuse("taps_apply") },
	{ name = "a key cannot be enabled", spoil = function(world) world.bindings.enable = nil end },
	{ name = "a key refuses to be enabled", spoil = refuse("enable") },
	{ name = "a key does not take its state", spoil = refuse("enable_lost") },
	{ name = "the address is refused", spoil = refuse("set_url") },
	{ name = "the address does not take", spoil = refuse("url_lost") },
	{ name = "a script action is refused", spoil = refuse("set_action") },
	{ name = "a script action does not take", spoil = refuse("action_lost") },
	{ name = "the script chords are refused", spoil = refuse("set_chords") },
	{ name = "the script chords do not take", spoil = refuse("chords_lost") },
	{ name = "a keyboard action does not take", spoil = refuse("keyboard_lost") },
	{ name = "a tap action does not take", spoil = refuse("tap_lost") },
	{ name = "the bindings will not resume", spoil = refuse("resume") },
	{ name = "script control will not start", spoil = refuse("start_script") },
	{ name = "the bindings do not come back", spoil = refuse("bindings_down") },
	{ name = "the keyboard does not come back", spoil = refuse("keyboard_down") },
	{ name = "script control does not come back", spoil = refuse("script_down") },
}

--- Builds the fake owners; every acting call is recorded in world.log.
local function build_owners(world)
	local no = world.refuse
	local function did(name) world.log[#world.log + 1] = name end
	world.script = {
		stop = function()
			did("script.stop")
			if not no.script_stays then world.script_started = false end
			return not no.script_stop
		end,
		is_started = function() return world.script_started end,
		is_pause_transition_pending = function() return world.pause_pending end,
		get_shortcut_actions = function() return copy(world.script_actions) end,
		set_shortcut_action = function(key, action)
			if not no.action_lost then world.script_actions[key] = action end
			return not no.set_action
		end,
		chords_enabled = function() return world.chords end,
		set_chords_enabled = function(value)
			if not no.chords_lost then world.chords = value else world.chords = "lost" end
			return not no.set_chords
		end,
	}
	world.bindings = {
		is_started = function() return world.bindings_started end,
		list_shortcuts = function() return { { id = "ctrl_g" }, { id = "ctrl_h" }, { id = "fixed" } } end,
		is_enabled = function(id) return world.enabled[id] end,
		enable = function(id)
			if not no.enable_lost then world.enabled[id] = true end
			return not no.enable
		end,
		disable = function(id)
			if not no.enable_lost then world.enabled[id] = false end
			return true
		end,
		set_chatgpt_url = function(url)
			if not no.url_lost then world.url = url else world.url = "lost" end
			return not no.set_url
		end,
		get_chatgpt_url = function() return world.url end,
	}
end

--- Builds the fake keyboard, tap-key and feature owners.
local function build_input_owners(world)
	local no = world.refuse
	local function did(name) world.log[#world.log + 1] = name end
	world.keyboard = {
		is_started = function() return world.keyboard_started end,
		get_configuration_intent = function() return copy(world.assignments), copy(world.claims) end,
		get_assignments = function() return world.expected end,
		apply_configuration = function(configuration, claims)
			did("keyboard.apply")
			if no.keyboard_apply then return false end
			world.assignments = copy(configuration.shortcuts.keyboard)
			world.claims = copy(claims)
			for key, value in pairs(world.assignments) do world.expected[key] = value end
			return true
		end,
		get_action = function(id)
			if no.keyboard_lost and id == "primary_a" then return "lost" end
			if id == "physical_1" then return world.assignments[id] or "none" end
			return world.assignments[id] or world.expected_after[id]
		end,
		physical_slot_descriptor = function(name)
			if name == "physical_1" then return { key = name } end
			return nil
		end,
		get_owned_config_paths = function() return world.owned end,
	}
	world.taps = {
		ensure_loaded = function(assignable)
			assert(assignable == world.gestures.is_assignable, "tap keys load against the gesture registry")
			world.taps_loaded = true
		end,
		keys = function() return world.taps_loaded and { { id = "number_row_left" } } or {} end,
		get_action = function(id)
			if no.tap_lost and world.taps_applied then return "lost" end
			return world.taps_actions[id]
		end,
		apply_configuration = function(configuration, assignable)
			did("taps.apply")
			assert(assignable == world.gestures.is_assignable, "tap keys apply against the gesture registry")
			if no.taps_apply then return false end
			world.taps_actions, world.taps_applied = copy(configuration.shortcuts.tap_keys), true
			return true
		end,
	}
	world.shortcuts = {
		pause_bindings = function(reason)
			did("pause")
			world.paused_reason = reason
			if not no.bindings_stay then world.bindings_started = false end
			if not no.keyboard_stays then world.keyboard_started = false end
			return not no.pause
		end,
		has_bindings_pause_debt = function() return world.pause_debt end,
		resume_bindings = function(reason, configuration, claims)
			did("resume")
			world.resumed = { reason = reason, configuration = configuration, claims = claims }
			world.bindings_started = not no.bindings_down
			world.keyboard_started = not no.keyboard_down
			return not no.resume
		end,
	}
end

--- The options a menu hands the scope.
local function options_of(world)
	return {
		path = "config.toml", shortcuts = world.shortcuts, bindings = world.bindings,
		keyboard = world.keyboard, tap_keys = world.taps, script_control = world.script,
		gestures = world.gestures, state = world.state,
		idle = function() return world.idle end,
		start_script_control = function()
			world.started_script = world.started_script + 1
			if not world.refuse.script_down then world.script_started = true end
			return not world.refuse.start_script
		end,
	}
end

local function new_world()
	local world = {
		refuse = {}, log = {}, deferred = {}, prepared = {}, reloaded = 0, started_script = 0,
		idle = true, pause_pending = false, pause_debt = false,
		script_started = true, bindings_started = true, keyboard_started = true,
		script_actions = { script_altgr_enter = "open_url" }, chords = true,
		enabled = { ctrl_g = true, ctrl_h = false, fixed = true },
		url = "https://example.test", containers = { "containers" },
		assignments = { primary_a = "send_text" }, claims = { primary_a = true },
		expected = { primary_a = "send_text" }, expected_after = {},
		taps_actions = { number_row_left = "send_text" }, owned = { "shortcuts.keyboard.primary_a" },
		personal_initialised = false,
		state = {
			shortcuts = true, chatgpt_url = "https://example.test", shortcut_keys = {},
			script_control_enabled = true, personal_shortcuts = {},
			script_control_shortcuts = { script_altgr_enter = "open_url" },
			caps_word_idle = 1, caps_word_terminators = { "." }, caps_word_pointer = { click = true },
			caps_word_keys = { arrows = true },
		},
		caps = { applied = {}, running = { caps_word_idle = 5, caps_word_terminators = { "." },
			caps_word_pointer = { click = true }, caps_word_keys = { arrows = true } } },
	}
	world.assignable = function(value) return value == "open_url" or value == "send_text" end
	world.gestures = { is_assignable = function(value) return world.assignable(value) end }
	return world
end

local function install(world)
	package.loaded["menu.engine.manifest_reader"] = {
		has_default = function(path) return DEFAULTED[path] == true end,
		default_for = function(path)
			local value = "default of " .. path
			local slot = path:match("^shortcuts%.keyboard%.(.+)$")
			if slot then world.expected_after[slot] = value end
			return value
		end,
	}
	package.loaded["settings.engine.preferences.preferences"] = {
		SHORTCUT_CONTAINERS = world.containers,
		flat_key_for = function(path)
			if path == "shortcuts.caps_word.idle_timeout_seconds" then return "caps_word_idle" end
			return nil
		end,
		prepare_shortcut_updates = function(source, rows, containers)
			world.prepared[#world.prepared + 1] = { source = source, rows = rows, containers = containers }
			return rows
		end,
	}
	package.loaded["settings.engine.scope.preferences_scope"] = { new = function(config) return config end }
	package.loaded["settings.ui.menu.scoped_preferences"] = { new = function(ports) return ports end }
	package.loaded["keyboard.engine.capsword_auto_off"] = {
		IDLE_KEY = CAPS_KEYS[1], TERMINATORS_KEY = CAPS_KEYS[2],
		POINTER_KEY = CAPS_KEYS[3], KEYS_KEY = CAPS_KEYS[4],
		current_values = function() return copy(world.caps.running) end,
		apply_state = function(state)
			if world.caps.refuse then return false end
			world.caps.applied[#world.caps.applied + 1] = copy(state)
			return true
		end,
	}
	package.loaded["shortcuts.engine.personal_features"] = {
		PATH_PREFIX = "shortcuts.personal",
		is_initialised = function() return world.personal_initialised end,
		scope_paths = function() return { "shortcuts.personal.mine" } end,
	}
	package.loaded["shortcuts.engine.physical_slots"] = {
		is_namespace = function(name) return name:match("^physical_") ~= nil end,
	}
	package.loaded["shortcuts.engine.script_control"] = { BINDING_PREFIX = "script__" }
	package.loaded["shortcuts.engine.sequences"] = { reload = function() world.reloaded = world.reloaded + 1 end }
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, fn) world.deferred[#world.deferred + 1] = { delay = delay, fn = fn } end,
	}
end

--- Runs one case over a fresh scope module, fresh owners and its ports.
--- @param body function (world)
function M.run(body)
	helpers.with_fresh_modules(STUBBED, function()
		local world = new_world()
		install(world)
		build_owners(world)
		build_input_owners(world)
		world.options = function() return options_of(world) end
		world.ports = require("shortcuts.ui.menu.scope").new(options_of(world))
		body(world)
	end)
end

return M
