--- _shared/tests/lua/keyboard/tap_hold_options_catalog_contract.lua

--- ==============================================================================
--- MODULE: Hold Options and Key Catalogue Contract
--- DESCRIPTION:
--- The holds a picker offers and how a hold is spelled, and the key catalogue
--- with every defect it refuses.
--- ==============================================================================

local Options = require("tap_hold.engine.hold_options")
local Catalog = require("tap_hold.engine.key_catalog")

local M = {}

local PICKER = { modifiers = { "ctrl", "shift", "alt_gr" }, layers = { "nav", "fn" },
	modifier_aliases = { altgr = "alt_gr" }, left_modifier_aliases = { lctrl = "ctrl", lshift = "shift" } }

local function refused(helpers, call, message, note)
	local ok, err = pcall(call)
	helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, tostring(note) .. " " .. tostring(err))
end

--- A refusal of the picker's own calls, which names the line that asked.
local function refused_here(helpers, call, message, note)
	local ok, err = pcall(call)
	helpers.assert_true(not ok and tostring(err):match("tap_hold_options_catalog_contract%.lua:%d+: ") ~= nil
		and tostring(err):find(message, 1, true) ~= nil, tostring(note) .. " " .. tostring(err))
end

--- A refusal of a data defect, whose message carries no place in the code.
local function refused_bare(helpers, call, message, note)
	local ok, err = pcall(call)
	helpers.assert_true(not ok and tostring(err):match("%.lua:%d+: ") == nil
		and tostring(err):find(message, 1, true) ~= nil, tostring(note) .. " " .. tostring(err))
end

local function ids(options)
	local out = {}
	for _, option in ipairs(options) do out[#out + 1] = option.kind .. ":" .. option.id .. ":" .. option.i18n end
	return out
end

local function option_cases(helpers)
	helpers.it("offers none, every combination depth first, then the layers", function()
		helpers.assert_eq(ids(Options.build(PICKER)), {
			"none::tap_hold.hold.none", "modifier:ctrl:", "modifier:ctrl+shift:", "modifier:ctrl+shift+alt_gr:",
			"modifier:ctrl+alt_gr:", "modifier:shift:", "modifier:shift+alt_gr:", "modifier:alt_gr:",
			"layer:nav:tap_hold.hold.nav_layer", "layer:fn:tap_hold.hold.fn_layer" })
		for _, catalogue in ipairs({ 3, {}, { modifiers = 3, layers = "x" } }) do
			helpers.assert_eq(ids(Options.build(catalogue)), { "none::tap_hold.hold.none" })
		end
		helpers.assert_eq(#Options.build(nil), 1)
	end)

	helpers.it("spells a hold modifier in the picker's order, or refuses it", function()
		helpers.assert_eq(Options.canonical_modifier("AltGr + Shift+CTRL", PICKER), "ctrl+shift+alt_gr")
		helpers.assert_eq(Options.canonical_modifier("lctrl ctrl", PICKER), "ctrl")
		helpers.assert_eq(Options.canonical_modifier("", PICKER), "")
		helpers.assert_eq(Options.canonical_modifier("+ +", PICKER), "")
		helpers.assert_eq({ Options.canonical_modifier("meh+ctrl+no", PICKER) },
			{ nil, "unknown modifier 'meh', 'no' (expected ctrl, shift, alt_gr)" })
		helpers.assert_eq({ Options.canonical_modifier(3, PICKER) }, { nil, "a hold modifier must be a string" })
		helpers.assert_eq({ Options.canonical_modifier("altgr", { modifiers = { "alt_gr" } }) },
			{ nil, "unknown modifier 'altgr' (expected alt_gr)" })
		helpers.assert_eq({ Options.canonical_modifier("ctrl", nil) }, { nil, "unknown modifier 'ctrl' (expected )" })
		local odd = { modifiers = { "ctrl" }, modifier_aliases = 3, left_modifier_aliases = { x = 4 } }
		helpers.assert_eq({ Options.canonical_modifier("x", odd) }, { nil, "unknown modifier 'x' (expected ctrl)" })
	end)

	helpers.it("names the modifiers a left alias forces to the left", function()
		helpers.assert_eq(Options.left_forced("LShift+lctrl", PICKER), "ctrl+shift")
		helpers.assert_eq(Options.left_forced("ctrl+shift", PICKER), nil)
		helpers.assert_eq(Options.left_forced("lctrl+shift", PICKER), "ctrl")
		for _, case in ipairs({ { 3, PICKER }, { "lctrl", nil }, { "lctrl", { left_modifier_aliases = 3 } } }) do
			helpers.assert_eq(Options.left_forced(case[1], case[2]), nil)
		end
		helpers.assert_eq(Options.left_forced("x", { modifiers = { "ctrl" }, left_modifier_aliases = { x = 4 } }), nil)
	end)

	helpers.it("spells a layer without regard to case or blanks", function()
		helpers.assert_eq(Options.canonical_layer("  NAV ", PICKER), "nav")
		helpers.assert_eq(Options.canonical_layer("  ", PICKER), "")
		helpers.assert_eq({ Options.canonical_layer("Sym", PICKER) }, { nil, "unknown layer 'Sym' (expected nav, fn)" })
		helpers.assert_eq({ Options.canonical_layer(nil, PICKER) }, { nil, "a hold layer must be a string" })
	end)

	helpers.it("spells one picker choice, and refuses what is none", function()
		helpers.assert_eq(Options.canonical("none", "", PICKER), "")
		helpers.assert_eq({ Options.canonical("none", "x", PICKER) }, { nil, "the no-hold choice takes no id" })
		helpers.assert_eq(Options.canonical("modifier", "shift ctrl", PICKER), "ctrl+shift")
		helpers.assert_eq(Options.canonical("layer", "Fn", PICKER), "fn")
		helpers.assert_eq({ Options.canonical("chord", "x", PICKER) }, { nil, "unknown hold kind 'chord'" })
		helpers.assert_eq({ Options.canonical("modifier", "", PICKER) }, { nil, "a modifier hold needs a modifier" })
		helpers.assert_eq({ Options.canonical("layer", " ", PICKER) }, { nil, "a layer hold needs a layer" })
		local canonical, err = Options.canonical("layer", "zz", PICKER)
		helpers.assert_eq({ canonical, err }, { nil, "unknown layer 'zz' (expected nav, fn)" })
	end)
end

local function label_cases(helpers)
	local function translate(key) return "[" .. key .. "]" end

	helpers.it("labels a choice and lists the picker's items", function()
		local options = Options.build(PICKER)
		helpers.assert_eq(Options.label(options[1], translate, "linux"), "[tap_hold.hold.none]")
		local ctrl_shift = Options.label(options[3], translate, "linux")
		helpers.assert_true(ctrl_shift:find(" + ", 1, true) ~= nil, ctrl_shift)
		helpers.assert_eq(Options.picker_id(options[1]), "none")
		helpers.assert_eq(Options.picker_id(options[2]), "ctrl")
		local items, by_id = Options.picker_items(options, translate, "linux")
		helpers.assert_eq(#items, #options - 1)
		helpers.assert_eq(items[2], { type = "action", id = "ctrl+shift", label = ctrl_shift })
		helpers.assert_true(by_id.none == options[1] and by_id.nav == options[9])
	end)

	helpers.it("refuses a choice it cannot show", function()
		local none = { id = "", kind = "none", i18n = "k" }
		refused_here(helpers, function() Options.label(3, translate, "linux") end, "a hold option must be a table")
		refused_here(helpers, function() Options.label(none, 3, "linux") end, "a hold option label needs a translate function")
		for _, i18n in ipairs({ "", false }) do
			refused_here(helpers, function() Options.label({ id = "nav", kind = "layer", i18n = i18n }, translate, "linux") end,
				"hold option 'nav' has no label key")
		end
		refused_here(helpers, function() Options.picker_id(3) end, "a hold option must be a table")
		refused_here(helpers, function() Options.picker_items(3, translate, "linux") end, "hold picker items need the hold options")
		refused_here(helpers, function() Options.picker_items({ none, none }, translate, "linux") end,
			"hold option id 'none' is offered twice")
		for _, options in ipairs({ {}, { { id = "none", kind = "layer", i18n = "k" } } }) do
			refused_here(helpers, function() Options.picker_items(options, translate, "linux") end,
				"hold picker items need the no-hold sentinel")
		end
	end)

	helpers.it("tells a macOS modifier a PC file may carry", function()
		-- Spelling a modifier reads only the spec's ranks.
		local spec = { rank = { ctrl = 1, shift = 2, cmd = 3, fn = 4 } }
		helpers.assert_eq(Options.holds_mac_modifier(spec, "ctrl+cmd", nil), true)
		helpers.assert_eq(Options.holds_mac_modifier(spec, "fn", { modifier_aliases = {} }), true)
		helpers.assert_eq(Options.holds_mac_modifier(spec, "ctrl", 3), false)
		helpers.assert_eq(Options.holds_mac_modifier(spec, "zz", PICKER), false)
		helpers.assert_eq(Options.holds_mac_modifier(spec, "x", { modifier_aliases = { x = "cmd" } }), true)
		helpers.assert_eq(Options.holds_mac_modifier(spec, "Cle", { left_modifier_aliases = { CLE = "cmd" } }), true)
	end)
end

--- A catalogue of two keys; `change` edits it.
local function defaults(change)
	local data = { tap_hold = {
		catalog = { keys = {
			{ id = "caps_lock", hand = "left", ahk = "CapsLock", hs = "caps_lock", linux = "caps_lock" },
			{ id = "alt_gr", hand = "right", ahk = "RAlt", linux = "alt_gr", combinations = false },
		} },
		rollover = { keys = { "caps_lock", "alt_gr" } },
		retired_delays = { caps_lock = 0.35, alt_gr = 0.2 },
	} }
	if change then change(data.tap_hold, data.tap_hold.catalog.keys) end
	return data
end

local function catalog_cases(helpers)
	helpers.it("gives a driver its own keys, in order, with their hands", function()
		helpers.assert_eq({ Catalog.PLATFORMS, Catalog.HANDS }, { { "ahk", "hs", "linux" }, { "left", "right" } })
		local keys = Catalog.for_platform(defaults(), "linux")
		helpers.assert_eq({ keys[1].id, keys[1].key, keys[1].hand, keys[1].combinations }, { "caps_lock", "caps_lock", "left", true })
		helpers.assert_eq({ keys[2].id, keys[2].key, keys[2].combinations }, { "alt_gr", "alt_gr", false })
		helpers.assert_true(keys[1].label_key ~= "" and keys[1].label_key ~= nil)
		helpers.assert_eq(#Catalog.for_platform(defaults(), "hs"), 1)
		helpers.assert_eq(#Catalog.combination_keys(keys), 1)
		helpers.assert_eq(Catalog.of_hand(keys, "right"), { keys[2] })
		helpers.assert_eq(Catalog.rollover_for_platform(defaults(), "linux"), { caps_lock = true, alt_gr = true })
		helpers.assert_eq(Catalog.rollover_for_platform(defaults(), "hs"), { caps_lock = true })
		helpers.assert_eq(Catalog.retired_delays_for_platform(defaults(), "linux"), { caps_lock = 0.35, alt_gr = 0.2 })
		helpers.assert_eq(Catalog.retired_delays_for_platform(defaults(), "hs"), { caps_lock = 0.35 })
		helpers.assert_eq(Catalog.retired_delays(defaults()), { caps_lock = 0.35, alt_gr = 0.2 })
		helpers.assert_eq(Catalog.combination_keys(keys), { keys[1] })
		local ok, err = pcall(function() Catalog.for_platform(defaults(), "bsd") end)
		helpers.assert_true(not ok and tostring(err):match("contract%.lua:%d+: unknown tap%-hold platform 'bsd'") ~= nil, tostring(err))
	end)
end

--- What each catalogue defect is refused with: {defect, message, platform}.
local where = "[tap_hold.catalog] keys[1] 'caps_lock'"
local cases = {
	{ function(_, k) k[1] = 3 end, "[tap_hold.catalog] keys[1] is not a table" },
	{ function(_, k) k[1].id = "" end, "[tap_hold.catalog] keys[1] has no id" },
	{ function(_, k) k[1].id = 3 end, "[tap_hold.catalog] keys[1] has no id" },
	{ function(_, k) k[2].id = "caps_lock" end, "'caps_lock' is listed twice" },
	{ function(_, k) k[1].hand = "up" end, where .. ": hand must be 'left' or 'right', got 'up'" },
	{ function(_, k) k[1].id = "nope" end, "'nope' has no key name" },
	{ function(_, k) k[1].hs = "" end, where .. ": hs must be a key id" },
	{ function(_, k) k[2].linux = "caps_lock" end, "the linux key 'caps_lock' is listed twice" },
	{ function(_, k) k[1].ahk, k[1].hs, k[1].linux = nil, nil, nil end, where .. " names no driver's key" },
	{ function(_, k) k[1].combinations = true end, where .. ": combinations may only be false" },
	{ function(_, k) k[1].colour = 1 end, where .. ": unknown field 'colour'" },
	{ function(t) t.catalog = nil end, "declare no [tap_hold.catalog] keys" },
	{ function(t) t.catalog.keys = {} end, "declare no [tap_hold.catalog] keys" },
	{ function(t) t.catalog.keys = 3 end, "declare no [tap_hold.catalog] keys" },
	{ function(_, k) k[1].hs = nil end, "[tap_hold.catalog] lists no key for 'hs'", "hs" },
}

local function catalog_refusals(helpers)
	helpers.it("refuses a catalogue with a defect, saying which", function()
		for index, case in ipairs(cases) do
			refused_bare(helpers, function() Catalog.for_platform(defaults(case[1]), case[3] or "linux") end, case[2], index)
		end
		refused_bare(helpers, function() Catalog.for_platform(3, "linux") end, "declare no [tap_hold.catalog] keys")
	end)

	helpers.it("refuses a rollover list that is not dense, known and once each", function()
		for index, keys in ipairs({ {}, 3 }) do
			refused_bare(helpers, function() Catalog.rollover_for_platform(defaults(function(t) t.rollover.keys = keys end), "linux") end,
				"[tap_hold.rollover] declares no keys", index)
		end
		refused_bare(helpers, function() Catalog.rollover_for_platform(defaults(function(t) t.rollover = 3 end), "linux") end,
			"[tap_hold.rollover] declares no keys")
		local invalid = "[tap_hold.rollover] contains an invalid or repeated key: "
		for index, case in ipairs({ { { "nope" }, "nope" }, { { 3 }, "3" }, { { "caps_lock", "caps_lock" }, "caps_lock" },
			{ { "caps_lock", x = "alt_gr" }, "alt_gr" }, { { "caps_lock", [0] = "alt_gr" }, "alt_gr" },
			{ { "caps_lock", [1.5] = "alt_gr" }, "alt_gr" }, { { "caps_lock", [3] = "alt_gr" }, "alt_gr" } }) do
			refused_bare(helpers, function() Catalog.rollover_for_platform(defaults(function(t) t.rollover.keys = case[1] end), "linux") end,
				invalid .. case[2], index)
		end
		-- Where the length operator finds the end of a holed list is the
		-- interpreter's choice: either refusal names the section.
		local holed = { "caps_lock", "caps_lock", "alt_gr" }
		holed[2] = nil
		refused_bare(helpers, function()
			Catalog.rollover_for_platform(defaults(function(t) t.rollover.keys = holed end), "linux")
		end, "[tap_hold.rollover] ")
	end)

	helpers.it("refuses retired delays that name no key or no time", function()
		local function retired(value) return defaults(function(t) t.retired_delays = value end) end
		refused_bare(helpers, function()
			Catalog.retired_delays(defaults(function(_, k) k[1].hand = "up" end))
		end, "hand must be")
		refused_bare(helpers, function() Catalog.retired_delays(retired(3)) end, "declare no [tap_hold.retired_delays]")
		refused_bare(helpers, function() Catalog.retired_delays(retired({ nope = 1 })) end,
			"[tap_hold.retired_delays] nope is not in [tap_hold.catalog]")
		for _, value in ipairs({ 0, -1, "1" }) do
			refused_bare(helpers, function() Catalog.retired_delays(retired({ caps_lock = value })) end,
				"[tap_hold.retired_delays] caps_lock must be a number of seconds above zero, got " .. tostring(value))
		end
		for _, data in ipairs({ 3, {}, { tap_hold = 3 }, { tap_hold = { catalog = 3 } }, { tap_hold = { catalog = {} } } }) do
			refused_bare(helpers, function() Catalog.retired_delays(data) end, "declare no [tap_hold.catalog] keys")
		end
	end)

	helpers.it("reads the shared file through the driver's reader", function()
		local text = '[tap_hold.catalog]\nkeys = [{ id = "caps_lock", hand = "left", linux = "caps_lock" }]\n'
			.. '[tap_hold.rollover]\nkeys = ["caps_lock"]\n[tap_hold.retired_delays]\ncaps_lock = 0.3\n'
		local function read() return text end
		helpers.assert_eq(#Catalog.load("x", "linux", read), 1)
		helpers.assert_eq(Catalog.load_rollover("x", "linux", read), { caps_lock = true })
		helpers.assert_eq(Catalog.load_retired_delays("x", "linux", read), { caps_lock = 0.3 })
		helpers.assert_true(Catalog.read_toml("x", read).tap_hold ~= nil)
		refused_bare(helpers, function() Catalog.read_toml("gone", function() return 3 end) end,
			"cannot read the shared tap-hold data: gone")
		refused_bare(helpers, function() Catalog.read_toml("bad", function() return "[[[" end) end,
			"the shared tap-hold data does not parse: bad")
		refused(helpers, function() Catalog.read_toml("x", nil) end, "the shared tap-hold data needs the driver's file reader")
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("hold options and key catalogue (" .. driver .. ") (hold-options-catalog)", function()
		option_cases(helpers)
		label_cases(helpers)
		catalog_cases(helpers)
		catalog_refusals(helpers)
	end)
end

return M
