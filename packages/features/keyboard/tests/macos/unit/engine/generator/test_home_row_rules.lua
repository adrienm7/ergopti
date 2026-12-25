--- tests/unit/keyboard/engine/generator/test_home_row_rules.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Through Karabiner (Hammerspoon)
--- DESCRIPTION:
--- Replays _shared/tests/corpus/home_row/vectors.json through the Karabiner rules
--- the generator writes for the home row, in the Karabiner v16 model, and compares
--- the keystrokes an application receives. The shared machine's own events are the
--- other drivers' business: here only what is typed counts, and that no modifier
--- stays down. A case may say what macOS does instead under `macos`, with why.
--- ==============================================================================

local helpers = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile = require("tests.support.source_file")
local Json = require("core.text.engine.json")
local Contract = require("tests.lua.keyboard.home_row_contract")
local HomeRowRules = require("tap_hold.engine.home_row_rules")

local corpus = assert(Json.decode(SourceFile.read(helpers.shared("tests/corpus/home_row/vectors.json"))))
local physical = assert(Json.decode(SourceFile.read(helpers.shared("layouts/data/keycodes/physical_keys.json")))).keys

-- What only a host does to the machine: no key event, so no rule sees it.
local HOST_ONLY = { pointer = true, release_all = true, type_waiting = true, reconcile = true }
-- The modifier a corpus step `modifier on` stands for, told apart from the home row's.
local REAL_MODIFIER = "right_command"
local NAME_OF_FLAG = { left_control = "ctrl", left_shift = "shift", left_option = "alt", left_command = "super" }
local ORDER = { "ctrl", "shift", "alt", "super" }
local SHIFT_KEY = "ShiftLeft"
-- Past every delay of the corpus.
local SETTLE_MS = 2000

local function code_of(key)
	return physical[key].karabiner.key_code
end

local function spell(modifiers, key)
	local parts = {}
	for _, name in ipairs(ORDER) do
		if modifiers[name] then parts[#parts + 1] = name end
	end
	parts[#parts + 1] = key
	return table.concat(parts, "+")
end

--- The keystrokes a corpus case means, from what its machine lets out.
local function expected_strokes(case)
	local strokes, modifiers = {}, {}
	for _, step in ipairs(case.steps) do
		for token in step[3]:gmatch("%S+") do
			local modifier = token:match("^%+(%a+)$")
			local released = token:match("^%-(%l+)%??$")
			if modifier then modifiers[modifier] = true
			elseif released then modifiers[released] = nil
			elseif token == SHIFT_KEY then modifiers.shift = true
			elseif token == "-" .. SHIFT_KEY then modifiers.shift = nil
			elseif not token:match("^[%-=]") then strokes[#strokes + 1] = spell(modifiers, code_of(token)) end
		end
	end
	return strokes
end

--- The rules of a case, as the generator orders them.
local function rules_of(case)
	local settings, native = Contract.settings(corpus, case), {}
	for name, value in pairs(settings) do native[name] = value end
	for _, name in ipairs({ "keys", "hands", "flow", "one_shot" }) do
		native[name] = {}
		for key, value in pairs(settings[name]) do native[name][code_of(key)] = value end
	end
	native.escape, native.codes = code_of(settings.escape), {}
	for _, key in ipairs({ "KeyA", "KeyS", "KeyD", "KeyF", "KeyR", "KeyJ", "KeyK", "KeyL", "Semicolon", "KeyU", "Space",
		"ArrowLeft", "Escape" }) do native.codes[code_of(key)] = true end
	local built = HomeRowRules.build(native, "layer_active")
	local rules = {}
	for _, name in ipairs({ "on_layer", "keys", "typing" }) do rules[#rules + 1] = built[name] end
	return rules
end

--- Runs one step of a case.
local function run(engine, op, argument)
	if op == "layer" then engine.variables.layer_active = argument == "on" and 1 or 0
	elseif op == "modifier" and argument == "on" then engine:down(REAL_MODIFIER)
	elseif op == "modifier" then engine:up(REAL_MODIFIER, true)
	elseif op == "up" then engine:up(code_of(argument), true)
	elseif op == "down" and engine.sessions[code_of(argument)] == nil then engine:down(code_of(argument)) end
end

--- The keystrokes an application read.
local function strokes_of(engine)
	local strokes = {}
	for _, emission in ipairs(engine:emissions()) do
		local key = emission.key_code
		if key and not KarabinerModel.MODIFIER_KEY_CODES[key] and emission.phase ~= "lock" then
			local modifiers = {}
			for flag, name in pairs(NAME_OF_FLAG) do modifiers[name] = emission.flags[flag] end
			strokes[#strokes + 1] = spell(modifiers, key)
		end
	end
	return strokes
end

--- Runs a case; returns the keystrokes, or nil when a host-only step is in it.
local function replay(case)
	local engine = KarabinerModel.new(rules_of(case))
	-- The clock starts long after anything was typed.
	local start = 100000
	engine:advance(start)
	for _, step in ipairs(case.steps) do
		local op, argument = step[1]:match("^(%S+)%s*(%S*)$")
		if HOST_ONLY[op] then return nil end
		engine:advance(start + step[2] - engine.now)
		run(engine, op, argument)
	end
	engine:advance(SETTLE_MS)
	return strokes_of(engine), engine
end

helpers.describe("home row corpus through the Karabiner rules", function()
	local replayed = 0
	for _, case in ipairs(corpus.cases) do
		local strokes, engine = replay(case)
		if strokes then
			replayed = replayed + 1
			helpers.it("(home-row-karabiner) " .. case.id, function()
				local wanted = case.macos and case.macos.strokes or expected_strokes(case)
				helpers.assert_eq(table.concat(strokes, " "), table.concat(wanted, " "), case.id)
				if next(engine.sessions) == nil then
					helpers.assert_nil(next(engine:pressed()), case.id .. ": a modifier stays down")
				end
				if case.macos then
					helpers.assert_true(type(case.macos.why) == "string" and case.macos.why ~= "", case.id .. ": no reason")
					helpers.assert_true(table.concat(wanted, " ") ~= table.concat(expected_strokes(case), " "),
						case.id .. ": macOS does the same now; drop its exception")
				end
			end)
		end
	end
	helpers.it("(home-row-karabiner-balance) whatever is struck, nothing is left waiting or down", function()
		local rules = rules_of({ id = "random" })
		local keys = { "a", "s", "d", "f", "j", "k", "r", "u", "spacebar", "left_arrow" }
		local state = 20261224
		local function draw(limit)
			state = (state * 16807) % 2147483647
			return state % limit + 1
		end
		for round = 1, 150 do
			local engine = KarabinerModel.new(rules)
			engine:advance(100000)
			for _ = 1, 60 do
				engine:advance(draw(120))
				local key = keys[draw(#keys)]
				if engine.sessions[key] then engine:up(key, true) else engine:down(key) end
			end
			for _, key in ipairs(keys) do
				if engine.sessions[key] then engine:up(key, true) end
				engine:advance(5)
			end
			engine:advance(SETTLE_MS)
			helpers.assert_nil(next(engine:pressed()), "round " .. round .. ": a modifier stays down")
			for name, value in pairs(engine.variables) do
				if name:match("waiting") or name:match("nested") or name:match("held_left") or name:match("held_right")
					or name:match("under") or name:match("_down_") or name:match("rank") then
					helpers.assert_eq(value, 0, "round " .. round .. ": " .. name)
				end
			end
		end
	end)

	helpers.it("(home-row-test-field) leaves the letters to the window while its test field has the focus", function()
		local engine = KarabinerModel.new(rules_of({ id = "test field" }))
		engine:advance(100000)
		engine.variables[require("tap_hold.engine.home_row_events").name("test_field")] = 1
		engine:down("f")
		engine:advance(SETTLE_MS)
		helpers.assert_eq(table.concat(strokes_of(engine), " "), "f", "the page reads the letter at its key-down")
		engine:up("f", true)
		helpers.assert_nil(next(engine:pressed()))
	end)

	helpers.it("replays every case a key event decides", function()
		helpers.assert_eq(replayed, 42, "the corpus changed: count its cases without a host-only step again")
	end)
end)
