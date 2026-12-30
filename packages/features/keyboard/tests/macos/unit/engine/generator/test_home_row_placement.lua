--- tests/unit/keyboard/engine/generator/test_home_row_placement.lua

--- ==============================================================================
--- MODULE: Where The Home Row Rules Go (macOS)
--- DESCRIPTION:
--- Karabiner runs the first rule that takes a key: the home row's go before the
--- layer's own and before the general tap-holds, after the keys a keyboard sets
--- apart and the tap dances, and its typing rule goes last.
--- ==============================================================================

local helpers = require("tests.helpers")

local Events = require("tap_hold.engine.home_row_events")
local Rules = require("tap_hold.engine.home_row_rules")

local FLOW = { spacebar = true, q = true }

--- A rule of one key, which sends another.
local function rule(name, from, to)
	return { description = name, manipulators = { { type = "basic", from = { key_code = from }, to = to } } }
end

local function names(rules)
	local out = {}
	for index, one in ipairs(rules) do out[index] = one.description end
	return table.concat(out, " ")
end

--- Places the home row among `rules`; `sets` names each one's part.
local function placed(rules, sets, built)
	local among = { apart = {}, tap_holds = {}, dances = {}, owned = {}, layer = sets.layer }
	for _, one in ipairs(sets.apart or {}) do among.apart[#among.apart + 1] = { rule = one } end
	for _, one in ipairs(sets.tap_holds or {}) do among.tap_holds[one] = true end
	for _, one in ipairs(sets.dances or {}) do among.dances[one] = true end
	built = built or { on_layer = rule("ON_LAYER"), keys = rule("KEYS"), typing = rule("TYPING") }
	return Rules.place(rules, built, { flow = FLOW, prior_idle_ms = 125 }, among), among.owned, built
end

local function order_cases()
	helpers.it("goes before the layer and the first general tap-hold, and types last", function()
		local layer, other, dance, apart = rule("layer"), rule("other"), rule("dance"), rule("apart")
		local first, second = rule("first"), rule("second")
		local ordered, owned, built = placed({ other, apart, layer, dance, first, second },
			{ layer = layer, apart = { apart }, dances = { dance }, tap_holds = { dance, apart, first, second } })
		helpers.assert_eq(names(ordered), "other apart ON_LAYER layer dance KEYS first second TYPING")
		helpers.assert_eq({ owned[built.on_layer], owned[built.keys], owned[built.typing], owned[first] }, { true, true, true })
	end)

	helpers.it("goes after every rule when no tap-hold is general", function()
		local other, dance = rule("other"), rule("dance")
		helpers.assert_eq(names((placed({ other, dance }, { dances = { dance }, tap_holds = { dance } }))), "other ON_LAYER dance KEYS TYPING")
		helpers.assert_eq(names((placed({}, {}))), "ON_LAYER KEYS TYPING")
	end)

	helpers.it("adds nothing for a part the settings leave out", function()
		local layer, general = rule("layer"), rule("general")
		local ordered, owned = placed({ layer, general }, { layer = layer, tap_holds = { general } }, {})
		helpers.assert_eq({ names(ordered), next(owned) }, { "layer general" })
	end)
end

local function typing_cases()
	local typing = Events.set_instant("typing_until", 125)

	helpers.it("has each general tap-hold of the text say that the user types, first of all", function()
		local space, letter, tab = rule("space", "spacebar", { { key_code = "a" } }), rule("letter", "q", {}), rule("tab", "tab", {})
		placed({ space, letter, tab }, { tap_holds = { space, letter, tab } })
		helpers.assert_eq(space.manipulators[1].to, { typing, { key_code = "a" } })
		helpers.assert_eq({ letter.manipulators[1].to, tab.manipulators[1].to }, { { typing }, {} })
	end)

	helpers.it("leaves alone a key set apart, a dance, another rule and one that sends nothing", function()
		local apart, dance, other = rule("apart", "spacebar", {}), rule("dance", "spacebar", {}), rule("other", "spacebar", {})
		local silent, empty = rule("silent", "spacebar"), { description = "empty" }
		local ordered = placed({ apart, dance, other, silent, empty },
			{ apart = { apart }, dances = { dance }, tap_holds = { apart, dance, silent, empty } })
		helpers.assert_eq({ apart.manipulators[1].to, dance.manipulators[1].to, other.manipulators[1].to, silent.manipulators[1].to },
			{ {}, {}, {} })
		helpers.assert_eq(names(ordered), "ON_LAYER apart dance other KEYS silent empty TYPING")
	end)
end

--- The machine's settings for `f`, a Ctrl of the left hand, and `q`, a letter.
local function settings(over)
	local all = { tap_hold = true, opposite_hand = true, hold_ms = 200, prior_idle_ms = 125, quick_tap_ms = 150, lone_tap_ms = 500,
		escape = "escape", codes = { f = true, q = true }, keys = { f = "ctrl" }, hands = { f = "left", q = "left" },
		flow = { f = true, q = true }, one_shot = {} }
	for name, value in pairs(over or {}) do all[name] = value end
	return all
end

local function build_cases()
	helpers.it("names each rule, and builds none for a part that is off", function()
		local all = Rules.build(settings({ one_shot = { f = true } }), "layer_active")
		helpers.assert_eq({ all.on_layer.description, all.keys.description, all.typing.description },
			{ "Home row: one-shot modifiers on the layer", "Home row: modifiers", "Home row: typing" })
		helpers.assert_eq(Rules.build(settings({ tap_hold = false }), "layer_active"), {})
		local held = Rules.build(settings({ flow = { f = true } }), "layer_active")
		helpers.assert_eq({ held.on_layer, held.typing, held.keys ~= nil }, { nil, nil, true })
	end)

	helpers.it("writes what Karabiner takes: basic manipulators and whole numbers", function()
		local function whole(entry)
			if type(entry) ~= "table" then return end
			if entry.type == "variable_if" or entry.type == "variable_unless" then
				helpers.assert_eq(math.type(entry.value), "integer", entry.name)
			end
			for _, inner in pairs(entry) do whole(inner) end
		end
		for _, opposite in ipairs({ true, false }) do
			local all = Rules.build(settings({ one_shot = { f = true }, opposite_hand = opposite }), "layer_active")
			for _, name in ipairs({ "on_layer", "keys", "typing" }) do
				for _, manipulator in ipairs(all[name].manipulators) do
					helpers.assert_eq(manipulator.type, "basic")
					whole(manipulator)
				end
			end
		end
	end)

	helpers.it("arms nothing for a one-shot key without a modifier: Escape stands alone", function()
		local all = Rules.build(settings({ one_shot = { q = true }, tap_hold = false }), "layer_active")
		local taken = {}
		for index, manipulator in ipairs(all.on_layer.manipulators) do taken[index] = manipulator.from.key_code end
		helpers.assert_eq(taken, { "escape" })
	end)

	helpers.it("waits for a one-shot's tap as long as it takes", function()
		local all = Rules.build(settings({ one_shot = { f = true } }), "layer_active")
		helpers.assert_eq(all.on_layer.manipulators[2].parameters, { ["basic.to_if_alone_timeout_milliseconds"] =
			require("core.timing.engine.timings").ms("tap_hold", "karabiner_unlimited_ms") })
	end)

	helpers.it("refuses a home row key that belongs to no hand, naming it", function()
		local ok, err = pcall(Rules.build, settings({ hands = { q = "left" } }), "layer_active")
		helpers.assert_true(not ok and tostring(err):find("f has no hand", 1, true) ~= nil, tostring(err))
	end)
end

helpers.describe("the order of the home row rules (home-row-placement)", order_cases)
helpers.describe("the typing the home row hears of (home-row-placement)", typing_cases)
helpers.describe("the parts of the home row rules (home-row-placement)", build_cases)
