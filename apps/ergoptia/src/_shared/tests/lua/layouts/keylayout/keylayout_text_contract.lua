--- _shared/tests/lua/layouts/keylayout/keylayout_text_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Text Contract
--- DESCRIPTION:
--- The text helpers of `layouts.engine.composer.keylayout` a .keylayout editor
--- works with: comments, one tag, character references, and the byte positions
--- of the elements. The number-row rewrite cuts and pastes the file at these
--- positions, so an offset wrong by one byte corrupts the layout it installs.
--- ==============================================================================

local M = {}

local Keylayout = require("layouts.engine.composer.keylayout")

--- What a tag reads, without the fields a case does not name.
local function tag_cases(helpers)
	helpers.it("reads one tag with its attributes and the byte after it", function()
		local cases = {
			{ "<key>", { closing = false, name = "key", attrs = {}, self_closing = false, next = 6 } },
			{ "</key>", { closing = true, name = "key", attrs = {}, self_closing = false, next = 7 } },
			{ "<key/>x", { closing = false, name = "key", attrs = {}, self_closing = true, next = 7 } },
			{ "<h1 />", { closing = false, name = "h1", attrs = {}, self_closing = true, next = 7 } },
			{ "<a b=\"1\" c='2'>", { closing = false, name = "a", attrs = { b = "1", c = "2" }, self_closing = false, next = 16 } },
			{ "<a\n\tb = \"1\" >", { closing = false, name = "a", attrs = { b = "1" }, self_closing = false, next = 14 } },
			{ "<a b=\"it's\" c='\"'/>", { closing = false, name = "a", attrs = { b = "it's", c = '"' }, self_closing = true, next = 20 } },
			{ '<a b="">', { closing = false, name = "a", attrs = { b = "" }, self_closing = false, next = 9 } },
			{ '<a b="x>y</z">', { closing = false, name = "a", attrs = { b = "x>y</z" }, self_closing = false, next = 15 } },
			{ '<a xml:l_a.n-g2="1">', { closing = false, name = "a", attrs = { ["xml:l_a.n-g2"] = "1" }, self_closing = false, next = 21 } },
			{ '<a b="1" c="3" b="2">', { closing = false, name = "a", attrs = { b = "2", c = "3" }, duplicate_attribute = "b",
				self_closing = false, next = 22 } },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Keylayout.match_tag(case[1], 1), case[2], case[1]) end
		helpers.assert_eq(Keylayout.match_tag('<a/><key code="7"/>', 5),
			{ closing = false, name = "key", attrs = { code = "7" }, self_closing = true, next = 20 }, "a later tag")
	end)

	helpers.it("reads nothing where the text is not a tag", function()
		for _, text in ipairs({ "<", "< key>", "<1>", "<!-- x -->", "<?xml?>", "<key", "<key b>", "<key b=1>", '<key b="1>',
			'<key b="1"c="2">', "<key/ >", "<key //>", '<key 1="2">', "<key b='1\">", "<//key>" }) do
			helpers.assert_nil(Keylayout.match_tag(text, 1), text)
		end
	end)
end

--- Character references inside attribute values.
local function entity_cases(helpers)
	helpers.it("decodes the character references of a value into UTF-8", function()
		local cases = {
			{ "&lt;&gt;&amp;&quot;&apos;", "<>&\"'" }, { "a&amp;b", "a&b" }, { "&amp;lt;", "&lt;" },
			{ "&#x7F;", "\127" }, { "&#x80;", "\194\128" }, { "&#xe9;", "\195\169" }, { "&#233;", "\195\169" },
			{ "&#x7FF;", "\223\191" }, { "&#x800;", "\224\160\128" }, { "&#x2605;", "\226\152\133" }, { "&#xFFFF;", "\239\191\191" },
			{ "&#x10000;", "\240\144\128\128" }, { "&#x1F600;", "\240\159\152\128" }, { "&#x8A8D5;", "\242\138\163\149" },
			{ "&#55295;", "\237\159\191" }, { "&#57344;", "\238\128\128" }, { "&#1114111;", "\244\143\191\191" },
			{ "&#x3FFFF;", "\240\191\191\191" }, { "&#x40000;", "\241\128\128\128" }, { "&#x0;", "\0" }, { "&#00;", "\0" },
			{ "&#x000000041;", "A" }, { "&#0000000065;", "A" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Keylayout.match_tag('<a b="' .. case[1] .. '">', 1).attrs.b, case[2], case[1])
		end
	end)

	helpers.it("refuses a reference outside Unicode with the reason alone", function()
		for _, text in ipairs({ "&#x110000;", "&#x1000000;", "&#1114112;", "&#10000000;", "&#xD800;", "&#xDFFF;" }) do
			helpers.assert_eq(helpers.assert_throws(function() Keylayout.match_tag('<a b="' .. text .. '">', 1) end),
				"numeric character reference is outside the supported Unicode scalar domain", text)
		end
	end)

	helpers.it("keeps a reference it does not know as written", function()
		for _, text in ipairs({ "&nbsp;", "&amp", "&#x;", "&#xG1;", "&#12a;", "&x41;", "&;", "&#;", "& amp;", "&41;" }) do
			helpers.assert_eq(Keylayout.match_tag('<a b="' .. text .. '">', 1).attrs.b, text, text)
		end
	end)
end

--- Comments and the <key> elements of one keyMap.
local function content_cases(helpers)
	helpers.it("drops every closed comment and keeps an open one", function()
		local cases = {
			{ "plain", "plain" }, { "a<!-- b -->c", "ac" }, { "<!--a-->b<!--c-->d", "bd" }, { "a<!---->b", "ab" },
			{ "a<!--> b -->c", "ac" }, { "a<!---> b -->c", "ac" }, { "a<- b -->c", "a<- b -->c" }, { "a<!- b -->c", "a<!- b -->c" }, { "a<!-- b", "a<!-- b" }, { "a<!--b-->c<!-- d", "ac<!-- d" }, { "", "" },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Keylayout.strip_comments(case[1]), case[2], case[1]) end
	end)

	helpers.it("lists the keys of a keyMap with the bytes each one spans", function()
		local content = '< x><<key code="7" output="a"/><other code="1"/><key code="0x10"><in/></key><key/><key code="x"/><key code="2"/>'
		local keys = Keylayout.key_positions(content)
		local read = {}
		for index, key in ipairs(keys) do
			read[index] = { key.code, content:sub(key.start, key.stop - 1), key.self_closing }
		end
		helpers.assert_eq(read, {
			{ 7, '<key code="7" output="a"/>', true }, { 16, '<key code="0x10">', false }, { 2, '<key code="2"/>', true },
		})
		helpers.assert_eq(Keylayout.key_positions('<key code="4"/>'), { { code = 4, start = 1, stop = 16, self_closing = true } })
		helpers.assert_eq(Keylayout.key_positions(""), {}, "an empty keyMap")
		helpers.assert_eq(Keylayout.key_positions(' key code="1"/>'), {}, "loose text is no key")
		helpers.assert_eq(Keylayout.key_positions('</key code="1">'), {}, "a closing tag is no key")
	end)
end

--- The text of a located element.
local function slice(body, from, stop) return body:sub(from, stop - 1) end

--- Where M.positions finds the elements of a whole file.
local function position_cases(helpers)
	helpers.it("locates the keyMaps, sets and modifierMaps of a file", function()
		local body = '<note first="0" modifiers="no"/><layout first="1" modifiers="no"/><<layout first="0" modifiers="m"/><layout first="0" modifiers="late"/>'
			.. '<modifierMap id="m">SEL</modifierMap><modifierMap id="e"/><modifierMap/><note id="n"/>'
			.. '<keyMap index="9"/><keyMapSet id="s">\n<keyMap index="0" a="1"><key></key></keyMap><note index="5"/><keyMap index="0x1"/></keyMap>'
			.. '<keyMap/><keyMap index="z"/>END</keyMapSet></keyMapSet><keyMap index="8"/><keyMapSet id="t"/>TAIL<keyMap index="7"/>'
		local found, err = Keylayout.positions(body)
		helpers.assert_nil(err)
		helpers.assert_eq(found.default_modifiers, "m", "the first default layout names the modifierMap")
		helpers.assert_eq(slice(body, found.modifier_maps.m.open_stop, found.modifier_maps.m.open_stop + 3), "SEL")
		helpers.assert_eq(found.modifier_maps.m.self_closing, false)
		helpers.assert_eq(found.modifier_maps.e.self_closing, true)
		local s, t = found.key_map_sets.s, found.key_map_sets.t
		helpers.assert_eq(slice(body, s.open_stop, s.open_stop + 1), "\n", "a set opens after its tag")
		helpers.assert_eq(slice(body, s.close_start, s.close_start + 12), "</keyMapSet>", "and closes on its own closing tag")
		helpers.assert_eq(slice(body, s.close_start - 3, s.close_start), "END", "the first one, not a stray one")
		helpers.assert_eq(slice(body, t.open_stop, t.open_stop + 4), "TAIL")
		helpers.assert_eq(t.close_start, t.open_stop, "an empty set closes where it opens")
		found.key_map_sets.s, found.key_map_sets.t = nil, nil
		helpers.assert_eq(found.key_map_sets, {}, "only a keyMapSet is one")
		helpers.assert_eq(t.maps, {}, "a keyMap after a closed set belongs to none")
		local filled, empty = s.maps[0], s.maps[1]
		helpers.assert_eq(slice(body, filled.start, filled.stop), '<keyMap index="0" a="1"><key></key></keyMap>')
		helpers.assert_eq(slice(body, filled.open_stop, filled.close_start), "<key></key>")
		helpers.assert_eq(filled.self_closing, false)
		helpers.assert_eq(slice(body, empty.start, empty.stop), '<keyMap index="0x1"/>')
		helpers.assert_eq({ empty.self_closing, empty.stop, empty.close_start }, { true, empty.open_stop, nil })
		s.maps[0], s.maps[1] = nil, nil
		helpers.assert_eq(s.maps, {}, "a keyMap without a numeric index is not located")
	end)

	helpers.it("leaves what is not closed without an end", function()
		local found = Keylayout.positions('<keyMapSet id="s"><keyMap index="0">')
		local set = found.key_map_sets.s
		helpers.assert_eq({ set.close_start, set.maps[0].close_start, set.maps[0].stop }, {})
		helpers.assert_eq(set.maps[0].open_stop, 37)
		helpers.assert_eq(Keylayout.positions(""), { modifier_maps = {}, key_map_sets = {} }, "an empty file")
		helpers.assert_eq(Keylayout.positions(' keyMapSet id="s"> modifierMap id="m">'), { modifier_maps = {}, key_map_sets = {} },
			"loose text is no element")
		helpers.assert_eq(Keylayout.positions("</keyMap></keyMapSet><keyMapSet>"), { modifier_maps = {}, key_map_sets = {} },
			"closing tags alone")
	end)

	helpers.it("refuses to locate an element defined twice", function()
		local cases = {
			{ '<keyMapSet id="s"/><keyMapSet id="s"/>', "keyMapSet 's' is defined twice" },
			{ '<keyMapSet id="s"><keyMap index="4"/><keyMap index="4"/></keyMapSet>', "keyMap 4 is defined twice" },
		}
		for _, case in ipairs(cases) do
			local found, err = Keylayout.positions(case[1])
			helpers.assert_eq({ found == nil, err }, { true, case[2] })
		end
		helpers.assert_true(Keylayout.positions('<keyMapSet id="s"><keyMap index="4"/></keyMapSet><keyMapSet id="t"><keyMap index="4"/></keyMapSet>')
			~= nil, "two sets may use one index")
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout text helpers (shared contract)", function()
		tag_cases(helpers)
		entity_cases(helpers)
		content_cases(helpers)
		position_cases(helpers)
	end)
end

return M
