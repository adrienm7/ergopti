--- tests/unit/keyboard/engine/generator_rules/rule_bench.lua

--- ==============================================================================
--- MODULE: Generated Rule Bench (test support)
--- DESCRIPTION:
--- Generates Karabiner rules from the few actions, keys and combinations a test
--- names, on data files held in memory, and hands them back readable: without
--- the lease tag, gates and variable suffixes every deployed rule carries.
---
--- FEATURES & RATIONALE:
--- 1. Every bench owns its generator, data files and log, so no state passes
---    from one test to the next.
--- 2. The real key codes, script chords and variable scoping are used: what a
---    test reads is what Karabiner is given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local TAG_LABEL = require("keyboard.adapters.karabiner.lease_contract").MANAGED_TAG_LABEL

local M = {}

M.TOKEN = "0123456789abcdef0123456789abcdef"
M.TAP_MS = 200
M.MODE_NAME = "ergopti_mode_" .. M.TOKEN
M.REVOKED_NAME = "ergopti_revoked_" .. M.TOKEN
-- The shortest press that is a tap (_shared/timing: tap_hold.tap_min_duration_ms).
local TAP_MIN_MS = 50
M.ALONE = "basic.to_if_alone_timeout_milliseconds"
M.HELD = "basic.to_if_held_down_threshold_milliseconds"
M.DELAYED = "basic.to_delayed_action_delay_milliseconds"
M.CHORD = "basic.simultaneous_threshold_milliseconds"

-- A folder the shell must quote, as a user's own can hold an apostrophe.
local CONFIG_DIR = "/Users/O'Brien/config"
local QUOTED_LOG = [['/Users/O'\''Brien/config/metrics/karabiner_kc.log']]
local DATA_DIR = "/bench/"
local CHORD_MS = 100

local FRESH = {
	"core.logger.engine.logger", "core.fs.adapters.file_system", "settings.engine.paths",
	"keyboard.engine.layers.script_chord_rules", "keyboard.engine.runtime.generator",
	"keyboard.engine.runtime.tap_dance_builder",
}

--- A copy sharing no table with its source.
local function copy_of(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, nested in pairs(value) do copy[key] = copy_of(nested) end
	return copy
end
M.copy_of = copy_of





-- ================================
-- ================================
-- ======= 1/ Written rules =======
-- ================================
-- ================================

--- A condition on a variable.
function M.when(name, value) return { type = "variable_if", name = name, value = value } end

--- A condition refusing one value of a variable.
function M.unless(name, value) return { type = "variable_unless", name = name, value = value } end

--- An event setting a variable, with conditions of its own when given.
function M.set(name, value, ...)
	local conditions = { ... }
	return { set_variable = { name = name, value = value }, conditions = #conditions > 0 and conditions or nil }
end

--- An event typing a key, with modifiers when given.
function M.key(key_code, ...)
	local modifiers = { ... }
	return { key_code = key_code, modifiers = #modifiers > 0 and modifiers or nil }
end

--- The line a key's press leaves for the heatmap.
function M.pressed(key_code) return { shell_command = "echo '" .. key_code .. "' >> " .. QUOTED_LOG } end

--- The line a key's release leaves for the heatmap.
function M.released(key_code) return { shell_command = "echo 'U:" .. key_code .. "' >> " .. QUOTED_LOG } end

-- The driver's signals: a command follows, a modifier hold follows, the layer
-- starts, the one-shot Shift is armed.
M.COMMAND = { key_code = "f20", ["repeat"] = false,
	modifiers = { "left_control", "left_option", "left_command", "left_shift" } }
M.HOLDS = { key_code = "application", ["repeat"] = false }
M.LAYER = { key_code = "f20", ["repeat"] = false }
M.ONE_SHOT = { key_code = "f20", ["repeat"] = false, modifiers = { "left_control", "left_option" } }

--- The expected manipulator of a key: held and logged from its press to its
--- release, with what the case adds.
--- @param key_code string
--- @param case table { conditions, down, up = events added at the press and at the release,
---   alone = events of the tap, ms = its own delay }
--- @return table manipulator
function M.tracked(key_code, case)
	local built = { type = "basic", from = { key_code = key_code }, conditions = case.conditions,
		to = { M.set("ke_held_" .. key_code, 1), M.pressed(key_code) },
		to_after_key_up = { M.set("ke_held_" .. key_code, 0), M.released(key_code) } }
	for _, event in ipairs(case.down or {}) do built.to[#built.to + 1] = event end
	for _, event in ipairs(case.up or {}) do built.to_after_key_up[#built.to_after_key_up + 1] = event end
	built.to_if_alone = case.alone
	built.parameters = case.ms and { [M.ALONE] = case.ms } or nil
	return built
end

--- The same as deployed: its tap is refused before the shortest tap.
--- @return table manipulator
function M.judged(key_code, case)
	local built, minimum = M.tracked(key_code, case), "ke_held_" .. key_code .. "_tap_min"
	table.insert(built.to, 1, M.set(minimum, 0))
	built.to_if_alone = copy_of(case.alone)
	for _, event in ipairs(built.to_if_alone) do event.conditions = { M.when(minimum, 1) } end
	built.to_delayed_action = { to_if_invoked = { M.set(minimum, 1) } }
	built.parameters = { [M.ALONE] = case.ms or M.TAP_MS, [M.DELAYED] = TAP_MIN_MS }
	return built
end

--- An action of the catalogue.
function M.action(id, events, fields)
	local action = { id = id, label = "<" .. id .. ">", karabiner_to = events }
	for name, value in pairs(fields or {}) do action[name] = value end
	return action
end

--- A tap-hold key of the catalogue.
function M.key_def(key_code, fields)
	local definition = { id = key_code, label = "[" .. key_code .. "]", from = { key_code = key_code } }
	for name, value in pairs(fields or {}) do definition[name] = value end
	return definition
end

--- A key combination of the catalogue.
function M.pair_def(id, first, second)
	return { id = id, label = "(" .. id .. ")",
		from = { simultaneous = { { key_code = first }, { key_code = second } } } }
end





-- ================================
-- ================================
-- ======= 2/ Reading rules =======
-- ================================
-- ================================

--- The bare name of a variable scoped to the lease.
local function bare(name)
	return type(name) == "string" and name:match("^ergopti_(.+)_" .. M.TOKEN .. "$") or name
end

--- Removes the two lease gates that end a condition list.
local function ungated(conditions)
	local count = #conditions
	helpers.assert_eq(conditions[count - 1].name, M.MODE_NAME, "the mode gate stands before the last")
	helpers.assert_eq(conditions[count].name, M.REVOKED_NAME, "the revocation gate is the last")
	conditions[count - 1], conditions[count] = nil, nil
	return conditions[1] ~= nil and conditions or nil
end

--- Renames every scoped variable of a graph to its bare name, in place.
local function unscope(value)
	if type(value) ~= "table" then return end
	value.name = bare(value.name)
	for _, nested in pairs(value) do unscope(nested) end
end

--- A deployed rule without what the lease adds to it.
--- @param rule table
--- @return table rule
local function plain_rule(rule)
	local copy = copy_of(rule)
	copy.description = copy.description:gsub("^%[" .. TAG_LABEL .. ":%x+:%a+%] ", "")
	for _, manipulator in ipairs(copy.manipulators) do
		manipulator.conditions = ungated(manipulator.conditions)
		for _, event in ipairs(manipulator.to_if_held_down or {}) do event.conditions = ungated(event.conditions) end
	end
	unscope(copy)
	return copy
end

--- A logger keeping each formatted line under its level.
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module, text, ...)
			lines[#lines + 1] = level .. " " .. module .. ": " .. string.format(text, ...)
		end
	end
	return logger
end





-- ============================
-- ============================
-- ======= 3/ The bench =======
-- ============================
-- ============================

local Bench = {}
Bench.__index = Bench

--- Creates a bench with a generator of its own.
--- @param files table|nil File name → content of the generator's data folder, a text or what its JSON holds.
--- @return table bench { Generator, Chords, lines }
function M.new(files)
	local bench = setmetatable({ files = files or {}, lines = {} }, Bench)
	helpers.with_fresh_modules(FRESH, function()
		package.loaded["core.logger.engine.logger"] = recording_logger(bench.lines)
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return CONFIG_DIR end }
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				local content = bench.files[path:sub(#DATA_DIR + 1)]
				return type(content) == "table" and Json.encode(content) or content
			end,
		}
		bench.Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
		bench.Chords = require("keyboard.engine.layers.script_chord_rules")
	end)
	return bench
end

--- Generates the graph of a request.
--- @param request table { actions, keys, pairs, taps = key id → binding,
---   slots = pair id → binding, state = other state fields, without = names of state fields to leave out,
---   non_canonical }
--- @return table|nil config, string|nil error, table|nil historical rules
function Bench:build(request)
	local state = {
		tap_hold_config = request.taps or {}, mod_combos_config = request.slots or {},
		tap_hold_timeout_ms = M.TAP_MS, simultaneous_threshold_ms = CHORD_MS, combo_symmetric = false,
		script_chords = { normal = {}, paused = {} },
	}
	for name, value in pairs(request.state or {}) do state[name] = value end
	for _, name in ipairs(request.without or {}) do state[name] = nil end
	local actions = { M.action("none", {}) }
	for _, action in ipairs(request.actions or {}) do actions[#actions + 1] = action end
	return self.Generator.build_karabiner_json(state, actions, request.keys or {}, request.pairs or {},
		request.non_canonical or {}, DATA_DIR, M.TOKEN)
end

--- The deployed rules of a request.
--- @return table rules, table historical
function Bench:deployed(request)
	local config, err, historical = self:build(request)
	helpers.assert_nil(err)
	return config.profiles[1].complex_modifications.rules, historical
end

--- The deployed rules of a request, readable (plain_rule).
--- @return table rules, table historical
function Bench:rules(request)
	local rules, historical = self:deployed(request)
	local plain = {}
	for index, rule in ipairs(rules) do plain[index] = plain_rule(rule) end
	return plain, historical
end

--- The lines logged so far that hold a text.
--- @param text string
--- @return table lines
function Bench:logged(text)
	local found = {}
	for _, line in ipairs(self.lines) do
		if line:find(text, 1, true) then found[#found + 1] = line end
	end
	return found
end

return M
