--- tests/unit/keyboard/engine/generator/test_whole_rule_file.lua

--- ==============================================================================
--- MODULE: The Shared Key Cases On The Whole Karabiner Rule File
--- DESCRIPTION:
--- Builds the complete file a user of every recommended setting deploys (the
--- tap-holds and their dances, the key pairs, CapsWord, the script chords, the
--- navigation layer) with the home row or the dance of a case on it, and plays
--- the shared cases of keys on that file in the pinned Karabiner model. The
--- suites beside this one play them on the rules of one feature: they cannot see
--- a rule of another feature that takes the key first, or a rule never placed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dances = require("tests.support.keyboard.engine.tap_dance_corpus")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")
local KeyPairs = require("tests.support.keyboard.engine.key_pair_karabiner")
local RealRules = require("tests.support.generator_real_rules")
local Rig = require("tests.support.keyboard.engine.tap_dance_rig")

-- No recommended setting binds right Shift: it stays a plain modifier.
local NAMES = { layer = RealRules.LAYER, modifier = "right_shift" }

--- A name for the settings a case changes, so cases that share them share a file.
local function settings_name(case)
	local parts = {}
	for name, value in pairs(case.settings or {}) do
		parts[#parts + 1] = name .. "=" .. (type(value) == "table" and table.concat(value, ",") or tostring(value))
	end
	table.sort(parts)
	return table.concat(parts, " ")
end

--- The whole rule file of a case of the home row, built once per settings.
--- @param change function|nil fn(state) what the suite changes besides.
--- @return function start_of fn(case) -> engine
local function home_row_files(change)
	local files = {}
	return function(case)
		local name = settings_name(case)
		files[name] = files[name] or RealRules.whole_file(function(state)
			state.home_row, state.lone_modifier_tap_max_ms = HomeRow.configured(case)
			-- The corpus strikes left Shift as a plain modifier; the recommended one also copies.
			state.tap_hold_config.left_shift = { tap = "none", hold = "none" }
			if change then change(state) end
		end)
		return HomeRow.settled(files[name]())
	end
end

--- What the layer of the same file types for a key when no home row is on it.
local function layer_key_of(start)
	return function(code)
		local engine = HomeRow.settled(start())
		engine.variables[RealRules.LAYER] = 1
		engine:tap(code)
		return HomeRow.strokes(engine)
	end
end

helpers.describe("the home row corpus on the whole Karabiner rule file", function()
	local start_of, replayed = home_row_files(), 0
	local layer_key = layer_key_of(RealRules.whole_file(function() end))
	for _, case in ipairs(HomeRow.corpus.cases) do
		local engine = start_of(case)
		local strokes = HomeRow.replay(case, engine, NAMES)
		if strokes then
			replayed = replayed + 1
			helpers.it("(whole-rule-file) " .. case.id, function()
				helpers.assert_eq(strokes, HomeRow.wanted(case, layer_key), case.id)
				if next(engine.sessions) == nil then
					helpers.assert_nil(next(engine:pressed()), case.id .. ": a modifier stays down")
				end
			end)
		end
	end
	helpers.it("(whole-rule-file) replays every case a key event decides", function()
		helpers.assert_eq(replayed, HomeRow.REPLAYED)
	end)
end)

helpers.describe("the home row on a rule file whose navigation layer binds nothing", function()
	local start_of = home_row_files(function(state) state.nav_layer = nil end)
	for _, case in ipairs(HomeRow.corpus.cases) do
		local strokes = HomeRow.on_layer(case) and HomeRow.replay(case, start_of(case), NAMES)
		if strokes then
			helpers.it("(no-layer-rule) " .. case.id, function()
				helpers.assert_eq(strokes, HomeRow.wanted(case, function(code) return code end), case.id)
			end)
		end
	end
end)

helpers.describe("the tap dance corpus on the whole Karabiner rule file", function()
	Dances.declare("(whole-rule-file)", function(config, order, lone_ms)
		return RealRules.whole_file(function(state)
			state.tap_hold_timeout_ms, state.lone_modifier_tap_max_ms = Rig.TERM_MS, lone_ms or 0
			for _, key in ipairs(order) do state.tap_hold_config[key] = config[key] end
		end, Rig.ACTIONS)()
	end, "abcdef")
end)

helpers.describe("the key pair corpus on the whole Karabiner rule file", function()
	local played, different = 0, {}
	for _, case in ipairs(KeyPairs.corpus.cases) do
		if KeyPairs.playable(case) then
			played = played + 1
			helpers.it("(whole-rule-file) " .. case.id, function()
				local engine = RealRules.whole_file(function(state) KeyPairs.configure(case, state) end, Rig.ACTIONS)()
				local steps, expected = KeyPairs.replay(case, engine), KeyPairs.expected(case)
				if KeyPairs.DIFFERENT[case.id] then
					different[case.id] = true
					helpers.assert_true(steps ~= expected, case.id .. ": macOS answers as the others now, take it off the list")
				else
					helpers.assert_eq(steps, expected, case.id)
				end
			end)
		end
	end
	helpers.it("(whole-rule-file) plays every case Karabiner sees, and each listed difference", function()
		helpers.assert_eq(played, 12, "the corpus changed: count its cases without a host-only step again")
		for id in pairs(KeyPairs.DIFFERENT) do helpers.assert_true(different[id], id .. " was not played") end
	end)
end)
