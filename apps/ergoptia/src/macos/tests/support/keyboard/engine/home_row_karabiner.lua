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
local HomeRowRules = require("tap_hold.engine.home_row_rules")

local M = {}

M.corpus = assert(Json.decode(SourceFile.read(helpers.shared("tests/corpus/home_row/vectors.json"))))
local physical = assert(Json.decode(SourceFile.read(helpers.shared("layouts/data/keycodes/physical_keys.json")))).keys

local NAME_OF_FLAG = { left_control = "ctrl", left_shift = "shift", left_option = "alt", left_command = "super" }
local ORDER = { "ctrl", "shift", "alt", "super" }
-- Past every delay of the corpus.
local SETTLE_MS = 2000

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

--- A running model of `rules`, its clock long past anything typed.
function M.engine(rules)
	local engine = KarabinerModel.new(rules)
	engine:advance(100000)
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
