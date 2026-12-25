--- tests/support/menu/ui/global_reset_world_mut.lua

--- ==============================================================================
--- MODULE: Factory Reset World
--- DESCRIPTION:
--- A small driver whose every reset port journals its call, mutates observable
--- state and can be told to refuse. Tests compare the whole journal and state,
--- so an inverse that is skipped, repeated or reordered is a difference.
--- ==============================================================================

local M = {}

local World = require("tests.support.menu.ui.transaction_world_mut")
local helpers = require("tests.helpers")

local MODULE = "menu.ui.transactions.global_actions_transaction"
local SLOTS = { slots = { { id = "enter" }, { id = "escape" } } }

--- Copies plain data.
local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end
M.copy = copy

--- Acts on nothing.
local function none() end

--- Creates the port body that journals one call, then answers by its script or
--- acts and accepts.
local function caller(world)
	return function(entry, act, default)
		world.journal[#world.journal + 1] = entry
		local script = world.script[entry]
		if script and not script.always then world.script[entry] = nil end
		if script == nil or script.act then act() end
		if script == nil then
			if default ~= nil then return default end
			return true
		end
		if script.hook then script.hook() end
		if script.raise ~= nil then error(script.raise, 0) end
		if script.default then return default end
		return script.value
	end
end

--- Adds the native settings store.
local function add_settings(world, ports)
	local live, call = world.live, world.call
	ports.settings = {
		get = function(key) return call("get:" .. key, none, live.settings[key]) end,
		set = function(key, value)
			call("set:" .. key .. "=" .. helpers.inspect(value), function() live.settings[key] = value end)
		end,
		get_keys = function()
			local keys = {}
			for key in pairs(live.settings) do keys[#keys + 1] = key end
			return call("keys", none, keys)
		end,
	}
end

--- Adds the file mover and the recovery journal.
local function add_files(world, ports)
	local live, call = world.live, world.call
	ports.file_mover = {
		capture = function(path) return call("file-capture:" .. path, none, { path = path }) end,
		move = function(entry) return call("file-move:" .. entry.path, function() live.files[entry.path] = "moved" end) end,
		restore = function(entry)
			return call("file-restore:" .. entry.path, function() live.files[entry.path] = "here" end)
		end,
	}
	ports.reset_journal = {
		prepare = function(self, entries)
			local paths = { tostring(self == world.deps.reset_journal) }
			for _, entry in ipairs(entries) do paths[#paths + 1] = entry.path end
			return call("recovery-prepare:" .. table.concat(paths, ","), function() live.recovery = "prepared" end)
		end,
		mark_commit = function() return call("recovery-commit", function() live.recovery = "commit" end) end,
		mark_prepared = function() return call("recovery-prepared", function() live.recovery = "prepared" end) end,
		clear = function() return call("recovery-clear", function() live.recovery = "none" end) end,
	}
end

--- Adds the gesture and shortcut runtimes.
local function add_bindings(world, ports)
	local live, call = world.live, world.call
	ports.gestures = {
		get_action = function(slot) return call("gesture?" .. slot, none, live.gestures[slot]) end,
		set_action = function(slot, action)
			return call("gesture!" .. slot .. "=" .. tostring(action), function() live.gestures[slot] = action end)
		end,
		enable_all = function() return call("gestures-on", function() live.gesture_master = "on" end) end,
		disable_all = function() return call("gestures-off", function() live.gesture_master = "off" end) end,
	}
	ports.shortcuts = {
		set_shortcut_action = function(slot, action)
			return call("script!" .. slot .. "=" .. tostring(action), function() live.script[slot] = action end)
		end,
		get_keyboard_action = function(slot)
			if world.keyboard_read then return world.keyboard_read(slot) end
			return live.keyboard[slot] or "none"
		end,
		set_keyboard_action = function(slot, action)
			return call("key!" .. slot .. "=" .. action, function() live.keyboard[slot] = action end)
		end,
		get_keyboard_assignments = function() return call("assignments", none, { alt_v = "paste" }) end,
	}
end

--- Adds the remap engine.
local function add_remap(world, ports)
	local live, call = world.live, world.call
	ports.karabiner = {
		snapshot_settings = function() return call("remap-snapshot", none, { profile = "old" }) end,
		reset_to_defaults = function(done)
			return call("remap-reset", function()
				live.karabiner = "default"
				if world.defer_reset then world.terminals.reset = done else done(true, "ready") end
			end)
		end,
		restore_settings = function(snapshot, done)
			return call("remap-restore:" .. snapshot.profile, function()
				live.karabiner = snapshot.profile
				if world.defer_restore then world.terminals.restore = done else done(true, "ready") end
			end)
		end,
	}
end

--- Builds a world. `world.script[entry]` replaces the reply of one journal
--- entry: { value, act, raise, hook, always }; it is consumed unless `always`.
--- @param world table|nil Overrides.
--- @return table world
function M.build(world)
	world = world or {}
	world.journal, world.script, world.synced = {}, world.script or {}, {}
	world.terminals = {}
	world.live = {
		state = world.state or { gestures = true, theme = { name = "dark" },
			script_control_shortcuts = { enter = "pause", escape = "quit" } },
		gestures = { left = "back", right = "forward" },
		script = { enter = "pause", escape = "quit" },
		keyboard = { alt_v = "paste", cmd_x = "cut" },
		settings = { keyboard_shortcut_cmd_x = "cut", llm_api_entries = { { id = "old" } }, llm_api_entry_id = "old" },
		files = { ["/a"] = "here", ["/b"] = "here" },
		karabiner = "old",
		recovery = "none",
		gesture_master = "untouched",
	}
	local live = world.live
	world.call = caller(world)
	local call = world.call
	world.deps = {
		state = live.state,
		capture_preferences = function() return call("capture", none, { theme = "dark", kept = { 1 } }) end,
		sync_runtime = function(preferences, restoring)
			world.synced[#world.synced + 1] = copy(preferences)
			return call("sync:" .. tostring(restoring), none)
		end,
		restore_state = function(state, snapshot)
			return call("restore-state:" .. tostring(rawequal(state, live.state)), function()
				for key in pairs(state) do state[key] = nil end
				for key, value in pairs(snapshot) do state[key] = copy(value) end
			end)
		end,
		request_reload = function(abort)
			world.abort = abort
			return call("reload", none)
		end,
		terminal_pending = function() return call("terminal?", none, false) end,
		reset_paths = { "/a", "/b" },
		gesture_slots = { "left", "right" },
		gesture_defaults = { left = "none", right = "tab" },
		script_defaults = { enter = "none", escape = "reload" },
	}
	for _, add in ipairs({ add_settings, add_files, add_bindings, add_remap }) do add(world, world.deps) end
	world.module, world.logs = World.load(MODULE, {
		["keyboard.engine.layers.script_chord_catalogue"] = { get = function() return SLOTS end },
	})
	world.initial = copy(live)
	function world.create()
		world.owner = world.module.create(world.deps)
		return world.owner
	end
	--- Empties both journals.
	function world.clear()
		World.take(world.journal)
		World.take(world.logs)
	end
	world.create()
	return world
end

return M
