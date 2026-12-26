--- tests/support/keyboard/navigation_inventory_fixture.lua

--- ==============================================================================
--- MODULE: Navigation Inventory Fixture
--- DESCRIPTION:
--- The remap facts one compilation of the navigation layer rests on, all in
--- memory: the live settings, the file they came from, the key and action
--- catalogues and the layer's own observation. A test changes one of them and
--- asks whether the captured input codes still stand.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Settings = require("tests.support.keyboard.settings_edit_fixture")

local M = {}

M.clone, M.upvalue = Settings.clone, Settings.upvalue
M.CODES = { 38, 5 }

--- Settings whose left Shift enters the navigation layer.
local function live_settings()
	return {
		enabled = true, tap_holds_enabled = true, key_combinations_enabled = true, mod_combos_enabled = true,
		combo_symmetric = false, runtime = "shared",
		tap_hold_config = { left_shift = { tap = "copy", hold = "layer", timeout_ms = 200 } },
		mod_combos_config = { left_pair = { tap = "copy", hold = "none", combo = "none" } },
	}
end

--- The catalogues the compiler reads; "layer" is the action entering the layer.
local function catalogues(remap)
	remap.TAP_HOLD_KEYS = { { id = "left_shift", from = { key_code = "left_shift" } }, { id = "right_command" } }
	remap.MOD_COMBOS = { { id = "left_pair", from = { key_code = "tab" } }, { id = "right_pair", menu_hidden = false } }
	remap.NON_CANONICAL_COMBOS = { right_pair = true, left_pair = false }
	remap.AVAILABLE_ACTIONS = {
		{ id = "none" },
		{ id = "copy", karabiner_to = { { key_code = "c" }, { set_variable = { name = "other", value = 1 } } } },
		{ id = "layer", karabiner_to = { { set_variable = { name = "layer_active", value = 1 } }, { key_code = "f20" } } },
		{ id = "leave", karabiner_to = { { set_variable = { name = "layer_active", value = 0 } } } },
	}
end

--- Runs a body over an inventory whose every source is in memory.
--- @param body function Receives the desk.
function M.with_inventory(body)
	Settings.with_desk(function(settings_desk)
		local remap = settings_desk.remap
		local _, ports = M.upvalue(settings_desk.real_regenerate, "NavigationInventory")
		local state_index, live = M.upvalue(remap.is_running, "_state")
		local _, epoch = M.upvalue(settings_desk.real_regenerate, "_lifecycle_epoch")
		local desk = { remap = remap, ports = ports, epoch = epoch, state = live, layer = { "layer" }, seen = {},
			force = settings_desk.force, config = settings_desk.config, files = settings_desk.file_system,
			nav_module = package.loaded["keyboard.engine.layers.nav_layer"] }
		for name in pairs(live) do live[name] = nil end
		for name, value in pairs(live_settings()) do live[name] = value end
		live.nav_layer = desk.layer
		catalogues(remap)

		desk.path = Settings.SETTINGS
		desk.source = { status = "ok", content = Settings.SOURCE }
		desk.nav = { current = true, sealed = true }
		-- Each port answers what the desk holds; a hook runs before its answer.
		local function port(name, answer)
			return function(...)
				if desk.hooks[name] then desk.hooks[name](desk) end
				return answer(...)
			end
		end
		desk.hooks = {}
		package.loaded["settings.engine.paths"].get = port("path", function() return desk.path end)
		ports.config = port("config", function(_, _, path)
			if desk.loaded then return desk.loaded(path) end
			return live, desk.source.status, { path = path, status = desk.source.status, content = desk.source.content }
		end)
		ports.read = port("read", function() return desk.source.content, desk.source.status end)
		ports.observe = port("observe", function(layer, observation)
			desk.observed = { layer, observation }
			if desk.observation then return desk.observation() end
			return { codes = Settings.clone(M.CODES), current = port("current", function() return desk.nav.current end),
				sealed = port("sealed", function() return desk.nav.sealed end) }
		end)
		ports.save, ports.write, ports.load = desk.config.save_user_config, desk.files.write_if_unchanged, desk.nav_module.load
		desk.config.load_user_config, desk.files.read_with_status = ports.config, ports.read
		local original_observe = desk.nav_module.capture_configured_inputs
		desk.nav_module.capture_configured_inputs = ports.observe

		--- Prepares the facts of one compilation.
		function desk.prepare() return ports.prepare(desk.layer, "observation", desk.epoch) end
		--- Prepares and settles one successful compilation, and captures it.
		function desk.capture()
			local frame = desk.prepare()
			ports.settle(frame, true)
			return remap.capture_configured_navigation_inventory()
		end
		--- Puts another settings table in force.
		function desk.replace_state(value) debug.setupvalue(remap.is_running, state_index, value) end

		local called, detail = xpcall(body, debug.traceback, desk)
		desk.nav_module.capture_configured_inputs = original_observe
		if not called then error(detail, 0) end
	end, { seed = false })
end

--- Sets one field and returns what puts it back; a raw write, so a metatable
--- set on the same table changes nothing here.
function M.set(target, field, value)
	local before = rawget(target, field)
	rawset(target, field, value)
	return function() rawset(target, field, before) end
end

--- Gives a table a metatable and returns what removes it.
function M.meta(target)
	setmetatable(target, {})
	return function() setmetatable(target, nil) end
end

--- Every value of a set of facts that must refuse a compilation's inventory.
--- @param cases table Name -> function(desk) making the change, returning its inverse.
function M.assert_each_refuses(cases)
	M.with_inventory(function(desk)
		for name, change in pairs(cases) do
			local put_back = change(desk)
			helpers.assert_nil(desk.prepare(), name)
			helpers.assert_nil(desk.remap.capture_configured_navigation_inventory(), name)
			put_back()
			helpers.assert_type(desk.capture(), "table", name .. " was the only obstacle")
		end
	end)
end

--- Every change after a capture that must retire it, for as long as it lasts.
--- @param cases table Name -> function(desk) making the change, returning its inverse.
function M.assert_each_retires(cases)
	M.with_inventory(function(desk)
		for name, change in pairs(cases) do
			local inventory = desk.capture()
			helpers.assert_eq(inventory.current(), true, name)
			local put_back = change(desk)
			helpers.assert_eq(inventory.current(), false, name)
			put_back()
			helpers.assert_eq(inventory.current(), true, name .. " was the only change")
		end
	end)
end

return M
