--- tests/unit/keyboard/test_pair_projection.lua

--- ==============================================================================
--- MODULE: Ordered Pair Projection and Construction
--- DESCRIPTION:
--- The manager may withdraw pairs from the running engine without touching the
--- configured ones, and only withdraw: a projection that adds or replaces an
--- action is refused whole, before any key is taken. A key also belongs to the
--- pairs, and follows their rule across two keyboards, only while one active
--- tap, hold or chord names it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local PAIR = "caps_lock_then_tab"

--- Whether building the engine is refused, and with which words.
local function refusal(spec)
	local built, failure = pcall(Fixture.new, spec)
	return built and "accepted" or tostring(failure)
end

--- What CapsLock then Tab runs.
local function pair_action(state)
	state:send("caps_lock", 1, 0)
	local _, action = state:send("tab", 1, 10)
	return action
end

--- Whether the pairs claim `key`: held on one keyboard and struck on a second,
--- a key of a pair is a collision, which cancels the Space tap under way as a
--- click does. A key of no pair is typing, and Space keeps its tap.
local function belongs_to_a_pair(spec, key)
	spec.tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } }
	spec.roll_keys = { "space" }
	local state = Fixture.new(spec)
	state:send(key, 1, 0, "first")
	state:send("space", 1, 10, "first")
	state:send(key, 1, 20, "second")
	return (state:send("space", 0, 30, "first")):find("57:1 57:0", 1, true) == nil
end




helpers.describe("ordered pairs: a projection only withdraws", function()

	helpers.it("runs the configured pair without a projection", function()
		helpers.assert_eq(pair_action(Fixture.new({ taps = { [PAIR] = "copy" } })), "copy")
	end)

	helpers.it("keeps a retained pair and drops a withdrawn one", function()
		local kept = Fixture.new({ taps = { [PAIR] = "copy" }, projection = { taps = { [PAIR] = "copy" } } })
		helpers.assert_eq(pair_action(kept), "copy")
		local withdrawn = Fixture.new({ taps = { [PAIR] = "copy" }, projection = { taps = { [PAIR] = "none" } } })
		helpers.assert_nil(pair_action(withdrawn), "the withdrawn pair runs nothing")
		helpers.assert_eq(withdrawn.options.taps[PAIR], "copy", "the configured pair is left as it was")
	end)

	helpers.it("does not follow a projection changed after it was given", function()
		local projection = { taps = { [PAIR] = "copy" } }
		local state = Fixture.new({ taps = { [PAIR] = "copy" }, projection = projection })
		projection.taps[PAIR] = "none"
		helpers.assert_eq(pair_action(state), "copy")
	end)

	helpers.it("withdraws a chord as it does a tap", function()
		local function chord(projected)
			return { chords = { [PAIR] = "copy" }, projection = { chords = { [PAIR] = projected } },
				chord_settings = { simultaneous_threshold_ms = 50, combo_symmetric = false } }
		end
		helpers.assert_true(belongs_to_a_pair(chord("copy"), "tab"), "the retained chord still claims its key")
		helpers.assert_eq(belongs_to_a_pair(chord("none"), "tab"), false, "the withdrawn chord claims nothing")
	end)

	local plain, map = "plain action projection required", "projection must retain each source map"
	local metatable = setmetatable({}, {})
	local taps = { [PAIR] = "copy" }
	for name, case in pairs({
		["a projection that is a number"] = { projection = 5, words = plain },
		["a projection that is a text"] = { projection = "taps", words = plain },
		["a projection with a metatable"] = { projection = metatable, words = plain },
		["a map the configuration lacks"] = { projection = { taps = taps, chords = {} }, words = map },
		["a missing map"] = { projection = {}, words = map },
		["a map that is not a table"] = { projection = { taps = true }, words = map },
		["a configured map that is not a table"] = { taps = true, projection = { taps = {} }, words = map },
		["a map with a metatable"] = { projection = { taps = metatable }, words = "plain projected action map required" },
		["a replaced action"] = { projection = { taps = { [PAIR] = "paste" } }, words = "projection cannot replace a source action" },
		["a dropped pair"] = { projection = { taps = {} }, words = "projection cannot replace a source action" },
		["an added pair"] = { projection = { taps = { [PAIR] = "copy", tab_then_caps_lock = "copy" } },
			words = "projection cannot add a source binding" },
	}) do
		helpers.it("refuses " .. name, function()
			helpers.assert_contains(refusal({ taps = case.taps or taps, projection = case.projection }), case.words)
		end)
	end

end)




helpers.describe("ordered pairs: which keys belong to a pair", function()

	local chord_settings = { simultaneous_threshold_ms = 50, combo_symmetric = false }

	for name, spec in pairs({
		["a pair with a tap"] = { taps = { [PAIR] = "copy" } },
		["a pair with a hold"] = { holds = { [PAIR] = "shift" } },
		["a pair with a chord"] = { chords = { [PAIR] = "copy" }, chord_settings = chord_settings },
	}) do
		helpers.it("claims both keys of " .. name .. " and no other", function()
			for _, key in ipairs({ "caps_lock", "tab" }) do
				helpers.assert_true(belongs_to_a_pair(spec, key), key .. " belongs to the pair")
			end
			helpers.assert_eq(belongs_to_a_pair(spec, "escape"), false, "Escape is in no pair")
		end)
	end

	for name, spec in pairs({
		["is switched off"] = { enabled = false, taps = { [PAIR] = "copy" }, holds = { [PAIR] = "shift" } },
		["is set to none"] = { taps = { [PAIR] = "none" }, holds = { [PAIR] = "none" },
			chords = { [PAIR] = "none" }, chord_settings = chord_settings },
		["is a chord with no settings"] = { chords = { [PAIR] = "copy" } },
	}) do
		helpers.it("claims no key when the pair " .. name, function()
			helpers.assert_eq(belongs_to_a_pair(spec, "tab"), false)
		end)
	end

end)




helpers.describe("ordered pairs: what the engine is built on", function()

	helpers.it("refuses a base engine or an owner without its proofs", function()
		local Native = require("keyboard.engine.keys.combination_engine")
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		local function options(without)
			local copy = {}
			for name, value in pairs(state.options) do if name ~= without then copy[name] = value end end
			return copy
		end
		helpers.assert_true(pcall(Native.new, state.base, options(nil)), "the complete options are accepted")
		for _, base in ipairs({ "engine", 5 }) do
			local built, failure = pcall(Native.new, base, options(nil))
			helpers.assert_eq(built, false, "a base that is no engine")
			helpers.assert_contains(tostring(failure), "assertion failed")
		end
		for _, proof in ipairs({ "capture", "capture_action" }) do
			helpers.assert_eq(pcall(Native.new, state.base, options(proof)), false, "an owner without " .. proof)
		end
	end)

	helpers.it("answers as the pair engine it is", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		helpers.assert_true(state.native.has_combinations())
	end)

end)
