--- tests/support/keyboard/engine/tap_dance_rig.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rig (test support)
--- DESCRIPTION:
--- Generates the Karabiner rules of keys with a tap dance and plays them on the
--- pinned model (tests/support/karabiner_model.lua), for the suites
--- tests/unit/keyboard/engine/generator/test_tap_dance_*.lua.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")

M.TOKEN = "0123456789abcdef0123456789abcdef"
M.TERM_MS = 200

local FIELDS
helpers.with_fresh_modules({ "keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	M.Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
	FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields
end)

-- One digit per tap, one modifier per hold, so an emission names its slot.
local actions = { { id = "none", label = "None", karabiner_to = {} } }
for count = 1, FIELDS.max_count do
	actions[#actions + 1] = { id = "tap_" .. count, label = "Tap " .. count,
		karabiner_to = { { key_code = tostring(count) } } }
end
M.HOLD_KEYS = { "left_shift", "left_control", "left_option", "right_option", "right_control" }
for count = 1, FIELDS.max_count do
	actions[#actions + 1] = { id = "hold_" .. count, label = "Hold " .. count,
		karabiner_to = { { key_code = M.HOLD_KEYS[count] } } }
end
-- The pair shared_file.toml [tap_dance.superseded_by] names, typing the same digits.
actions[#actions + 1] = { id = "copy", label = "Copy", karabiner_to = { { key_code = "1" } } }
actions[#actions + 1] = { id = "cut", label = "Cut", karabiner_to = { { key_code = "2" } } }
actions[#actions + 1] = { id = "escape_tap", label = "Escape", karabiner_to = { { key_code = "escape" } } }
actions[#actions + 1] = { id = "layer", label = "Navigation", karabiner_to = {
	{ set_variable = { name = "layer_active", value = 1 } },
}, karabiner_to_after_key_up = { { set_variable = { name = "layer_active", value = 0 } } } }

--- The actions of the corpus's dances, for a suite that lays them over the shipped
--- ones: an emission names its slot, whatever else the rule file holds.
M.ACTIONS = {}
for _, action in ipairs(actions) do
	if action.id:match("^tap_%d$") or action.id:match("^hold_%d$") or action.id == "copy" or action.id == "cut" then
		M.ACTIONS[#M.ACTIONS + 1] = action
	end
end

local function key_def(key)
	return { id = key, label = key, from = { key_code = key, modifiers = { optional = { "any" } } } }
end

--- Generates the rules of some keys and starts the model on them.
--- @param config table Key id → binding, as config.lua hands it.
--- @param order table Key ids in catalogue order.
--- @param lone_ms number|nil The lone modifier tap window.
--- @param pair table|nil { first, second, tap = action id }, one key combination.
--- @return table engine
function M.engine_of(config, order, lone_ms, pair)
	local definitions = {}
	for _, key in ipairs(order) do definitions[#definitions + 1] = key_def(key) end
	local built, err = M.Generator.build_karabiner_json({
		tap_hold_config = config, mod_combos_config = pair and { pair = { combo = "none", tap = pair.tap, hold = "none" } } or {},
		tap_hold_timeout_ms = M.TERM_MS,
		simultaneous_threshold_ms = 100, combo_symmetric = false, lone_modifier_tap_max_ms = lone_ms or 0,
	}, actions, definitions, pair and { { id = "pair", label = "Pair", from = { simultaneous = {
		{ key_code = pair[1] }, { key_code = pair[2] } }, modifiers = { optional = { "any" } } } } } or {}, {}, helpers.driver_root() .. "keyboard/data/", M.TOKEN)
	helpers.assert_nil(err)
	return Model.new(built.profiles[1].complex_modifications.rules, {
		variables = { [M.Generator.mode_variable_name(M.TOKEN)] = 1 },
	})
end

--- What an application reads: each key with the modifiers held under it.
--- @param engine table
--- @return table
function M.typed(engine)
	local out = {}
	local marker = require("platform.input.keycodes.core").CONTEXT_MENU_KARABINER_NAME
	for _, event in ipairs(engine:emissions()) do
		if event.key_code and not Model.MODIFIER_KEY_CODES[event.key_code] and event.key_code ~= "vk_none"
			and event.key_code ~= marker and not event.key_code:match("^f%d+$") then
			local flags = {}
			for flag in pairs(event.flags) do flags[#flags + 1] = flag end
			table.sort(flags)
			out[#out + 1] = event.key_code .. (#flags > 0 and "+" .. table.concat(flags, "+") or "")
		end
	end
	return out
end

--- Releases a key as Karabiner judges it: a lone tap only within its timeout.
--- @param engine table
--- @param key string
--- @param manipulator table|nil The one that took the press.
--- @param held_ms number
function M.release(engine, key, manipulator, held_ms)
	local parameters = manipulator and manipulator.parameters or {}
	local timeout = parameters["basic.to_if_alone_timeout_milliseconds"] or M.TERM_MS
	engine:up(key, held_ms < timeout)
end

--- Presses and releases a key, `held_ms` later.
function M.tap(engine, key, held_ms)
	local taken = engine:down(key)
	engine:advance(held_ms)
	M.release(engine, key, taken, held_ms)
end

return M
