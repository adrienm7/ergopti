--- tests/support/keyboard/engine/home_row_karabiner.lua

--- ==============================================================================
--- MODULE: Home Row Rules In The Karabiner Model
--- DESCRIPTION:
--- Builds the Karabiner rules of one home row setting, as the generator orders
--- them, and spells what an application reads when keys are struck on them.
--- ==============================================================================

local helpers = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile = require("tests.support.source_file")
local Json = require("core.text.engine.json")
local Contract = require("tests.lua.keyboard.home_row_contract")
local HomeRowKeys = require("tap_hold.engine.home_row_keys")
local HomeRowRules = require("tap_hold.engine.home_row_rules")
local HomeRowSettings = require("tap_hold.engine.home_row_settings")

local M = {}

M.corpus = assert(Json.decode(SourceFile.read(helpers.shared("tests/corpus/home_row/vectors.json"))))
local physical = assert(Json.decode(SourceFile.read(helpers.shared("layouts/data/keycodes/physical_keys.json")))).keys

local NAME_OF_FLAG = { left_control = "ctrl", left_shift = "shift", left_option = "alt", left_command = "super" }
local ORDER = { "ctrl", "shift", "alt", "super" }
-- What only a host does to the machine: no key event, so no rule sees it.
local HOST_ONLY = { pointer = true, release_all = true, type_waiting = true, reconcile = true }
local SHIFT_KEY = "ShiftLeft"
-- Past every delay of the corpus.
local SETTLE_MS = 2000
-- Long after anything was typed.
local START_MS = 100000

--- How many cases of the corpus a key event decides, for the suites that replay them.
M.REPLAYED = 74

function M.code_of(key)
	return physical[key].karabiner.key_code
end

--- "ctrl+shift+j" for one keystroke.
function M.spell(modifiers, key)
	local parts = {}
	for _, name in ipairs(ORDER) do
		if modifiers[name] then parts[#parts + 1] = name end
	end
	parts[#parts + 1] = key
	return table.concat(parts, "+")
end

--- The rules of the corpus's settings with `over` laid on them.
function M.rules(over)
	local case = { id = "settings", settings = over }
	local settings, native = Contract.settings(M.corpus, case), {}
	for name, value in pairs(settings) do native[name] = value end
	for _, name in ipairs({ "keys", "hands", "flow", "one_shot" }) do
		native[name] = {}
		for key, value in pairs(settings[name]) do native[name][M.code_of(key)] = value end
	end
	native.escape, native.codes = M.code_of(settings.escape), {}
	for _, key in ipairs({ "KeyA", "KeyS", "KeyD", "KeyF", "KeyR", "KeyJ", "KeyK", "KeyL", "Semicolon", "KeyU", "Space",
		"ArrowLeft", "Escape" }) do native.codes[M.code_of(key)] = true end
	local built = HomeRowRules.build(native, "layer_active")
	local rules = {}
	for _, name in ipairs({ "on_layer", "keys", "typing" }) do rules[#rules + 1] = built[name] end
	return rules
end

--- The settings of a case as tap_hold.toml gives them, for a whole rule file.
--- @param case table One case of the corpus.
--- @return table settings What config.lua keeps in state.home_row.
--- @return number lone_tap_ms The shared lone tap window of the case.
function M.configured(case)
	local corpus_settings = Contract.settings(M.corpus, case)
	local one_shots = 0
	for _ in pairs(corpus_settings.one_shot) do one_shots = one_shots + 1 end
	local both = 0
	for _ in pairs(corpus_settings.keys) do both = both + 1 end
	local stored = { keys = corpus_settings.keys, enabled = corpus_settings.tap_hold, layer_one_shots = one_shots > 0,
		one_shot_hand = one_shots == both and "both" or "left" }
	for _, name in ipairs({ "opposite_hand", "hold_ms", "prior_idle_ms", "quick_tap_ms" }) do
		stored[name] = corpus_settings[name]
	end
	return HomeRowKeys.read({ [HomeRowSettings.SECTION] = stored }), corpus_settings.lone_tap_ms
end

--- The keystrokes an application read.
function M.strokes(engine)
	local strokes = {}
	for _, emission in ipairs(engine:emissions()) do
		local key = emission.key_code
		if key and not KarabinerModel.MODIFIER_KEY_CODES[key] and emission.phase ~= "lock" then
			local modifiers = {}
			for flag, name in pairs(NAME_OF_FLAG) do modifiers[name] = emission.flags[flag] end
			strokes[#strokes + 1] = M.spell(modifiers, key)
		end
	end
	return table.concat(strokes, " ")
end

--- The keystrokes a corpus case means, from what its machine lets out.
--- @param case table One case of the corpus.
--- @param layer_key function|nil layer_key(code) -> strokes: what the layer types for a
---   key the home row gives back while it is on; the key itself when nil.
--- @return string strokes
function M.expected(case, layer_key)
	local strokes, modifiers, on_layer = {}, {}, false
	for _, step in ipairs(case.steps) do
		if step[1]:match("^layer ") then on_layer = step[1] == "layer on" end
		for token in step[3]:gmatch("%S+") do
			local modifier = token:match("^%+(%a+)$")
			local released = token:match("^%-(%l+)%??$")
			if modifier then modifiers[modifier] = true
			elseif released then modifiers[released] = nil
			elseif token == SHIFT_KEY then modifiers.shift = true
			elseif token == "-" .. SHIFT_KEY then modifiers.shift = nil
			elseif not token:match("^[%-=]") then
				local code = M.code_of(token)
				local own = on_layer and layer_key and next(modifiers) == nil and layer_key(code)
				strokes[#strokes + 1] = own or M.spell(modifiers, code)
			end
		end
	end
	return table.concat(strokes, " ")
end

--- Whether a case turns the layer on.
--- @param case table One case of the corpus.
--- @return boolean
function M.on_layer(case)
	for _, step in ipairs(case.steps) do if step[1] == "layer on" then return true end end
	return false
end

--- What a case types on macOS: the corpus's own exception when it has one.
--- @param case table As M.expected's.
--- @param layer_key function|nil As M.expected's.
--- @return string strokes
function M.wanted(case, layer_key)
	return case.macos and table.concat(case.macos.strokes, " ") or M.expected(case, layer_key)
end

--- Runs a case on a running model.
--- @param case table As M.expected's.
--- @param engine table M.engine's, or a model of a whole file.
--- @param names table { layer = its variable, modifier = a modifier key no rule takes }.
--- @return string|nil strokes Nil when a step only a host sees is in it.
function M.replay(case, engine, names)
	local start = engine.now
	for _, step in ipairs(case.steps) do
		local op, argument = step[1]:match("^(%S+)%s*(%S*)$")
		if HOST_ONLY[op] then return nil end
		engine:advance(start + step[2] - engine.now)
		if op == "layer" then engine.variables[names.layer] = argument == "on" and 1 or 0
		elseif op == "modifier" and argument == "on" then engine:down(names.modifier)
		elseif op == "modifier" then engine:up(names.modifier, true)
		elseif op == "up" then engine:up(M.code_of(argument), true)
		elseif op == "down" and engine.sessions[M.code_of(argument)] == nil then engine:down(M.code_of(argument)) end
	end
	engine:advance(SETTLE_MS)
	return M.strokes(engine)
end

--- A running model of `rules`, its clock long past anything typed.
function M.engine(rules)
	return M.settled(KarabinerModel.new(rules))
end

--- Lets the clock of a new model run long past anything typed.
--- @param engine table
--- @return table engine
function M.settled(engine)
	engine:advance(START_MS)
	return engine
end

--- Plays a script on the rules of `over` and returns what was typed and whether
--- a modifier stayed down. `+key` goes down, `-key` comes up, a number waits that
--- many ms, `LAYER` and `BASE` hold and leave the layer.
function M.play(over, script)
	local engine = M.engine(M.rules(over))
	for token in script:gmatch("%S+") do
		local sign, key = token:match("^([+-])(.+)$")
		if sign == "+" then engine:down(key)
		elseif sign == "-" then engine:up(key, true)
		elseif token == "LAYER" then engine.variables.layer_active = 1
		elseif token == "BASE" then engine.variables.layer_active = 0
		else engine:advance(assert(tonumber(token), "no such step: " .. token)) end
	end
	engine:advance(SETTLE_MS)
	return M.strokes(engine), next(engine:pressed())
end

return M
