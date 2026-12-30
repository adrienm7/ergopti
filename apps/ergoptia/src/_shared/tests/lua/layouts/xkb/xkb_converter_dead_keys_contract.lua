--- _shared/tests/lua/layouts/xkb/xkb_converter_dead_keys_contract.lua

--- ==============================================================================
--- MODULE: XKB Dead-Key Triggers Contract
--- DESCRIPTION:
--- Which keysym `layouts.engine.composer.xkb_converter` makes a dead key send: the
--- standard one its state or its sign names, a hint's, or a borrowed one when two
--- dead keys would share it or the locale's own Compose table would extend it.
--- ==============================================================================

local M = {}

local Builder = require("tests.lua.layouts.xkb.xkb_layout_builder")

-- The dead keysyms a state may be named after, as XKB spells them.
local STATE_NAMES = {
	"grave", "acute", "circumflex", "tilde", "perispomeni", "macron", "breve", "abovedot", "diaeresis", "abovering",
	"doubleacute", "caron", "cedilla", "ogonek", "iota", "belowdot", "hook", "horn", "stroke", "abovecomma",
	"abovereversedcomma", "doublegrave", "belowring", "belowmacron", "belowcircumflex", "belowtilde", "belowbreve",
	"belowdiaeresis", "invertedbreve", "belowcomma", "currency", "lowline", "aboveverticalline", "belowverticalline",
	"longsolidusoverlay", "greek", "hamza",
}

-- The sign a dead key types alone, and the keysym it stands for.
local SIGNS = {
	{ "`", "dead_grave" }, { "\194\180", "dead_acute" }, { "^", "dead_circumflex" }, { "~", "dead_tilde" },
	{ "\194\175", "dead_macron" }, { "\203\137", "dead_macron" }, { "\203\152", "dead_breve" },
	{ "\203\153", "dead_abovedot" }, { "\194\168", "dead_diaeresis" }, { "\203\154", "dead_abovering" },
	{ "\203\157", "dead_doubleacute" }, { "\203\135", "dead_caron" }, { "\194\184", "dead_cedilla" },
	{ "\203\155", "dead_ogonek" }, { "\194\164", "dead_currency" }, { "\194\181", "dead_greek" },
}

--- A layout whose key N is the dead key entering states[N].
local function dead_layout(states, terminators)
	local spec = { maps = { [0] = {} }, actions = {}, terminators = terminators }
	for code, state in ipairs(states) do
		spec.maps[0][code] = { "enter_" .. state }
		spec.actions[code] = { "enter_" .. state, { "none", next = state }, { state, output = "=" } }
	end
	return spec
end

--- The keysym each of the first `count` keys sends at rest.
local function triggers(helpers, spec, count, changes)
	local Converter = require("layouts.engine.composer.xkb_converter")
	local result, err = Converter.convert(Builder.layout(spec), Builder.options(count, changes))
	helpers.assert_true(result ~= nil, "converts: " .. tostring(err))
	local sent = {}
	for code = 1, count do sent[code] = Builder.levels(result.symbols_text, Builder.key_name(code)):match("^[^,]+") end
	return sent, result
end

local function describe_standard(helpers)
	helpers.it("sends the dead keysym the state is named after, whatever its sign", function()
		local expected, signs = {}, {}
		for index, name in ipairs(STATE_NAMES) do
			expected[index] = "dead_" .. name
			signs[name] = "!"
		end
		helpers.assert_eq((triggers(helpers, dead_layout(STATE_NAMES, signs), #STATE_NAMES)), expected)
	end)

	helpers.it("sends the dead keysym of the sign when the state name says nothing", function()
		for _, case in ipairs(SIGNS) do
			local sent = triggers(helpers, dead_layout({ "s1" }, { s1 = case[1] }), 1)
			helpers.assert_eq(sent, { case[2] }, "sign of " .. case[2])
		end
	end)

	helpers.it("sends the sign's own keysym when no key types it, a borrowed one otherwise", function()
		local spec = dead_layout({ "s1", "s2", "s3", "s4", "s5" }, { s1 = "&", s2 = "x", s3 = "xy", s4 = "", s5 = "!" })
		spec.maps[0][6] = "x"
		helpers.assert_eq((triggers(helpers, spec, 6)),
			{ "ampersand", "fiveeighths", "fivesixths", "fourfifths", "oneeighth", "x" })
	end)

	-- The keysym table also names a few letters written with a combining accent.
	helpers.it("borrows for a sign of two code points, even one the table names", function()
		local accented = "W\204\130"
		local keysyms = Builder.keysyms()
		keysyms[accented] = "Wcircumflex"
		helpers.assert_eq((triggers(helpers, dead_layout({ "s1" }, { s1 = accented }), 1, { keysyms = keysyms })), { "fiveeighths" })
	end)

	helpers.it("shows the sign of a dead key, or its action without one", function()
		local _, result = triggers(helpers, dead_layout({ "s1", "s2", "s3" }, { s1 = "^", s2 = "" }), 3)
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC01"), "^      ")
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC02"), '"enter_s2"      ')
		helpers.assert_eq(Builder.comment(result.symbols_text, "AC03"), '"enter_s3"      ')
	end)

	helpers.it("is no dead key when the action moves to no state", function()
		local spec = { maps = { [0] = { { "still" } } }, actions = { { "still", { "none", output = "q", next = "" } } } }
		helpers.assert_eq((triggers(helpers, spec, 1)), { "q" })
	end)
end

local function describe_conflicts(helpers)
	-- The states take their keysyms in name order, not in the order of the keys.
	helpers.it("gives a shared sign to the first state by name and borrows for the next", function()
		local spec = dead_layout({ "s9", "s1" }, { s1 = "~", s9 = "~" })
		helpers.assert_eq((triggers(helpers, spec, 2)), { "fiveeighths", "dead_tilde" })
	end)

	-- The sign of s1 is itself one of the keysyms a dead key can borrow.
	helpers.it("never borrows the keysym another dead key sends for its own sign", function()
		local spec = dead_layout({ "s1", "s2" }, { s1 = "\226\133\157", s2 = "xy" })
		helpers.assert_eq((triggers(helpers, spec, 2)), { "fiveeighths", "fivesixths" })
	end)

	helpers.it("sends a hint's keysym for the sign, once", function()
		local spec = dead_layout({ "acute", "s2" }, { acute = "^", s2 = "^" })
		local sent, result = triggers(helpers, spec, 2, { hints = { keysym_overrides = { { "^", "dead_hook" } } } })
		helpers.assert_eq(sent, { "dead_hook", "fiveeighths" })
		helpers.assert_nil(result.compose_text:find('<dead_hook> : ', 1, true), "the dead key itself writes the sign")
		helpers.assert_contains(result.compose_text, '\n<dead_hook>\t: "^"\n')
	end)

	helpers.it("sends a hint's keysym for a dead key without a sign", function()
		local changes = { hints = { keysym_overrides = { { "", "dead_hook" } } } }
		helpers.assert_eq((triggers(helpers, dead_layout({ "s1" }, {}), 1, changes)), { "dead_hook" })
	end)

	helpers.it("keeps the line of a longer text a dead key also types alone", function()
		local spec = dead_layout({ "s1" }, { s1 = "ab" })
		spec.maps[0][2] = "ab"
		local sent, result = triggers(helpers, spec, 2)
		helpers.assert_eq(sent, { "fiveeighths", "fivesixths" })
		helpers.assert_eq(result.compose_text:sub(1, 34), 'include "%L"\n\n<fivesixths> : "ab"\n')
		helpers.assert_contains(result.compose_text, '\n<fiveeighths>\t: "ab"\n')
	end)

	-- A dead key also sits on Shift here: the same state sends the same keysym.
	helpers.it("sends one keysym for one state on every level", function()
		local spec = dead_layout({ "s1" }, { s1 = "xy" })
		spec.maps[2] = { { "enter_s1" } }
		local _, result = triggers(helpers, spec, 1)
		helpers.assert_eq(Builder.levels(result.symbols_text, "AC01"):sub(1, 35), "fiveeighths, NoSymbol, fiveeighths,")
		helpers.assert_eq(select(2, result.compose_text:gsub("\n<fiveeighths>\t:", "")), 1, "its sequences are written once")
	end)
end

-- Compose drops a sequence the locale's own table extends, so the dead key starting
-- one leaves its standard keysym.
local function describe_locale(helpers)
	helpers.it("borrows a trigger only for the state the locale extends", function()
		local spec = dead_layout({ "s1", "s2" }, { s1 = "^", s2 = "~" })
		spec.actions[3] = { "e", { "none", output = "e" }, { "s1", output = "\195\170" }, { "s2", output = "\225\186\189" } }
		spec.maps[0][3] = { "e" }
		local function sent_with(prefixes)
			return (triggers(helpers, spec, 3, { locale_extended_prefixes = prefixes }))
		end
		helpers.assert_eq(sent_with({ "dead_circumflex e" }), { "fiveeighths", "dead_tilde", "e" })
		helpers.assert_eq(sent_with({ "dead_circumflex q" }), { "dead_circumflex", "dead_tilde", "e" },
			"a sequence the layout does not write shadows nothing")
		helpers.assert_eq(sent_with({ "dead_circumflex e", "fiveeighths e", "dead_tilde e" }),
			{ "fiveeighths", "fivesixths", "e" }, "a borrowed trigger is final")
	end)

	-- Without a composition, the sign then the letter are a written sequence too.
	helpers.it("borrows a trigger when the locale extends the sign typed before a letter", function()
		local spec = dead_layout({ "s1" }, { s1 = "^" })
		spec.maps[0][2] = "a"
		spec.actions[2] = { "e", { "s1", output = "\195\170" } }
		local sent, result = triggers(helpers, spec, 2, { locale_extended_prefixes = { "dead_circumflex a" } })
		helpers.assert_eq(sent, { "fiveeighths", "a" })
		helpers.assert_contains(result.compose_text, '\n<fiveeighths> <a>\t: "^a"\n')
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("XKB dead-key triggers (shared contract)", function()
		describe_standard(helpers)
		describe_conflicts(helpers)
		describe_locale(helpers)
	end)
end

return M
