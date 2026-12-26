--- _shared/tests/lua/keyboard/tap_dance_machine_contract.lua

--- ==============================================================================
--- MODULE: Tap-Dance Machine and Fields Contract
--- DESCRIPTION:
--- The tap-dance corpus replayed as a unit test, what the machine promises
--- beyond it, and the fields derived from the shared [tap_dance] data.
--- ==============================================================================

local TapDance = require("tap_hold.engine.tap_dance")
local Fields = require("tap_hold.engine.tap_dance_fields")
local Corpus = require("tests.lua.keyboard.tap_dance_contract")

local M = {}

--- Runs a call that must raise; answers its message without the place, and
--- whether that place is in this file.
local function refusal(helpers, call)
	local ok, err = pcall(function()
		local result = call()
		return result
	end)
	helpers.assert_eq(ok, false)
	local text = tostring(err)
	return text:match(":%d+: (.*)$") or text, text:find("tap_dance_machine_contract", 1, true) ~= nil
end

local function spec_of(over)
	local spec = { taps = { "a", "b", "c" }, holds = { "h" }, term_ms = 200, interrupt = "hold", max_count = 3 }
	for name, value in pairs(over or {}) do spec[name] = value end
	return spec
end

local spell = Corpus.spell

local function shape_cases(helpers)
	helpers.it("lists the decisions a host runs", function()
		helpers.assert_eq(TapDance.DECISIONS, { tap = true, hold = true, release = true })
	end)

	helpers.it("normalizes a dance", function()
		helpers.assert_eq(TapDance.shape({ taps = { [1] = "a", [2] = false }, term_ms = 0, interrupt = "tap", max_count = 2 }),
			{ taps = { "a" }, holds = {}, term_ms = 0, interrupt = "tap", max_count = 2, at_once = false, early = {},
				lone_tap_ms = 0, tap_min_ms = 0, last = 1 })
		local early = { [2] = true }
		local shape = TapDance.shape(spec_of({ at_once = true, early = early, lone_tap_ms = 5, tap_min_ms = 6,
			taps = { "a" }, holds = { [3] = "h" } }))
		helpers.assert_eq({ shape.at_once, shape.early == early, shape.lone_tap_ms, shape.tap_min_ms, shape.last },
			{ true, true, 5, 6, 3 })
		helpers.assert_eq(TapDance.is_dance(shape), true)
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec_of({ taps = { "a" } }))), false)
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec_of({ taps = { "a", "b" } }))), true)
	end)

	helpers.it("refuses a dance it cannot run, saying why at its caller", function()
		local term = "a tap dance needs term_ms, the key's tap-hold threshold in whole ms"
		local max = "a tap dance needs max_count, the shared maximum of taps"
		local cases = {
			{ { term_ms = -1 }, term }, { { term_ms = 1.5 }, term }, { { term_ms = math.huge }, term },
			{ { term_ms = "200" }, term },
			{ { interrupt = "other" }, "a tap dance's interrupt is 'hold' or 'tap', not other" },
			{ { max_count = 1 }, max }, { { max_count = 2.5 }, max },
			{ { at_once = 1 }, "a tap dance's at_once is a boolean" },
			{ { early = 1 }, "a tap dance's early is a table" },
			{ { taps = 1 }, "a tap dance's taps is a table" },
			{ { holds = 1 }, "a tap dance's holds is a table" },
			{ { lone_tap_ms = -1 }, "a tap dance's lone_tap_ms is in whole ms" },
			{ { tap_min_ms = 0.5 }, "a tap dance's tap_min_ms is in whole ms" },
		}
		for index, case in ipairs(cases) do
			local text, here = refusal(helpers, function() return TapDance.shape(spec_of(case[1])) end)
			helpers.assert_eq({ text, here }, { case[2], true }, "case " .. index)
		end
		local text, here = refusal(helpers, function() return TapDance.shape(3) end)
		helpers.assert_eq({ text, here }, { "a tap dance needs a table", true })
		for _, count in ipairs({ 0, 4, 1.5, "2" }) do
			text, here = refusal(helpers, function() return TapDance.shape(spec_of({ taps = { [count] = "x" } })) end)
			helpers.assert_eq({ text, here }, { "a tap dance counts 1 to 3 taps, not " .. tostring(count), true })
		end
	end)

	helpers.it("plans the tap of a count", function()
		local shape = TapDance.shape(spec_of({ taps = { "a", nil, "c" } }))
		helpers.assert_eq({ TapDance.tap_plan(shape, 1) }, { 1, 1 })
		helpers.assert_eq({ TapDance.tap_plan(shape, 2) }, { 1, 2 })
		helpers.assert_eq({ TapDance.tap_plan(shape, 3) }, { 3, 1 })
		shape.at_once = true
		helpers.assert_eq({ TapDance.tap_plan(shape, 2) }, { 1, 1 })
		helpers.assert_eq({ TapDance.tap_plan(TapDance.shape(spec_of()), 2) }, { 2, 1 })
	end)
end

local function press_cases(helpers)
	helpers.it("ignores a repeat of a key already down, held or spent", function()
		local machine = TapDance.new(spec_of())
		machine:down(0)
		helpers.assert_eq(spell(machine:down(10)), "")
		helpers.assert_eq(spell(machine:tick(201)), "hold:1")
		helpers.assert_eq(spell(machine:down(210)), "")
		helpers.assert_eq(spell(machine:up(220)), "release:1")
		machine:down(1000)
		helpers.assert_eq(spell(machine:other_down(1010)), "hold:1")
		local spent = TapDance.new(spec_of({ holds = {} }))
		spent:down(0)
		helpers.assert_eq(spell(spent:other_down(10)), "tap:1")
		helpers.assert_eq({ spent:busy(), spent:key_down() }, { true, true })
		helpers.assert_eq(spell(spent:down(20)), "")
		helpers.assert_eq(spell(spent:other_down(25)), "")
		helpers.assert_eq(spent:deadline(), nil)
		helpers.assert_eq(spell(spent:up(30)), "")
		helpers.assert_eq({ spent:busy(), spent:key_down() }, { false, false })
	end)

	helpers.it("spends a press that ends the dance at its key-down, and rests one that ends at its release", function()
		local machine = TapDance.new(spec_of({ taps = { "a", "b" }, holds = {} }))
		machine:down(0); machine:up(10)
		helpers.assert_eq(spell(machine:down(20)), "tap:2")
		helpers.assert_eq(spell(machine:down(30)), "", "a repeat of the spent key starts nothing")
		helpers.assert_eq({ machine:busy(), machine:key_down() }, { true, true })
		helpers.assert_eq(spell(machine:other_down(40)), "", "nothing is left to type")
		local held = TapDance.new(spec_of({ taps = { "a", "b" }, holds = { [2] = "h" } }))
		held:down(0); held:up(10); held:down(20)
		helpers.assert_eq(spell(held:up(30)), "tap:2")
		helpers.assert_eq({ held:busy(), held:key_down() }, { false, false })
	end)

	helpers.it("says whether it is busy and whether its key is down", function()
		local machine = TapDance.new(spec_of())
		helpers.assert_eq({ machine:busy(), machine:key_down(), machine:deadline() }, { false, false, nil })
		machine:down(0)
		helpers.assert_eq({ machine:busy(), machine:key_down(), machine:deadline() }, { true, true, 201 })
		machine:up(50)
		helpers.assert_eq({ machine:busy(), machine:key_down(), machine:deadline() }, { true, false, 251 })
		helpers.assert_eq(spell(machine:up(60)), "", "a release with the key up ends nothing")
		helpers.assert_eq({ machine:busy(), machine.stage }, { true, "gap" })
		helpers.assert_eq(spell(machine:tick(250)), "")
		helpers.assert_eq(spell(machine:tick(251)), "tap:1")
		helpers.assert_eq(machine:busy(), false)
	end)

	helpers.it("types the taps before a press a fraction past the term", function()
		-- Linux times events in fractional milliseconds: a gap of 200.5 ms is past a
		-- term of 200, and the tap waiting on it must not vanish.
		local machine = TapDance.new(spec_of())
		machine:down(0); machine:up(50)
		helpers.assert_eq(spell(machine:down(250.5)), "tap:1")
		helpers.assert_eq(machine.count, 1)
		local joined = TapDance.new(spec_of())
		joined:down(0); joined:up(50)
		helpers.assert_eq(spell(joined:down(250)), "", "the term itself still joins")
		helpers.assert_eq(joined.count, 2)
	end)

	helpers.it("never joins a late press to the run before it", function()
		local machine = TapDance.new(spec_of())
		machine:down(0); machine:up(50)
		helpers.assert_eq(spell(machine:down(251)), "tap:1", "the run before it ends first")
		helpers.assert_eq(machine.count, 1)
	end)
end

local function ending_cases(helpers)
	helpers.it("releases a hold under way at a cancel, and drops a pending tap", function()
		local machine = TapDance.new(spec_of())
		machine:down(0); machine:tick(201)
		helpers.assert_eq(spell(machine:cancel()), "release:1")
		helpers.assert_eq(machine:busy(), false)
		machine:down(1000)
		helpers.assert_eq(spell(machine:cancel()), "")
		helpers.assert_eq(spell(machine:down(1050)), "")
		helpers.assert_eq(machine.count, 1, "the dance before the cancel is forgotten")
	end)

	helpers.it("drops a brush only for a first press with a hold", function()
		local machine = TapDance.new(spec_of({ tap_min_ms = 30 }))
		machine:down(0)
		helpers.assert_eq(spell(machine:up(29)), "")
		helpers.assert_eq(machine:busy(), false)
		machine:down(1000); machine:up(1030)
		helpers.assert_eq(machine:busy(), true, "the minimum itself is a tap")
		machine:down(1040)
		machine:up(1041)
		helpers.assert_eq(machine.count, 2, "a second press is meant")
		local plain = TapDance.new(spec_of({ tap_min_ms = 30, holds = {} }))
		plain:down(0); plain:up(1)
		helpers.assert_eq(plain:busy(), true)
	end)

	helpers.it("taps a lone hold up to the lone tap delay", function()
		for _, case in ipairs({ { 300, "release:1 tap:1" }, { 301, "release:1" } }) do
			local machine = TapDance.new(spec_of({ lone_tap_ms = 300 }))
			machine:down(1000); machine:tick(1201)
			helpers.assert_eq(spell(machine:up(1000 + case[1])), case[2])
		end
		local other = TapDance.new(spec_of({ lone_tap_ms = 300 }))
		other:down(0); other:other_down(10)
		helpers.assert_eq(spell(other:up(20)), "release:1")
		local later = TapDance.new(spec_of({ lone_tap_ms = 300, holds = { "h", "other" } }))
		later:down(0); later:up(40); later:down(80); later:tick(281)
		helpers.assert_eq(spell(later:up(290)), "release:2", "only the ordinary hold taps")
	end)

	helpers.it("counts a term of 0 in the same millisecond", function()
		local machine = TapDance.new(spec_of({ term_ms = 0 }))
		machine:down(5); machine:up(5)
		machine:down(5)
		helpers.assert_eq(machine.count, 2)
	end)
end

--- A [tap_dance] section; `over` replaces entries.
local function section_of(over)
	local section = { max_tap_count = 3, tap_field = "tap_action_{n}", hold_field = "hold_after_taps_{n}",
		at_once_keys = { "backspace" }, risky_keys = { "space" }, superseded_by = { copy = { "cut" } } }
	for name, value in pairs(over or {}) do section[name] = value end
	return section
end

local function parse_cases(helpers)
	helpers.it("derives the fields of every count from the maximum", function()
		helpers.assert_eq(Fields.NONE, "none")
		helpers.assert_eq(Fields.parse(section_of()), {
			max_count = 3, prefixes = { tap = "tap_action_", hold = "hold_after_taps_" },
			taps = { [2] = "tap_action_2", [3] = "tap_action_3" },
			holds = { [2] = "hold_after_taps_1", [3] = "hold_after_taps_2" },
			all = { "tap_action_2", "tap_action_3", "hold_after_taps_1", "hold_after_taps_2" },
			at_once = { backspace = true }, risky = { space = true }, superseded_by = { copy = { cut = true } },
		})
		helpers.assert_eq(Fields.parse(section_of({ max_tap_count = 2 })).all, { "tap_action_2", "hold_after_taps_1" })
	end)

	helpers.it("refuses a section it cannot derive from", function()
		local spec = "shared tap-hold file spec: [tap_dance] "
		local whole = spec .. "max_tap_count is a whole number from 2"
		local cases = {
			{ { max_tap_count = 1 }, whole }, { { max_tap_count = 2.5 }, whole }, { { max_tap_count = "3" }, whole },
			{ { tap_field = "tap_action" }, spec .. "tap_field needs a field name ending in {n}" },
			{ { tap_field = 3 }, spec .. "tap_field needs a field name ending in {n}" },
			{ { hold_field = "Hold_{n}" }, spec .. "hold_field needs a field name ending in {n}" },
			{ { hold_field = "tap_action_{n}" }, spec .. "needs two distinct field names" },
			{ { at_once_keys = 3 }, spec .. "needs at_once_keys" },
			{ { risky_keys = { "a", "a" } }, spec .. "risky_keys needs distinct key ids" },
			{ { at_once_keys = { "" } }, spec .. "at_once_keys needs distinct key ids" },
			{ { at_once_keys = { 3 } }, spec .. "at_once_keys needs distinct key ids" },
			{ { superseded_by = 3 }, spec .. "needs superseded_by" },
			{ { superseded_by = { copy = 3 } }, spec .. "needs copy" },
		}
		for index, case in ipairs(cases) do
			local ok, err = pcall(Fields.parse, section_of(case[1]))
			helpers.assert_eq({ ok, err }, { false, case[2] }, "case " .. index)
		end
		helpers.assert_eq({ pcall(Fields.parse, nil) }, { false, spec .. "is missing" })
	end)
end

local function field_cases(helpers)
	local fields = Fields.parse(section_of())

	helpers.it("tells a field of a dance, one past its maximum, and another field", function()
		helpers.assert_eq({ Fields.classify(fields, "tap_action_2") }, { "tap", 2, "2" })
		helpers.assert_eq({ Fields.classify(fields, "hold_after_taps_2") }, { "hold", 3, "2" })
		helpers.assert_eq({ Fields.classify(fields, "tap_action_4") }, { "tap", nil, "4" })
		helpers.assert_eq({ Fields.classify(fields, "tap_action_02") }, { "tap", nil, "02" })
		helpers.assert_eq({ Fields.classify(fields, "hold_after_taps_3") }, { "hold", nil, "3" })
		for _, name in ipairs({ "tap_action", "tap_action_x", "tap_action_2b", "xtap_action_2", "hold_after_taps_" }) do
			helpers.assert_eq({ Fields.classify(fields, name) }, {}, name)
		end
		helpers.assert_eq({ Fields.classify(fields, 3) }, {})
	end)

	helpers.it("runs early only a tap every later tap supersedes", function()
		local function early(taps, holds) return Fields.early_taps(fields, taps, holds or { "h" }) end
		helpers.assert_eq(early({ "copy", "cut" }), { true })
		helpers.assert_eq(early({ "copy", "cut", "cut" }), { true })
		helpers.assert_eq(early({ "copy", "cut", "paste" }), {})
		helpers.assert_eq(early({ "copy", "paste", "cut" }), {})
		helpers.assert_eq(early({ "copy" }), {}, "nothing later to supersede it")
		helpers.assert_eq(early({ "paste", "cut" }), {})
		helpers.assert_eq(early({ "copy", nil, "cut" }), {}, "an empty count types the single tap")
		helpers.assert_eq(early({ "copy", "cut" }, { "h", "h" }), { true }, "the ordinary hold again")
		helpers.assert_eq(early({ "copy", "cut" }, { "h", "other" }), {})
		helpers.assert_eq(early({ "copy" }, { "h", "h" }), {}, "a later hold is a count, without a tap to supersede")
		helpers.assert_eq(early({ "copy", "cut" }, { "h", nil, "h" }), {}, "the third count has no tap of its own")
	end)

	helpers.it("tells whether an entry has a slot", function()
		helpers.assert_eq(Fields.has_slot(fields, { tap_action_2 = "copy" }), true)
		helpers.assert_eq(Fields.has_slot(fields, { hold_after_taps_2 = "ctrl" }), true)
		helpers.assert_eq(Fields.has_slot(fields, { tap_action_2 = "", tap_action_3 = 4, tap_action = "x" }), false)
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	local Json, Codec = require("core.text.engine.json"), require("core.text.engine.toml_codec")
	local function read_shared(path)
		local handle = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "r"))
		local text = handle:read("*a")
		handle:close()
		return text
	end
	local corpus = assert(Json.decode(read_shared("tests/corpus/tap_dance/vectors.json")))
	local max_count = Fields.parse(Codec.decode(read_shared("tap_hold/data/shared_file.toml")).tap_dance).max_count
	Corpus.run(helpers, driver, corpus, TapDance, max_count)
	helpers.describe("tap-dance machine (" .. driver .. ") (tap-dance-machine)", function()
		shape_cases(helpers)
		press_cases(helpers)
		ending_cases(helpers)
		parse_cases(helpers)
		field_cases(helpers)
	end)
end

return M
