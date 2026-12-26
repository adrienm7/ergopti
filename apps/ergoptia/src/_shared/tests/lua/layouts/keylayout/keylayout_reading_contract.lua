--- _shared/tests/lua/layouts/keylayout/keylayout_reading_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Reading Contract
--- DESCRIPTION:
--- The rules `layouts.engine.composer.keylayout` reads a whole .keylayout with
--- that the shared corpus does not single out: which definition wins, where an
--- element stops applying, what an absent attribute means and the reason given
--- for each refused file.
--- ==============================================================================

local M = {}

local Keylayout = require("layouts.engine.composer.keylayout")

local LAYOUTS = '<layouts><layout first="0" mapSet="s" modifiers="m"/></layouts>'
local MODIFIERS = '<modifierMap id="m"/>'
local SET = '<keyMapSet id="s"/>'

--- Parses a file that must be readable.
local function read(helpers, text)
	local parsed, err = Keylayout.parse(text)
	helpers.assert_nil(err, text)
	return parsed
end

--- The one keyMapSet of a file holding `content`.
local function key_maps(helpers, content)
	return read(helpers, LAYOUTS .. MODIFIERS .. '<keyMapSet id="s">' .. content .. "</keyMapSet>").key_map_sets[1].key_maps
end

--- The modifierMap and the default layout.
local function selection_cases(helpers)
	helpers.it("reads an empty layout with every absent attribute at its default", function()
		helpers.assert_eq(read(helpers, "<keyboard>" .. LAYOUTS .. MODIFIERS .. SET), {
			schema = 1, name = "", map_set = "s", default_index = 0, selects = {},
			key_map_sets = { { id = "s", key_maps = {} } }, actions = {}, terminators = {},
		})
		helpers.assert_eq(read(helpers, LAYOUTS .. MODIFIERS .. SET).name, "", "no <keyboard> at all")
	end)

	helpers.it("folds every modifier token, required over optional", function()
		local cases = {
			{ "shift", { "shift" }, {} }, { "rightShift", { "shift" }, {} }, { "anyShift", { "shift" }, {} },
			{ "option", { "option" }, {} }, { "rightOption", { "option" }, {} }, { "anyOption", { "option" }, {} },
			{ "control", { "control" }, {} }, { "rightControl", { "control" }, {} }, { "anyControl", { "control" }, {} },
			{ "command", { "command" }, {} }, { "caps", { "caps" }, {} },
			{ "shift option\tcaps command control", { "caps", "command", "control", "option", "shift" }, {} },
			{ "shift? anyOption? caps?", {}, { "caps", "option", "shift" } },
			{ "shift rightShift? caps?", { "shift" }, { "caps" } }, { "", {}, {} },
		}
		for _, case in ipairs(cases) do
			local parsed = read(helpers, LAYOUTS .. '<modifierMap id="m"><keyMapSelect mapIndex="2"><modifier keys="' .. case[1]
				.. '"/></keyMapSelect></modifierMap>' .. SET)
			helpers.assert_eq(parsed.selects, { { index = 2, modifiers = { { required = case[2], optional = case[3] } } } }, case[1])
		end
	end)

	helpers.it("applies a select and its modifiers only inside their own element", function()
		local parsed = read(helpers, LAYOUTS .. '<keyMapSelect mapIndex="8"/><modifier keys="caps"/><modifierMap id="m" defaultIndex="4">'
			.. '<keyMapSelect mapIndex="1"><modifier/></keyMapSelect><modifier keys="caps"/></modifierMap><keyMapSelect mapIndex="9"/>' .. SET)
		helpers.assert_eq(parsed.default_index, 4)
		helpers.assert_eq(parsed.selects, { { index = 1, modifiers = { { required = {}, optional = {} } } } })
	end)

	helpers.it("takes the last modifierMap of an id and the first default layout", function()
		local parsed = read(helpers, '<layout first="1" mapSet="no" modifiers="no"/><layout first="0" mapSet="s" modifiers="m"/>'
			.. '<layout first="0" mapSet="no" modifiers="no"/><modifierMap id="m" defaultIndex="1"><keyMapSelect mapIndex="1"/></modifierMap>'
			.. '<modifierMap id="m" defaultIndex="2"><keyMapSelect mapIndex="3"/></modifierMap>' .. SET)
		helpers.assert_eq({ parsed.map_set, parsed.default_index }, { "s", 2 })
		helpers.assert_eq(parsed.selects, { { index = 3, modifiers = {} } })
	end)
end

--- The keyMaps and their keys.
local function key_map_cases(helpers)
	helpers.it("merges repeated sets and keyMaps, the last base winning", function()
		local parsed = read(helpers, LAYOUTS .. MODIFIERS .. '<keyMapSet id="b"/><keyMapSet id="s"><keyMap index="3" baseIndex="1"><key code="1" output="a"/></keyMap>'
			.. '<keyMap index="2"/></keyMapSet><keyMapSet id="s"><keyMap index="3" baseMapSet="b" baseIndex="5"><key code="1" output="z"/>'
			.. '<key code="0" action="d"/></keyMap><keyMap index="3"/></keyMapSet>')
		helpers.assert_eq(parsed.key_map_sets, { { id = "b", key_maps = {} }, { id = "s", key_maps = {
			{ index = 3, base = { set = "b", index = 5 }, keys = { { code = 1, output = "a" }, { code = 0, action = "d" } } },
			{ index = 2, keys = {} },
		} } })
	end)

	helpers.it("reads a key only inside an open keyMap of an open set", function()
		local stray = '<key code="9" output="no"/>'
		helpers.assert_eq(key_maps(helpers, stray .. '<keyMap index="0"/>' .. stray .. '<keyMap index="1"><note/><key code="2" output="b"/></keyMap>' .. stray),
			{ { index = 0, keys = {} }, { index = 1, keys = { { code = 2, output = "b" } } } })
		local open_map = key_maps(helpers, '<keyMap index="0"></keyMapSet>' .. stray .. '<keyMap index="1"/><keyMapSet id="s">')
		helpers.assert_eq(open_map, { { index = 0, keys = {} } }, "a closed set takes no more keys or keyMaps")
	end)

	helpers.it("reads no element in loose text that only looks like one", function()
		helpers.assert_eq(key_maps(helpers, '<keyMap index="0"> key code="5" output="n"/> <key code="6" output="y"/></keyMap>')[1].keys,
			key_maps(helpers, '<keyMap index="0"><key code="6" output="y"/></keyMap>')[1].keys)
	end)

	helpers.it("reads a hexadecimal code whatever its digits and leading zeros", function()
		for _, case in ipairs({ { "0xF", 15 }, { "0x8", 8 }, { "0x00000000000000000A", 10 }, { "0x007FFFFFFFFFFFFFFF", tonumber("0x7FFFFFFFFFFFFFFF") },
			{ "0x0", 0 } }) do
			helpers.assert_eq(key_maps(helpers, '<keyMap index="0"><key code="' .. case[1] .. '" output="a"/></keyMap>')[1].keys[1].code,
				case[2], case[1])
		end
	end)

	helpers.it("prefers a key's output to its action and skips a key with neither", function()
		helpers.assert_eq(key_maps(helpers, '<keyMap index="0"><key code="1"/><key code="2" action="x" output=""/><key code="1" output="&lt;"/></keyMap>'),
			{ { index = 0, keys = { { code = 2, output = "" }, { code = 1, output = "<" } } } })
	end)
end

--- The actions and the terminators.
local function action_cases(helpers)
	helpers.it("reads each action's transitions, the first definition winning", function()
		local parsed = read(helpers, LAYOUTS .. MODIFIERS .. SET .. '<when state="lost" output="no"/><actions><action id="b"><note output="no"/><when output="1"/>'
			.. '<when state="none" output="2"/><when state="q" output="" next="r"/></action><when state="lost" output="no"/>'
			.. '<action id="e"/><when state="lost" output="no"/><action id="b"><when state="new" output="no"/></action>'
			.. '<action id="a"><when state="q" output="3" next="w"/></action></actions>')
		helpers.assert_eq(parsed.actions, {
			{ id = "b", whens = { { state = "none", output = "1" }, { state = "q", next = "r" } } },
			{ id = "e", whens = {} },
			{ id = "a", whens = { { state = "q", output = "3", next = "w" } } },
		})
		helpers.assert_eq(parsed.terminators, {})
		local unclosed = read(helpers, LAYOUTS .. MODIFIERS .. SET .. '<action id="b"><when output="1"/><action id="b"><when state="new" output="no"/>')
		helpers.assert_eq(unclosed.actions, { { id = "b", whens = { { state = "none", output = "1" } } } }, "the repeated action adds nothing")
	end)

	helpers.it("reads the terminators only inside their element", function()
		local parsed = read(helpers, LAYOUTS .. MODIFIERS .. SET .. '<when state="before" output="no"/><terminators><note state="n"/><when state="z" output="^"></when>'
			.. '<when output="no"/><when state="a"/><when state="z" output="no"/></terminators><when state="after" output="no"/>')
		helpers.assert_eq(parsed.terminators, { { state = "z", output = "^" }, { state = "a", output = "" } })
		helpers.assert_eq(parsed.actions, {})
	end)
end

--- The files refused, and the tolerated noise around the elements.
local function refusal_cases(helpers)
	helpers.it("names why a file cannot be read", function()
		local cases = {
			{ "<layouts/>", 'no <layout first="0"> element' },
			{ '<layout first="0" modifiers="m"/>' .. MODIFIERS .. SET, "keyMapSet '' is not defined" },
			{ '<layout first="0" mapSet="s"/>' .. MODIFIERS .. SET, "modifierMap '' is not defined" },
			{ '<layout first="0" mapSet="x" modifiers="y"/>' .. MODIFIERS .. SET, "keyMapSet 'x' is not defined" },
			{ '<layout first="0" mapSet="s" modifiers="y"/>' .. MODIFIERS .. SET, "modifierMap 'y' is not defined" },
			{ "<modifierMap/>", "modifierMap without id" },
			{ '<modifierMap id="m" defaultIndex="x"/>', "modifierMap without a valid defaultIndex" },
			{ '<modifierMap id="m"><keyMapSelect/>', "keyMapSelect without mapIndex" },
			{ '<modifierMap id="m"><keyMapSelect mapIndex="1"><modifier keys="caps hyper?"/>', "unknown modifier token 'hyper?'" },
			{ "<keyMapSet/>", "keyMapSet without id" },
			{ '<keyMapSet id="s"><keyMap/>', "keyMap without index" },
			{ '<keyMapSet id="s"><keyMap index="1" baseIndex="x"/>', "keyMap with a non-numeric baseIndex" },
			{ '<keyMapSet id="s"><keyMap index="1"><key/>', "key without code" },
			{ "<action/>", "action without id" },
			{ "<x/>\n\n<!--\n--><keyMap index=1>", "malformed tag on line 3 of the comment-free text" },
			{ "\n<keyMap index=1>", "malformed tag on line 2 of the comment-free text" },
			{ "</keyMap index>", "malformed tag on line 1 of the comment-free text" },
		}
		for _, case in ipairs(cases) do
			local parsed, err = Keylayout.parse(case[1])
			helpers.assert_eq({ parsed == nil, err }, { true, case[2] }, case[1])
		end
		local parsed, err = Keylayout.parse(12)
		helpers.assert_eq({ parsed == nil, err }, { true, "keylayout text must be a string" })
	end)

	helpers.it("refuses a malformed tag of every element it reads and skips any other", function()
		for _, name in ipairs({ "keyboard", "layouts", "layout", "modifierMap", "keyMapSelect", "modifier", "keyMapSet", "keyMap",
			"key", "actions", "action", "when", "terminators" }) do
			local _, err = Keylayout.parse("<" .. name .. " =>" .. LAYOUTS .. MODIFIERS .. SET)
			helpers.assert_eq(err, "malformed tag on line 1 of the comment-free text", name)
		end
		for _, noise in ipairs({ "<", "<<", "< key =>", "<keys =>", "<keyboard2 =>", "<other =>", "<other/>" }) do
			helpers.assert_eq(read(helpers, noise .. '<layout first="0" mapSet="s" modifiers="m"/>' .. MODIFIERS .. SET).map_set, "s", noise)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout reading rules (shared contract)", function()
		selection_cases(helpers)
		key_map_cases(helpers)
		action_cases(helpers)
		refusal_cases(helpers)
	end)
end

return M
