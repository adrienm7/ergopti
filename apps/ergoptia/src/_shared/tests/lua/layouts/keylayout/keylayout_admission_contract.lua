--- _shared/tests/lua/layouts/keylayout/keylayout_admission_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Admission Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.keylayout` accepts to convert into another
--- system's layout. The conversion form keeps only part of Apple's format, so
--- a source holding anything it would drop, or a reference that leads nowhere,
--- is refused with the stable reason the export reports, never converted into
--- a layout with silently empty keys.
--- ==============================================================================

local M = {}

local Keylayout = require("layouts.engine.composer.keylayout")

-- Every element, attribute and modifier the conversion keeps, each once.
local FULL = [[<?xml version="1.1" encoding="UTF-8"?>
<!DOCTYPE keyboard SYSTEM "file://localhost/KeyboardLayout.dtd">
<keyboard group="126" id="-7" name="Full" maxout="1">
<layouts><layout first="0" last="17" mapSet="s" modifiers="m"/></layouts>
<modifierMap id="m" defaultIndex="0">
<keyMapSelect mapIndex="0"><modifier keys="caps? command?"/><modifier/></keyMapSelect>
<keyMapSelect mapIndex="1"><modifier keys="anyShift anyOption? anyControl?"/></keyMapSelect>
</modifierMap>
<keyMapSet id="s">
<keyMap index="0"><key code="0" output="a"/><key code="1" action="d"/><key code="10" output=""/></keyMap>
<keyMap index="1" baseMapSet="s" baseIndex="0"/>
</keyMapSet>
<keyMapSet id="0"><keyMap index="0"/></keyMapSet>
<keyMapSet id="00"><keyMap index="0"><key code="1" output="b"/></keyMap></keyMapSet>
<actions><action id="d"><when state="none" next="x"/><when state="x" output="y"/></action></actions>
<terminators><when state="x" output=""/><when state="y"/></terminators>
</keyboard>
]]

--- FULL with its one occurrence of `from` replaced.
local function changed(from, to)
	local start, stop = FULL:find(from, 1, true)
	assert(start and not FULL:find(from, stop + 1, true), "the fixture holds this text exactly once: " .. from)
	return FULL:sub(1, start - 1) .. to .. FULL:sub(stop + 1)
end

local KEY_A = '<key code="0" output="a"/>'
local TRANSITION = '<when state="x" output="y"/>'

--- Asserts one refusal per case { text, reason }.
local function refused(helpers, cases)
	for _, case in ipairs(cases) do
		local admitted, reason = Keylayout.admit_conversion_source(case[1])
		helpers.assert_eq({ admitted, reason }, { false, case[2] }, case[2])
	end
end

--- Sources the conversion keeps whole.
local function admitted_cases(helpers)
	helpers.it("admits a source that uses only what the conversion keeps", function()
		local sources = {
			full = FULL, bom = "\239\187\191" .. FULL, bare = "<keyboard/>",
			commented = changed(KEY_A, KEY_A .. '<!-- <foreign>text</foreign> -->'),
			largest = changed('last="17"', 'last="2147483647"'), padded = changed('last="17"', 'last="0017"'),
			split = changed('<key code="1" action="d"/>', '<key code="1" action="d"></key>'),
		}
		for name, source in pairs(sources) do
			local admitted, reason = Keylayout.admit_conversion_source(source)
			helpers.assert_eq({ admitted, reason }, { true }, name)
		end
	end)
end

--- XML the reader cannot vouch for.
local function structure_cases(helpers)
	helpers.it("refuses a source whose XML is not a single closed keyboard", function()
		local non_text, reason = Keylayout.admit_conversion_source(nil)
		helpers.assert_eq({ non_text, reason }, { false, "keylayout_text" })
		refused(helpers, {
			{ "", "xml_incomplete" }, { "<keyboard>", "xml_incomplete" }, { FULL:gsub("</keyboard>", ""), "xml_incomplete" },
			{ "x" .. FULL, "xml_text_outside_attributes" }, { "<keyboard/>x", "xml_text_outside_attributes" }, { FULL .. "x", "xml_text_outside_attributes" },
			{ changed("<actions>", "x<actions>"), "xml_text_outside_attributes" },
			{ FULL .. '<?xml version="1.1"?>', "xml_declaration_position" },
			{ changed("<actions>", '<?xml version="1.1"?><actions>'), "xml_declaration_position" },
			{ changed("<actions>", '<!DOCTYPE keyboard SYSTEM "x"><actions>'), "xml_declaration_position" },
			{ changed("<actions>", "<actions <"), "xml_malformed_tag" }, { "<!DOCTYPE html><keyboard/>", "xml_malformed_tag" },
			{ changed("</actions>", "</actions/>"), "xml_self_closing_end_tag" },
			{ changed("</actions>", "</terminators>"), "xml_unbalanced:terminators" }, { "</keyboard>", "xml_unbalanced:keyboard" },
			{ FULL .. "<keyboard/>", "multiple_keyboards" },
		})
	end)

	helpers.it("refuses an element under the wrong parent", function()
		refused(helpers, {
			{ "<layouts/>", "parent:layouts" }, { changed(KEY_A, "<keyboard/>"), "parent:keyboard" },
			{ changed("<actions>", KEY_A .. "<actions>"), "parent:key" }, { changed(KEY_A, TRANSITION), "parent:when" },
			{ changed("<actions>", "<actions>" .. TRANSITION), "parent:when" },
		})
	end)

	helpers.it("refuses a second element where the conversion keeps one", function()
		refused(helpers, {
			{ changed("<actions>", "<layouts/><actions>"), "multiple_layouts" },
			{ changed("</layouts>", "<layout/></layouts>"), "multiple_layout" },
			{ changed("</modifierMap>", '</modifierMap><modifierMap id="n"/>'), "multiple_modifierMap" },
			{ changed("</actions>", "</actions><actions/>"), "multiple_actions" },
			{ changed("</terminators>", "</terminators><terminators/>"), "multiple_terminators" },
			{ changed("</keyMapSet>\n<actions>", '</keyMapSet><keyMapSet id="s"/><actions>'), "duplicate:keyMapSet:s" },
			{ changed('<keyMap index="1" baseMapSet="s" baseIndex="0"/>', '<keyMap index="000"/>'), "duplicate:keyMap:0" },
			{ changed(KEY_A, '<key code="01" output="a"/>'), "duplicate:key:1" },
			{ changed("</action>", '</action><action id="d"/>'), "duplicate:action:d" },
			{ changed("</action>", '<when state="x" output="z"/></action>'), "duplicate:when:x" },
		})
	end)
end

--- Values the conversion form cannot hold.
local function value_cases(helpers)
	helpers.it("refuses an element or an attribute the conversion drops", function()
		refused(helpers, {
			{ changed(KEY_A, "<foreign/>"), "element:foreign" }, { changed(KEY_A, '<key code="0" output="a" note="n"/>'), "attribute:key.note" },
			{ changed("</actions>", '</actions id="x">'), "attribute:actions.id" }, { changed("</action>", '</action id="d">'), "attribute:action.id" },
			{ changed(KEY_A, '<key code="0" code="2" output="a"/>'), "duplicate_attribute:key.code" },
		})
	end)

	helpers.it("refuses a number that is not a plain 31-bit integer", function()
		local wrong = {
			{ 'first="0"', "first", "layout" }, { 'last="17"', "last", "layout" }, { 'defaultIndex="0"', "defaultIndex", "modifierMap" },
			{ 'mapIndex="1"', "mapIndex", "keyMapSelect" }, { 'index="1"', "index", "keyMap" }, { 'baseIndex="0"', "baseIndex", "keyMap" },
			{ 'code="10"', "code", "key" },
		}
		for _, field in ipairs(wrong) do
			for _, value in ipairs({ "-1", "0x1", "1.5", "", "1 ", "2147483648" }) do
				-- The leading space keeps index apart from baseIndex.
				refused(helpers, { { changed(" " .. field[1], " " .. field[2] .. '="' .. value .. '"'),
					"numeric_attribute:" .. field[3] .. "." .. field[2] } })
			end
		end
	end)

	helpers.it("refuses a key, a modifier or a transition with more than one reading", function()
		refused(helpers, {
			{ changed("caps? command?", "caps? rightShift?"), "modifier:rightShift?" }, { changed("caps? command?", "caps??"), "modifier:caps??" },
			{ changed("caps? command?", "shift"), "modifier:shift" }, { changed("caps? command?", "option"), "modifier:option" },
			{ changed("caps? command?", "control"), "modifier:control" },
			{ changed(KEY_A, '<key code="0"/>'), "key_output_kind" }, { changed(KEY_A, '<key code="0" output="a" action="d"/>'), "key_output_kind" },
			{ changed('baseMapSet="s" baseIndex="0"', 'baseMapSet="s"'), "base_without_index" },
			{ changed(TRANSITION, '<when output="y"/>'), "when_without_state" }, { changed(TRANSITION, '<when state="x"/>'), "empty_action_transition" },
			{ changed(TRANSITION, '<when state="x" output=""/>'), "empty_action_transition" },
			{ changed(TRANSITION, '<when state="x" next=""/>'), "empty_action_transition" },
			{ changed(TRANSITION, '<when state="x" output="" next="y"/>'), "empty_action_transition" },
			{ changed(TRANSITION, '<when state="x" output="y" next=""/>'), "empty_action_transition" },
			{ changed(TRANSITION, '<when state="x" output="y" next="z"/>'), "simultaneous_output_and_next" },
			{ changed('<when state="y"/>', '<when state="y" next="z"/>'), "terminator_next" },
		})
		helpers.assert_eq(Keylayout.admit_conversion_source(changed(' baseMapSet="s"', "")), true, "a base in the same set")
	end)
end

--- A canonical form with a base chain, a selected keyMap and an action.
local function canonical()
	return {
		schema = 1, map_set = "s", default_index = 0, selects = { { index = 1, modifiers = {} } },
		key_map_sets = {
			{ id = "s", key_maps = {
				{ index = 0, keys = { { code = 0, output = "a" }, { code = 1, action = "d" } } },
				{ index = 1, base = { set = "b", index = 5 }, keys = {} },
			} },
			{ id = "b", key_maps = { { index = 5, base = { set = "s", index = 0 }, keys = {} } } },
		},
		actions = { { id = "d", whens = {} } }, terminators = {},
	}
end

--- References of the canonical form.
local function reference_cases(helpers)
	helpers.it("refuses a canonical form whose references lead nowhere", function()
		local cases = {
			{ "canonical_schema", function(form) form.schema = 2 end }, { "canonical_field:selects", function(form) form.selects = nil end },
			{ "canonical_field:key_map_sets", function(form) form.key_map_sets = "s" end },
			{ "canonical_field:actions", function(form) form.actions = nil end },
			{ "canonical_field:terminators", function(form) form.terminators = nil end },
			{ "undefined_keymap_set", function(form) form.map_set = "x" end },
			{ "undefined_default_keymap", function(form) form.default_index = 5 end },
			{ "undefined_selected_keymap:5", function(form) form.selects[2] = { index = 5 } end },
			{ "undefined_base_keymap", function(form) form.key_map_sets[1].key_maps[2].base.set = "x" end },
			{ "undefined_base_keymap", function(form) form.key_map_sets[1].key_maps[2].base.index = 0 end },
			{ "undefined_key_action:e", function(form) form.key_map_sets[2].key_maps[1].keys[1] = { code = 3, action = "e" } end },
			{ "cyclic_base_keymap", function(form) form.key_map_sets[1].key_maps[1].base = { set = "s", index = 1 } end },
			{ "cyclic_base_keymap", function(form) form.key_map_sets[1].key_maps[1].base = { set = "s", index = 0 } end },
		}
		for _, case in ipairs(cases) do
			local form = canonical()
			case[2](form)
			local result, reason = Keylayout.admit_canonical(form)
			helpers.assert_eq({ result == nil, reason }, { true, case[1] }, case[1])
		end
		local result, reason = Keylayout.admit_canonical(nil)
		helpers.assert_eq({ result == nil, reason }, { true, "canonical_schema" }, "no form at all")
	end)

	helpers.it("returns the canonical form itself when every reference resolves", function()
		local form = canonical()
		local result, reason = Keylayout.admit_canonical(form)
		helpers.assert_true(result == form, "the form is passed on")
		helpers.assert_nil(reason)
	end)

	helpers.it("converts a file only when it is admitted, readable and resolved", function()
		local parsed, reason = Keylayout.parse_conversion(FULL)
		helpers.assert_nil(reason)
		helpers.assert_eq({ parsed.name, parsed.map_set, #parsed.key_map_sets }, { "Full", "s", 3 })
		local cases = {
			{ changed(KEY_A, "<foreign/>"), "unsupported_keylayout:element:foreign" },
			{ changed('<keyMapSet id="s">', "<keyMapSet>"), "keylayout_parse:keyMapSet without id" },
			{ changed('action="d"', 'action="e"'), "undefined_key_action:e" },
		}
		for _, case in ipairs(cases) do
			parsed, reason = Keylayout.parse_conversion(case[1])
			helpers.assert_eq({ parsed == nil, reason }, { true, case[2] })
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout conversion admission (shared contract)", function()
		admitted_cases(helpers)
		structure_cases(helpers)
		value_cases(helpers)
		reference_cases(helpers)
	end)
end

return M
