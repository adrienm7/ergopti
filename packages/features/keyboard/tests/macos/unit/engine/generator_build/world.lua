--- tests/unit/keyboard/engine/generator_build/world.lua

--- ==============================================================================
--- MODULE: A Small Keyboard for the Built Karabiner Graph
--- DESCRIPTION:
--- Loads the real generator over a few made-up keys, actions and rule files, and
--- writes the graph it builds as short lines a test states in full.
---
--- FEATURES & RATIONALE:
--- 1. Lossless Lines: a field the notation has no short form for is printed raw,
---    so a rule that gains, loses or changes anything changes its line.
--- 2. Gates Checked Once: the lease gate every deployed manipulator ends with is
---    verified and left out of the line; a missing or wrong one prints as
---    `UNGATED`.
--- 3. Notation: `from [modifiers] if conditions -> to | alone: | up: | {rest}`,
---    where `a=1` sets or tests a variable, `@tab` is the held variable of Tab,
---    `log(a)` appends to the physical key ledger, `[shift?]` lets a modifier
---    through, `[shift!]` requires it, and `later:` is Karabiner's delayed action,
---    `interrupted:` what it does when another key comes first.
---    `BARE` marks a variable without this generation, as the older releases had.
--- ==============================================================================

local helpers       = require("tests.helpers")
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")
local Json          = require("core.text.engine.json")

local M = {}

M.TOKEN    = "0123456789abcdef0123456789abcdef"
M.DATA_DIR = "/keyboard/data/"

local LEDGER = "/config/metrics/karabiner_kc.log"

-- The Karabiner names of the codes the generator looks up.
local KEY_NAMES = { [64] = "f17", [105] = "f13", [107] = "f14", [113] = "f15", [79] = "f18", [80] = "f19", [90] = "f20" }

-- The modules the generator is loaded afresh with.
local FRESH = {
	"core.fs.adapters.file_system", "settings.engine.paths", "platform.input.keycodes",
	"core.logger.engine.logger", "keyboard.engine.runtime.generator",
	"keyboard.engine.layers.script_chord_rules", "keyboard.engine.runtime.config",
	"keyboard.engine.runtime.relayed_actions",
	"layouts.engine.registry.registry",
}

--- The actions a test's keys and pairs can be given.
--- @return table actions Fresh catalogue.
function M.actions()
	return {
		{ id = "none", label = "Nothing", karabiner_to = {} },
		{ id = "tab", label = "Tab", karabiner_to = { { key_code = "tab" } } },
		{ id = "escape", label = "Escape", karabiner_to = { { key_code = "escape" } } },
		{ id = "backspace", label = "Backspace", karabiner_to = { { key_code = "delete_or_backspace" } } },
		{ id = "cmd", label = "Cmd", karabiner_to = { { key_code = "left_command" } } },
		{ id = "shift", label = "Shift", karabiner_to = { { key_code = "left_shift" } } },
		{ id = "fn", label = "Fn", karabiner_to = { { key_code = "fn" } } },
		{ id = "cmd_shift", label = "Cmd Shift",
			karabiner_to = { { key_code = "left_command", modifiers = { "left_shift" } } } },
		{ id = "cmd_locked", label = "Cmd Locked",
			karabiner_to = { { key_code = "left_command", modifiers = { "caps_lock" } } } },
		{ id = "altgr", label = "AltGr", karabiner_to = { { key_code = "right_option" } } },
		{ id = "copy", label = "Copy", karabiner_to = { { key_code = "c", modifiers = { "left_command" } } } },
		{ id = "open", label = "Open", karabiner_to = { { shell_command = "open" } },
			karabiner_to_after_key_up = { { shell_command = "close" } } },
		{ id = "layer", label = "Layer",
			karabiner_to = { { set_variable = { name = "layer_active", value = 1 } } },
			karabiner_to_after_key_up = { { set_variable = { name = "layer_active", value = 0 } } } },
		{ id = "layer_cmd", label = "Layer Cmd",
			karabiner_to = { { set_variable = { name = "layer_active", value = 1 } }, { key_code = "left_command" } },
			karabiner_to_after_key_up = { { set_variable = { name = "layer_active", value = 0 } } } },
		{ id = "guarded", label = "Guarded", karabiner_to = { { key_code = "g" } },
			karabiner_rule_conditions = { { type = "variable_unless", name = "capsword", value = 1 } } },
		{ id = "trigger", label = "Trigger", exact_modifiers = true, karabiner_to = { { key_code = "f17" } } },
		{ id = "sticky_shift", label = "One-shot Shift",
			karabiner_to = { { sticky_modifier = { left_shift = "toggle" } } } },
	}
end

--- One tap-hold key.
--- @param key_code string Its physical key, also its id.
--- @param label string Its name.
--- @return table key_def
function M.key(key_code, label)
	return { id = key_code, label = label, from = { key_code = key_code, modifiers = { optional = { "any" } } } }
end

--- One key pair, its first key listed first.
--- @param id string Pair id, also its label.
--- @param k1 string First key.
--- @param k2 string Second key.
--- @param options table|nil simultaneous_options; the first key goes down first by default.
--- @return table combo_def
function M.pair(id, k1, k2, options)
	return { id = id, label = id, from = { simultaneous = { { key_code = k1 }, { key_code = k2 } },
		simultaneous_options = options or { key_down_order = "strict" } } }
end

--- The rule files beside the catalogue.
--- @return table files Name -> decoded content.
function M.files()
	return {
		["capsword.json"] = { description = "CapsWord", manipulators = { { type = "basic",
			from = { key_code = "caps_lock" },
			conditions = { { type = "variable_if", name = "capsword", value = 1 } },
			to = { { set_variable = { name = "capsword", value = 0 } } } }, { type = "basic",
			from = { key_code = "caps_lock", modifiers = { mandatory = { "right_option" } } },
			to = { { set_variable = { name = "capsword", value = 1 } } } } } },
		["combos.json"] = { description = "Remaps", manipulators = { { type = "basic",
			from = { key_code = "z", modifiers = { mandatory = { "left_option" } } },
			to = { { key_code = "o" } } } } },
		["legacy_layer_keys.json"] = { description = "Old layer", manipulators = { { type = "basic",
			from = { key_code = "j" }, to = { { key_code = "left_arrow" } } } } },
	}
end

--- The settings of a user who set nothing.
--- @param overrides table|nil Field -> value; `M.ABSENT` removes a field.
--- @return table state
function M.state(overrides)
	local state = {
		tap_hold_config = {}, mod_combos_config = {}, tap_hold_timeout_ms = 200,
		simultaneous_threshold_ms = 100, combo_symmetric = false,
		virtual_keyboard_type = "ansi", virtual_keyboard_product = "ansi",
		control_signals_heard = false, script_chords = { normal = {}, paused = {} },
	}
	for field, value in pairs(overrides or {}) do
		if value == M.ABSENT then state[field] = nil else state[field] = value end
	end
	return state
end

--- Stands for a field a state does not have.
M.ABSENT = {}





-- ========================
-- ========================
-- ======= 1/ Lines =======
-- ========================
-- ========================

--- Sorted `key=value` text of any value.
--- @param value any
--- @return string
local function raw(value)
	if type(value) == "string" then return string.format("%q", value) end
	if type(value) ~= "table" then return tostring(value) end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = key end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, key in ipairs(keys) do
		parts[#parts + 1] = type(key) == "number" and raw(value[key]) or tostring(key) .. "=" .. raw(value[key])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

--- The fields a short form did not take, printed raw.
--- @param value table
--- @param taken table Field -> true.
--- @return string
local function rest(value, taken)
	local left = {}
	for key, item in pairs(value) do
		if not taken[key] then left[key] = item end
	end
	return next(left) and " " .. raw(left) or ""
end

--- A variable without the generation its deployed name ends with.
--- @param name string
--- @return string
local function variable(name)
	local logical, token = LeaseContract.parse_runtime_variable_name(name)
	local text = token == M.TOKEN and logical or "BARE " .. name
	return (text:gsub("ke_held_", "@"))
end

--- One condition.
--- @param condition table
--- @return string
local function condition_line(condition)
	local text = raw(condition)
	if condition.type == "variable_if" then text = variable(condition.name) .. "=" .. tostring(condition.value) end
	if condition.type == "variable_unless" then
		text = "not " .. variable(condition.name) .. "=" .. tostring(condition.value)
	end
	if condition.type:find("^variable") then text = text .. rest(condition, { type = true, name = true, value = true }) end
	return text
end

--- Conditions, joined.
--- @param conditions table|nil
--- @return string
local function conditions_line(conditions)
	if conditions == nil or #conditions == 0 then return "" end
	local parts = {}
	for index, condition in ipairs(conditions) do parts[index] = condition_line(condition) end
	return " if " .. table.concat(parts, " & ")
end

--- One event Karabiner sends.
--- @param event table
--- @return string
local function event_line(event)
	local text, taken = "", { conditions = true }
	if event.set_variable then
		text = variable(event.set_variable.name) .. "=" .. tostring(event.set_variable.value)
			.. rest(event.set_variable, { name = true, value = true })
		taken.set_variable = true
	elseif event.shell_command then
		local key, path = event.shell_command:match("^echo '(.-)' >> '(.-)'$")
		text = path == LEDGER and "log(" .. key .. ")" or "run(" .. event.shell_command .. ")"
		taken.shell_command = true
	elseif event.key_code then
		local held = type(event.modifiers) == "table" and event.modifiers or nil
		text = (held and table.concat(held, "+") .. "+" or "") .. event.key_code
		taken.key_code, taken.modifiers = true, held ~= nil
	end
	return text .. rest(event, taken) .. conditions_line(event.conditions)
end

--- Events, joined.
--- @param events table
--- @return string
local function events_line(events)
	local parts = {}
	for index, event in ipairs(events) do parts[index] = event_line(event) end
	return table.concat(parts, ", ")
end

--- What presses a manipulator.
--- @param from table
--- @return string
local function from_line(from)
	local keys = {}
	for index, key in ipairs(from.simultaneous or { { key_code = from.key_code } }) do
		keys[index] = tostring(key.key_code) .. rest(key, { key_code = true })
	end
	local marks = {}
	local modifiers = from.modifiers or {}
	for _, name in ipairs(modifiers.mandatory or {}) do marks[#marks + 1] = name .. "!" end
	for _, name in ipairs(modifiers.optional or {}) do marks[#marks + 1] = name .. "?" end
	local options = from.simultaneous_options
	local text = table.concat(keys, "+") .. (#marks > 0 and " [" .. table.concat(marks, " ") .. "]" or "")
	if options then
		text = text .. " " .. tostring(options.key_down_order) .. (options.key_up_when and "/" .. options.key_up_when or "")
			.. rest(options, { key_down_order = true, key_up_when = true, to_after_key_up = true })
			.. " after: " .. events_line(options.to_after_key_up or {})
	end
	return text .. rest(from, { key_code = true, simultaneous = true, simultaneous_options = true, modifiers = true })
end

--- Conditions, once the lease gate they must end with is checked and removed.
--- @param all table|nil
--- @param mode number|nil The mode the gate must require; nil for a graph without gates.
--- @return string
local function own_conditions(all, mode)
	local conditions = {}
	for index, condition in ipairs(all or {}) do conditions[index] = condition end
	if mode == nil then return conditions_line(conditions) end
	local revoked, active = table.remove(conditions), table.remove(conditions)
	local gated = helpers.deep_equal(active, { type = "variable_if", name = "ergopti_mode_" .. M.TOKEN, value = mode })
		and helpers.deep_equal(revoked, { type = "variable_if", name = "ergopti_revoked_" .. M.TOKEN, value = 0 })
	return conditions_line(conditions) .. (gated and "" or " UNGATED")
end

--- The hold a key's own delay starts, each event of which asks the lease again.
--- @param events table
--- @param mode number|nil
--- @return string
local function held_line(events, mode)
	local parts = {}
	for index, event in ipairs(events) do
		local bare = {}
		for field, value in pairs(event) do bare[field] = field ~= "conditions" and value or nil end
		parts[index] = events_line({ bare }) .. own_conditions(event.conditions, mode)
	end
	return table.concat(parts, ", ")
end

--- One manipulator.
--- @param manipulator table
--- @param mode number|nil Its lease mode.
--- @return string
local function manipulator_line(manipulator, mode)
	local text = from_line(manipulator.from) .. own_conditions(manipulator.conditions, mode)
		.. " -> " .. events_line(manipulator.to or {})
	if manipulator.to_if_alone then text = text .. " | alone: " .. events_line(manipulator.to_if_alone) end
	if manipulator.to_after_key_up then text = text .. " | up: " .. events_line(manipulator.to_after_key_up) end
	local delayed = manipulator.to_delayed_action
	if delayed then
		if delayed.to_if_invoked then text = text .. " | later: " .. events_line(delayed.to_if_invoked) end
		if delayed.to_if_canceled then text = text .. " | interrupted: " .. events_line(delayed.to_if_canceled) end
		text = text .. rest(delayed, { to_if_invoked = true, to_if_canceled = true })
	end
	if manipulator.to_if_held_down then text = text .. " | held: " .. held_line(manipulator.to_if_held_down, mode) end
	local parameters = manipulator.parameters
	if parameters then
		local names = {}
		for name in pairs(parameters) do names[#names + 1] = name end
		table.sort(names)
		for _, name in ipairs(names) do
			local short = name:gsub("^basic%.", ""):gsub("_milliseconds$", ""):gsub("^to_if_alone_timeout$", "tap")
				:gsub("^simultaneous_threshold$", "together"):gsub("^to_delayed_action_delay$", "delay")
				:gsub("^to_if_held_down_threshold$", "hold")
			text = text .. " | " .. short .. "=" .. tostring(parameters[name])
		end
	end
	return (manipulator.type == "basic" and "" or tostring(manipulator.type) .. " ") .. text
		.. rest(manipulator, { type = true, from = true, conditions = true, to = true, to_if_alone = true,
			to_after_key_up = true, to_delayed_action = true, to_if_held_down = true, parameters = true })
end

--- The lines of a rule: its description, then its manipulators.
--- @param rule table
--- @param raw_graph boolean|nil Whether the graph is one older releases deployed, without gates.
--- @return string
function M.rule_lines(rule, raw_graph)
	local _, mode = LeaseContract.parse_managed_description(rule.description)
	local description = rule.description
	if mode then description = description:sub(#LeaseContract.managed_description_prefix(M.TOKEN, mode) + 1) end
	if not raw_graph and mode == nil then description = "UNTAGGED " .. description end
	if mode == "pause" then description = "paused / " .. description end
	local gate = nil
	if not raw_graph then gate = mode == "pause" and 2 or 1 end
	local lines = { description .. rest(rule, { description = true, manipulators = true }) }
	for _, manipulator in ipairs(rule.manipulators) do
		lines[#lines + 1] = "  " .. manipulator_line(manipulator, gate)
	end
	return table.concat(lines, "\n")
end

--- The lines of every rule.
--- @param rules table
--- @param raw_graph boolean|nil See M.rule_lines.
--- @return table lines One text per rule.
function M.lines(rules, raw_graph)
	local lines = {}
	for index, rule in ipairs(rules) do lines[index] = M.rule_lines(rule, raw_graph) end
	return lines
end





-- ========================
-- ========================
-- ======= 2/ Build =======
-- ========================
-- ========================

--- A logger that keeps what it is told, formatted.
--- @param logs table Receives "level: message".
--- @return table logger
local function recording_logger(logs)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module_name, format, ...)
			logs[#logs + 1] = string.format("%s %s: " .. format, level, module_name, ...)
		end
	end
	return logger
end

--- Runs a callback with a generator loaded over the made-up keyboard.
--- @param callback function fn(world): `world.Generator`, `world.logs`, `world.files`
---   and `world.build(options)`; options are state, actions, keys, pairs, non_canonical
---   and token, and the result is { config, err, legacy, context, rules }.
function M.with(callback)
	helpers.with_fresh_modules(FRESH, function()
		local world = { logs = {}, files = M.files() }
		package.loaded["core.logger.engine.logger"] = recording_logger(world.logs)
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/config" end }
		package.loaded["platform.input.keycodes"] = setmetatable({
			to_name = function(code) return assert(KEY_NAMES[code], "no name for keycode " .. tostring(code)) end,
		}, { __index = require("platform.input.keycodes.core") })
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				local file = world.files[path:gsub("^" .. M.DATA_DIR, "")]
				return file and Json.encode(file)
			end,
			read_with_status = function() return nil, "absent" end,
		}
		package.loaded["layouts.engine.registry.registry"] =
			require("tests.support.active_layout_registry_fixture").new("ergopti", "iso")
		world.Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
		function world.build(options)
			local token = options.token
			if token == nil then token = M.TOKEN end
			local config, err, legacy, context = world.Generator.build_karabiner_json(
				options.state or M.state(), options.actions or M.actions(), options.keys or {},
				options.pairs or {}, options.non_canonical or {}, M.DATA_DIR, token)
			return { config = config, err = err, legacy = legacy, context = context,
				rules = config and config.profiles[1].complex_modifications.rules }
		end
		callback(world)
	end)
end

--- Builds a graph and gives its rules as lines, without the rule files' own.
--- @param options table See M.with.
--- @return table lines
function M.built(options)
	local lines
	M.with(function(world)
		local built = world.build(options)
		assert(built.rules, tostring(built.err))
		lines = {}
		for _, line in ipairs(M.lines(built.rules)) do
			if not line:find("^CapsWord\n") and not line:find("^Remaps\n") then lines[#lines + 1] = line end
		end
	end)
	return lines
end

--- The lines of the rules whose description starts with a name.
--- @param options table See M.with.
--- @param name string
--- @return table lines
function M.rules_named(options, name)
	local named = {}
	for _, line in ipairs(M.built(options)) do
		if line:sub(1, #name) == name then named[#named + 1] = line end
	end
	return named
end

--- Checks lines against the expected ones and shows both in full when they differ.
--- @param actual table Lines.
--- @param expected table Lines.
function M.expect(actual, expected)
	helpers.assert_eq(table.concat(actual, "\n"), table.concat(expected, "\n"))
end

return M
