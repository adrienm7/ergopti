--- _shared/tests/lua/layouts/sources/source_export_contract.lua

--- ==============================================================================
--- MODULE: Layout Source Export Contract
--- DESCRIPTION:
--- What the one conversion behind the Linux XKB and Windows KLC exports admits,
--- refuses and reports. A small keyboard (two character keys, one key XKB keeps)
--- is converted through the real reader and converter; each refusal is that
--- keyboard with one construct a symbols file cannot carry, and must name its
--- reason code before any text is produced. The converters' own output has its
--- contract in xkb_converter_contract.lua.
--- ==============================================================================

local M = {}

local Converter = require("layouts.engine.composer.xkb_converter")

-- A modifier on XKB's fifth level, and the names of the two types a conversion
-- writes, without and with it.
local LEVEL5 = { keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }
local SEVEN_LEVELS = Converter.level_plan(nil).name
local ELEVEN_LEVELS = Converter.level_plan(LEVEL5).name

-- The seven-level type of xkb_types.txt, reduced to what the conversion reads.
local TYPES = ([[
xkb_types {
    type "SEVEN_LEVELS" {
        modifiers = Shift + Lock + LevelThree + Control + Mod4;
        map[None] = Level1;
        map[Lock] = Level2;
        map[Shift] = Level3;
        map[Lock + Shift] = Level4;
        map[Control] = Level5;
        map[Mod4] = Level5;
        map[LevelThree] = Level6;
        map[Shift + LevelThree] = Level7;
        level_name[Level1] = "Base";
    };
};
]]):gsub("SEVEN_LEVELS", SEVEN_LEVELS)

local TEMPLATE = [[
xkb_symbols "template" {
	name[Group1]= "Template";
	key <AC01> { [] };
	key <AC02> { [] };
	include "level3(ralt_switch)"
};
]]

local KEYLAYOUT = [[
<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-1" name="Probe">
<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>
<modifierMap id="m" defaultIndex="0"/>
<keyMapSet id="s"><keyMap index="0"><key code="0" output="q"/></keyMap></keyMapSet>
</keyboard>
]]

--- A canonical layout: A types a (A under Shift), S is a dead acute, Return
--- (code 36, outside the keycode table) types its control character.
local function canonical()
	return {
		schema = 1, map_set = "s", default_index = 0,
		selects = { { index = 1, modifiers = { { required = { "shift" }, optional = {} } } } },
		key_map_sets = { { id = "s", key_maps = {
			{ index = 0, keys = { { code = 0, output = "a" }, { code = 1, action = "acute" }, { code = 36, output = "\r" } } },
			{ index = 1, keys = { { code = 0, output = "A" }, { code = 1, output = "S" } } },
		} } },
		actions = {
			{ id = "acute", whens = { { state = "none", next = "s_acute" }, { state = "s_acute", output = "´" } } },
		},
		terminators = { { state = "s_acute", output = "´" } },
	}
end

--- The conversion input of a layout, the assets given explicitly as callers do.
local function input_of(layout)
	return {
		canonical = layout, convention = "iso", layout_id = "probe", display_name = "Probe Display",
		keycodes = { conventions = { "iso", "ansi" }, keys = {
			{ code = "KeyA", xkb = "AC01", mac = 0 }, { code = "KeyS", xkb = "AC02", mac = { iso = 1, ansi = 2 } },
		} },
		keysyms = { a = "a", A = "A", S = "S", q = "q", ["´"] = "acute" },
		locale_extended_prefixes = {}, template = TEMPLATE, types = TYPES,
	}
end

--- Reading a layout, and which of the two inputs a conversion takes.
local function admission_cases(helpers, Export)
	helpers.it("reads a .keylayout into its canonical form, or names why it cannot", function()
		local result = Export.read({ xml = KEYLAYOUT })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(result.canonical.map_set, "s")
		helpers.assert_eq(result.canonical.key_map_sets[1].key_maps[1].keys[1].output, "q")
		local refused = Export.read({ xml = KEYLAYOUT:gsub('output="q"', 'action="gone"') })
		helpers.assert_eq(refused, { ok = false, reason = "undefined_key_action:gone" })
	end)

	helpers.it("converts the .keylayout text when no canonical form is given", function()
		local input = input_of(nil)
		input.xml = KEYLAYOUT
		local result = Export.xkb(input)
		helpers.assert_eq(result.ok, true)
		helpers.assert_contains(result.symbols, "[q,")
		input.xml = KEYLAYOUT:gsub('output="q"', 'action="gone"')
		helpers.assert_eq(Export.xkb(input), { ok = false, reason = "undefined_key_action:gone" })
	end)

	helpers.it("converts the canonical form rather than the text when both are given", function()
		local input = input_of(canonical())
		input.xml = "not a layout"
		helpers.assert_eq(Export.xkb(input).ok, true)
		input.canonical.map_set = "missing"
		input.xml = KEYLAYOUT
		helpers.assert_eq(Export.xkb(input), { ok = false, reason = "undefined_keymap_set" })
	end)
end

--- The result of a conversion that succeeds.
local function result_cases(helpers, Export, Json)
	helpers.it("answers the symbols, the Compose text and the types it was given", function()
		local result = Export.xkb(input_of(canonical()))
		helpers.assert_eq(result.ok, true)
		helpers.assert_contains(result.symbols, 'xkb_symbols "probe"')
		helpers.assert_contains(result.symbols, "Probe Display")
		helpers.assert_contains(result.symbols, 'key <AC01> { type[group1] = "' .. SEVEN_LEVELS .. '", [a,')
		helpers.assert_contains(result.compose, "<dead_acute>\t: \"´\"")
		helpers.assert_eq(result.types, TYPES, "without a fifth level the shipped types go out unchanged")
		-- Return keeps its own XKB key: it is listed, never converted or refused.
		helpers.assert_eq(Json.encode(result.system_key_codes), "[36]")
	end)

	helpers.it("reports the projection as lists, an empty one included", function()
		local projection = Export.xkb(input_of(canonical())).projection
		helpers.assert_eq(Json.encode(projection.source_levels),
			'[[],["caps"],["shift"],["shift","caps"],["command"],["option"],["shift","option"]]')
		-- Only Shift selects another map here, and XKB has a level for it, so both
		-- systems type the same under every combination.
		helpers.assert_eq(Json.encode(projection.modifier_differences), "[]")
		helpers.assert_eq(Json.encode(projection.empty_cells), "[]")
		helpers.assert_eq(Json.encode(projection.unbound_actions), "[]")
		helpers.assert_eq(Json.encode(projection.unreachable_actions), "[]")
		helpers.assert_true(Json.is_array(projection.source_levels), "the levels are a JSON list")
		for index, level in ipairs(projection.source_levels) do
			helpers.assert_true(Json.is_array(level), "level " .. index .. " is a JSON list")
		end
	end)

	helpers.it("reports the levels XKB cannot tell apart and the keys left empty", function()
		local layout = canonical()
		-- A map of its own for Shift + Command, which XKB puts on level 1 here,
		-- and a Shift map without the S key.
		layout.selects[2] = { index = 2, modifiers = { { required = { "shift", "command" }, optional = {} } } }
		layout.key_map_sets[1].key_maps[2].keys[2] = nil
		layout.key_map_sets[1].key_maps[3] = { index = 2, keys = { { code = 0, output = "z" }, { code = 1, action = "acute" } } }
		local projection = Export.xkb(input_of(layout)).projection
		helpers.assert_eq(Json.encode(projection.modifier_differences),
			'[{"key_codes":[0],"level":1,"modifiers":["shift","command"]}]')
		helpers.assert_eq(Json.encode(projection.empty_cells), '[{"key_codes":[1],"level":3}]')
		local difference = projection.modifier_differences[1]
		helpers.assert_true(Json.is_array(difference.modifiers) and Json.is_array(difference.key_codes)
			and Json.is_array(projection.empty_cells[1].key_codes), "nested lists are JSON lists too")
	end)

	helpers.it("writes the fifth level when the layout holds a modifier on it", function()
		local input = input_of(canonical())
		input.level5 = LEVEL5
		local result = Export.xkb(input)
		helpers.assert_eq(result.ok, true)
		helpers.assert_contains(result.types, '"' .. ELEVEN_LEVELS .. '"')
		helpers.assert_contains(result.symbols, 'type[group1] = "' .. ELEVEN_LEVELS .. '"')
		helpers.assert_contains(result.symbols, "<RCTL>")
		helpers.assert_eq(#result.projection.source_levels, 11)
	end)
end

--- Dead keys no projected key types.
local function unreachable_cases(helpers, Export, Json)
	--- The layout with a second dead key no key types, under the given id.
	local function with_unbound(id)
		local layout = canonical()
		layout.actions[2] = { id = id, whens = { { state = "none", output = "x" }, { state = "s_acute", output = "UNBOUND" } } }
		layout.actions[3] = { id = "tail", whens = { { state = "none", output = "S" }, { state = "s_acute", output = "TAIL" } } }
		layout.key_map_sets[1].key_maps[2].keys[2] = { code = 1, action = "tail" }
		return layout
	end

	helpers.it("leaves out and lists an action nothing types and no keysym names", function()
		local layout = with_unbound("mod3_only")
		local result = Export.xkb(input_of(layout))
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(Json.encode(result.projection.unbound_actions), '["mod3_only"]')
		helpers.assert_eq(Json.encode(result.projection.unreachable_actions), '["mod3_only"]')
		helpers.assert_true(not result.compose:find("UNBOUND", 1, true), "its transitions are not written")
		helpers.assert_contains(result.compose, "TAIL", "the actions beside it are")
		helpers.assert_eq(#layout.actions, 3, "the caller's layout is not changed")
	end)

	helpers.it("keeps an unbound action named by one character, which has a keysym", function()
		local result = Export.xkb(input_of(with_unbound("é")))
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(Json.encode(result.projection.unbound_actions), '["é"]')
		helpers.assert_eq(Json.encode(result.projection.unreachable_actions), "[]")
		helpers.assert_contains(result.compose, '<dead_acute> <U00E9>\t: "UNBOUND"')
	end)
end

--- Refusals of the assets a caller passes.
local function asset_refusals(helpers, Export)
	helpers.it("names the asset that cannot carry the conversion", function()
		for _, case in ipairs({
			{ "xkb_level5_plan", "the fifth level has no key", function(input) input.level5 = { keys = {} } end },
			{ "xkb_types", SEVEN_LEVELS, function(input)
				input.level5, input.types = LEVEL5, "xkb_types {};"
			end },
			{ "unknown keycode convention 'jis'", nil, function(input) input.convention = "jis" end },
			{ "xkb_conversion_failed", "bad id", function(input) input.layout_id = "bad id" end },
			{ "xkb_conversion_failed", "locale", function(input) input.locale_extended_prefixes = nil end },
		}) do
			local input = input_of(canonical())
			case[3](input)
			local result = Export.xkb(input)
			helpers.assert_eq({ result.ok, result.reason }, { false, case[1] })
			if case[2] ~= nil then helpers.assert_contains(result.detail, case[2], case[1]) end
		end
	end)

	helpers.it("keeps the text of an error that is not the converter's own", function()
		local input = input_of(canonical())
		input.level5 = 5
		local plan = Export.xkb(input)
		helpers.assert_eq({ plan.ok, plan.reason }, { false, "xkb_level5_plan" })
		helpers.assert_contains(plan.detail, "level5")
		input = input_of(canonical())
		input.level5, input.types = LEVEL5, nil
		local types = Export.xkb(input)
		helpers.assert_eq({ types.ok, types.reason }, { false, "xkb_types" })
		helpers.assert_contains(types.detail, "types")
	end)
end

--- Refusals of a layout construct XKB cannot carry.
local function construct_refusals(helpers, Export)
	helpers.it("refuses a control character wherever a character key or a dead key would type it", function()
		local acute = function(layout) return layout.actions[1] end
		for _, case in ipairs({
			{ { reason = "control_output_on_character_key", code = 0 },
				function(layout) layout.key_map_sets[1].key_maps[1].keys[1].output = "a\0" end },
			{ { reason = "control_output_on_character_key", code = 1 },
				function(layout) layout.key_map_sets[1].key_maps[2].keys[2].output = "\194\128" end },
			{ { reason = "control_output_on_character_key", code = 0 },
				function(layout) layout.key_map_sets[1].key_maps[1].keys[1].output = "\127" end },
			{ { reason = "control_action_identifier" }, function(layout)
				layout.actions[2] = { id = "bad\31", whens = { { state = "none", output = "x" } } }
			end },
			{ { reason = "control_state_identifier" }, function(layout) acute(layout).whens[2].state = "s\1" end },
			{ { reason = "control_state_identifier" }, function(layout) acute(layout).whens[1].next = "s\194\159" end },
			{ { reason = "control_output_in_action", action = "acute" },
				function(layout) acute(layout).whens[2].output = "\27" end },
			{ { reason = "action_without_neutral_transition", action = "acute" },
				function(layout) table.remove(acute(layout).whens, 1) end },
			{ { reason = "control_state_identifier" }, function(layout) layout.terminators[1].state = "s\2" end },
			{ { reason = "control_terminator", state = "s_acute" },
				function(layout) layout.terminators[1].output = "\t" end },
		}) do
			local layout = canonical()
			case[2](layout)
			case[1].ok = false
			helpers.assert_eq(Export.xkb(input_of(layout)), case[1], case[1].reason)
		end
	end)

	helpers.it("admits the characters on each side of the control ranges", function()
		-- Space, tilde and the no-break space are the first and last typed ones
		-- beside C0, DEL and C1.
		for _, text in ipairs({ " ", "~", "\194\160" }) do
			local layout = canonical()
			layout.key_map_sets[1].key_maps[1].keys[1].output = text
			layout.actions[1].whens[2].output = text
			layout.terminators[1].output = text
			helpers.assert_eq(Export.xkb(input_of(layout)).ok, true, string.format("%q", text))
		end
	end)

	helpers.it("refuses two results for one Compose sequence", function()
		local layout = canonical()
		-- Two keys typing the same character, with a different end each.
		layout.actions[2] = { id = "one", whens = { { state = "none", output = "S" }, { state = "s_acute", output = "1" } } }
		layout.actions[3] = { id = "two", whens = { { state = "none", output = "S" }, { state = "s_acute", output = "2" } } }
		layout.key_map_sets[1].key_maps[2].keys = { { code = 0, action = "one" }, { code = 1, action = "two" } }
		local result = Export.xkb(input_of(layout))
		helpers.assert_eq(result, { ok = false, reason = "compose_conflicts",
			conflicts = { { "<dead_acute> <S>", "1", "2" } } })
	end)

	helpers.it("refuses a character key the keycode table names no XKB key for", function()
		local layout = canonical()
		layout.key_map_sets[1].key_maps[1].keys[4] = { code = 102, output = "¥" }
		helpers.assert_eq(Export.xkb(input_of(layout)),
			{ ok = false, reason = "unplaced_character_keys", codes = { 102 } })
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Json = require("core.text.engine.json")
	local Export = require("layouts.engine.composer.source_export")
	helpers.describe("layout source export (shared contract)", function()
		admission_cases(helpers, Export)
		result_cases(helpers, Export, Json)
		unreachable_cases(helpers, Export, Json)
		asset_refusals(helpers, Export)
		construct_refusals(helpers, Export)
	end)
end

return M
