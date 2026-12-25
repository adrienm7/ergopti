--- _shared/tests/lua/layouts/keylayout/keylayout_row_build_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Row Build Contract
--- DESCRIPTION:
--- The layout `layouts.engine.composer.keylayout_rows` builds with the
--- number-row options: the cells that trade places, the shortcut and AltGr
--- presses that must not change, and the files it refuses to rewrite. The
--- driver installs this text, so a lost cell is a key that types nothing.
--- ==============================================================================

local M = {}

local Rows = require("layouts.engine.composer.keylayout_rows")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_rows_fixture")

local DIGITS_FIRST = { order = "digits", edges = false }

--- Applies options to a file that must take them.
local function applied(helpers, text, rows)
	local result, err = Rows.apply(text, rows or DIGITS_FIRST, Fixture.CODES)
	helpers.assert_nil(err)
	return result
end

--- Every combination of the five modifiers, as sets.
local function every_press()
	local presses = { {} }
	for _, name in ipairs({ "shift", "caps", "option", "command", "control" }) do
		for index = 1, #presses do
			local with = { [name] = true }
			for held in pairs(presses[index]) do with[held] = true end
			presses[#presses + 1] = with
		end
	end
	return presses
end

local function names(set)
	local list = {}
	for name in pairs(set) do list[#list + 1] = name end
	table.sort(list)
	return table.concat(list, " ")
end

local function moved_cases(helpers)
	helpers.it("moves the four plain levels and leaves every shortcut press alone", function()
		local before = Fixture.file()
		local after = applied(helpers, before).text
		local moved = { [""] = { "1", "0" }, shift = { "!", ")" }, caps = { "A", "J" }, ["caps shift"] = { "!", ")" } }
		local presses = every_press()
		helpers.assert_eq(#presses, 32)
		for _, press in ipairs(presses) do
			local expected = moved[names(press)] or { Fixture.typed(before, press, 18), Fixture.typed(before, press, 29) }
			helpers.assert_eq({ Fixture.typed(after, press, 18), Fixture.typed(after, press, 29) }, expected, "held: " .. names(press))
			helpers.assert_eq({ Fixture.typed(after, press, 0), Fixture.typed(after, press, 27) },
				{ Fixture.typed(before, press, 0), Fixture.typed(before, press, 27) }, "unmoved keys, held: " .. names(press))
		end
	end)

	helpers.it("rewrites only the moved keys, in code order, and drops the comments", function()
		local first, between = '<key code="7" output="z"/>', '<key code="8" output="y"/>'
		local maps = Fixture.maps()
		maps[0] = first .. maps[0]:gsub('<key code="29"', between .. "%0")
		local text = Fixture.file({ selects = Fixture.APART, maps = maps }):gsub("</keyboard>", "<!-- note --></keyboard>")
		local result = applied(helpers, text)
		helpers.assert_eq(result.changed, true)
		local function lines(characters)
			local list, order = {}, { 18, 19, 20, 21, 22, 23, 25, 26, 28, 29 }
			for character in characters:gmatch("%S") do
				list[#list + 1] = '\n      <key code="' .. order[#list + 1] .. '" output="' .. character .. '"/>'
			end
			return table.concat(list)
		end
		local keep = '<key code="0" output="a"/>'
		local edges = { [0] = '<key code="10" output="`"/><key code="27" output="-"/><key code="24" output="="/>',
			'<key code="10" output="|"/><key code="27" output="_"/><key code="24" output="+"/>' }
		-- Codes 22 and 23 are the 6 and 5 keys; 25, 26 and 28 the 9, 7 and 8 keys.
		local symbols = lines("! @ # $ ^ % ( ~ * )")
		helpers.assert_eq(result.text, Fixture.file({ selects = Fixture.APART, maps = {
			[0] = lines("1 2 3 4 6 5 9 7 8 0") .. first .. between .. edges[0] .. keep, symbols .. edges[1] .. keep, lines("A B C D F E I G H J") .. keep,
			symbols .. keep, '<key code="18" output="o"/>',
		} }))
	end)

	helpers.it("rewrites keyMaps written in any order", function()
		local file = Fixture.file()
		local set = file:match('<keyMapSet id="s">(.-)</keyMapSet>')
		local reversed = ""
		for key_map in set:gmatch("<keyMap .-</keyMap>") do reversed = key_map .. reversed end
		local start, stop = file:find(set, 1, true)
		local after = applied(helpers, file:sub(1, start - 1) .. reversed .. file:sub(stop + 1)).text
		for _, case in ipairs({ { {}, "1" }, { { shift = true }, "!" }, { { caps = true }, "A" }, { { shift = true, caps = true }, "!" }, { { option = true }, "o" } }) do
			helpers.assert_eq({ Fixture.typed(after, case[1], 18), Fixture.typed(after, { command = true }, 18) }, { case[2], "!" }, names(case[1]))
		end
	end)

	helpers.it("moves the edge keys when they are asked for and can join", function()
		local result = applied(helpers, Fixture.file(), { order = "digits", edges = true })
		helpers.assert_eq(result.report, { order = "digits", reason = "", edges = { stored = true, applies = true, reason = "" } })
		helpers.assert_eq({ Fixture.typed(result.text, {}, 10), Fixture.typed(result.text, {}, 27), Fixture.typed(result.text, {}, 24) }, { "|", "_", "+" })
		helpers.assert_eq({ Fixture.typed(result.text, { shift = true }, 10), Fixture.typed(result.text, { command = true }, 10) }, { "`", "`" })
	end)
end

local function report_cases(helpers)
	helpers.it("changes nothing and says why when the options do not apply", function()
		local file, maps = Fixture.file(), Fixture.maps()
		maps[1] = maps[1]:gsub('<key code="27"[^>]*>', "")
		local cases = {
			{ file, { order = "native" }, "native", "", { stored = false, applies = false, reason = "" } },
			{ file, { order = "sideways", edges = "yes" }, "native", "", { stored = false, applies = false, reason = "" } },
			{ file, { order = "native", edges = true }, "native", "", { stored = true, applies = false, reason = "no_ordering" } },
			{ file, { order = "symbols" }, "native", "already_symbols_first", { stored = false, applies = false, reason = "" } },
			{ Fixture.file({ maps = maps }), { order = "digits", edges = true }, "digits", "", { stored = true, applies = false, reason = "edges_incomplete" } },
		}
		for index, case in ipairs(cases) do
			local result = applied(helpers, case[1], case[2])
			helpers.assert_eq(result.report, { order = case[3], reason = case[4], edges = case[5] }, "case " .. index)
			helpers.assert_eq({ result.changed, result.text == case[1] }, { case[3] ~= "native", case[3] == "native" }, "case " .. index)
		end
	end)
end

--- The keyMaps copied for the shortcut presses.
local function copy_cases(helpers)
	helpers.it("copies each shared keyMap verbatim under a free index and selects it first", function()
		local maps = Fixture.maps()
		local result = applied(helpers, Fixture.file({ after = '<keyMapSet id="t"><keyMap index="9"/><keyMap index="0">T</keyMap></keyMapSet><keyMapSet id="u"/><keyMapSet id="v"><keyMap index="3"/></keyMapSet>' }))
		helpers.assert_contains(result.text, '<modifierMap id="m" defaultIndex="0">\n    <keyMapSelect mapIndex="10"><modifier keys="command"/></keyMapSelect>'
			.. '\n    <keyMapSelect mapIndex="10"><modifier keys="caps command"/></keyMapSelect>')
		helpers.assert_contains(result.text, '<modifier keys="anyShift caps anyOption command anyControl"/></keyMapSelect>\n    <keyMapSelect mapIndex="11">'
			.. '<modifier keys="anyShift command"/></keyMapSelect>' .. Fixture.SELECTS)
		helpers.assert_contains(result.text, '\n    <keyMap index="10">' .. maps[0] .. '</keyMap>\n    <keyMap index="11">' .. maps[1] .. "</keyMap>\n  </keyMapSet>")
		helpers.assert_contains(result.text, '<keyMap index="0">T</keyMap>\n    <keyMap index="10">T</keyMap>\n  </keyMapSet><keyMapSet id="u"/><keyMapSet id="v"><keyMap index="3"/></keyMapSet></keyboard>')
	end)

	-- The copy kept its first index when the file quotes attributes with ', which
	-- the reader accepts: Cmd and Ctrl selected a keyMap that did not exist and
	-- every shortcut of the installed layout was dead (rows-single-quoted-index).
	helpers.it("keeps the shortcuts of a file with single-quoted attributes (rows-single-quoted-index)", function()
		local before = Fixture.file():gsub('<keyMap index="(%d)"', "<keyMap index='%1'")
		local after = applied(helpers, before).text
		for _, press in ipairs({ { command = true }, { control = true }, { command = true, shift = true } }) do
			for _, code in ipairs({ 0, 18 }) do
				helpers.assert_eq(Fixture.typed(after, press, code), Fixture.typed(before, press, code), names(press) .. " on key " .. code)
			end
		end
		helpers.assert_eq(Fixture.typed(after, {}, 18), "1")
	end)

	-- The reader takes signed numbers, but the format counts its keyMaps from 0.
	helpers.it("numbers the copies from 0 in a file whose keyMaps are all below it", function()
		local before = Fixture.file():gsub('(%a*[iI]ndex=")(%d)"', function(head, digit) return head .. (tonumber(digit) - 9) .. '"' end)
		local after = applied(helpers, before).text
		helpers.assert_contains(after, '<keyMapSelect mapIndex="0"><modifier keys="command"/></keyMapSelect>')
		helpers.assert_contains(after, '\n    <keyMap index="0">' .. Fixture.maps()[0] .. "</keyMap>")
		helpers.assert_eq({ Fixture.typed(after, {}, 18), Fixture.typed(after, { command = true }, 18) }, { "1", "!" })
	end)

	helpers.it("copies the one keyMap the shortcuts and AltGr share, or none", function()
		local levels = '<keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect><keyMapSelect mapIndex="2"><modifier keys="caps"/></keyMapSelect>'
			.. '<keyMapSelect mapIndex="3"><modifier keys="anyShift caps"/></keyMapSelect>'
		local after = applied(helpers, Fixture.file({ selects = levels })).text
		for _, press in ipairs({ { option = true }, { command = true }, { control = true }, { option = true, shift = true } }) do
			helpers.assert_eq(Fixture.typed(after, press, 18), "!", "held: " .. names(press))
		end
		-- With nothing to copy, a modifierMap the default layout does not name by id is no obstacle.
		local unnamed = Fixture.file({ selects = Fixture.APART, layout = 'mapSet="s"' }):gsub('modifierMap id="m"', 'modifierMap id=""')
		helpers.assert_eq(applied(helpers, unnamed).changed, true)
	end)

	helpers.it("numbers the copies in the order of the keyMaps they copy", function()
		local maps = Fixture.maps()
		local selects = Fixture.SELECTS:gsub('keys="anyShift command"', 'keys="command"')
		local result = applied(helpers, Fixture.file({ selects = selects }))
		helpers.assert_contains(result.text, '<keyMap index="5">' .. maps[0] .. '</keyMap>\n    <keyMap index="6">' .. maps[1] .. "</keyMap>")
	end)
end

--- KeyMaps that take their keys from others.
local function based_cases(helpers)
	helpers.it("reads a moved cell through nine keyMaps", function()
		local chain = {}
		for index = 0, 6 do chain[#chain + 1] = '<keyMap index="' .. index .. '" baseIndex="' .. (index + 1) .. '"/>' end
		local text = Fixture.file({ after = '<keyMapSet id="z">' .. table.concat(chain) .. '<keyMap index="7">' .. Fixture.keys("A B C D E F G H I J")
			.. "</keyMap></keyMapSet>" }):gsub('<keyMap index="3">.-</keyMap>', '<keyMap index="3" baseMapSet="z" baseIndex="0"/>')
		helpers.assert_eq(Fixture.typed(applied(helpers, text).text, { caps = true }, 18), "A")
	end)

	helpers.it("keeps a base chain and an empty keyMap of a rewritten level", function()
		local text = Fixture.file():gsub('<keyMap index="3">.-</keyMap>', '<keyMap index="3" baseIndex="2" />')
		local after = applied(helpers, text).text
		helpers.assert_eq({ Fixture.typed(after, { caps = true }, 18), Fixture.typed(after, { caps = true, shift = true }, 18) }, { "a", "!" })
		helpers.assert_contains(after, '<keyMap index="3" baseIndex="2">\n      <key code="18"')
		helpers.assert_eq(Fixture.typed(after, { caps = true, shift = true }, 0), "a", "the base still gives the other keys")
		helpers.assert_contains(after, '<key code="29" output=")"/></keyMap><keyMap index="4">')
	end)

	helpers.it("moves an action by reference and a key that types nothing as an empty one", function()
		local maps = Fixture.maps()
		maps[0] = maps[0]:gsub('<key code="18" output="!"/>', '<key code="18" action="a&amp;b"/><key code="18" output="shadowed"/>')
		maps[3] = maps[3]:gsub('<key code="18"[^>]*>', "")
		local after = applied(helpers, Fixture.file({ maps = maps, after = '<actions><action id="a&amp;b"><when state="none" output="!"/></action></actions>' })).text
		helpers.assert_contains(after, '<key code="18" action="a&#x0026;b"/>')
		helpers.assert_contains(after, '<keyMap index="2">\n      <key code="18" output=""/>')
		helpers.assert_eq({ Fixture.typed(after, {}, 18), Fixture.typed(after, { shift = true }, 18), Fixture.typed(after, { caps = true }, 18) }, { "1", "!", "" })
	end)
end

--- Levels that share one keyMap.
local function shared_cases(helpers)
	helpers.it("rewrites a keyMap two levels share only while they still agree", function()
		local caps_with_plain = '<keyMapSelect mapIndex="1"><modifier keys="anyShift caps?"/></keyMapSelect>'
		local after = applied(helpers, Fixture.file({ selects = caps_with_plain })).text
		helpers.assert_eq({ Fixture.typed(after, { caps = true }, 18), Fixture.typed(after, { caps = true, shift = true }, 18) }, { "1", "!" })
		local result, err = Rows.apply(Fixture.file({ selects = '<keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect>' }), DIGITS_FIRST, Fixture.CODES)
		helpers.assert_eq({ result == nil, err }, { true, "shared_keymap: keyMap 0 serves two presses that now differ on key 18" })
	end)

	helpers.it("refuses CapsLock on the plain or the Shift keyMap when CapsLock and Shift type nothing", function()
		local maps = Fixture.maps()
		maps[3] = maps[3]:gsub('<key code="18"[^>]*>', "")
		for index = 0, 1 do
			local selects = Fixture.SELECTS:gsub('mapIndex="2"', 'mapIndex="' .. index .. '"')
			local result, err = Rows.apply(Fixture.file({ selects = selects, maps = maps }), DIGITS_FIRST, Fixture.CODES)
			helpers.assert_eq({ result == nil, err }, { true, "shared_keymap: keyMap " .. index .. " serves two presses that now differ on key 18" })
		end
	end)

	helpers.it("tells an output, an action and nothing apart when two levels share a keyMap", function()
		-- Caps and Shift+Caps share keyMap 2: each must become what the other rule gives.
		local selects = Fixture.SELECTS:gsub('mapIndex="3"', 'mapIndex="2"')
		local actions = '<actions><action id="x"><when state="none" output="!"/></action><action id="y"><when state="none" output="!"/></action></actions>'
		local cases = { { 'output="!"', 'output="!"', true }, { 'action="x"', 'action="x"', true }, { 'action="x"', 'action="y"', false },
			{ 'output="!"', 'action="x"', false }, { 'output="!"', nil, false } }
		for index, case in ipairs(cases) do
			local maps = Fixture.maps()
			maps[2] = Fixture.keys(Fixture.SYMBOLS):gsub('<key code="18"[^>]*>', case[2] and '<key code="18" ' .. case[2] .. "/>" or "")
			maps[0] = maps[0]:gsub('code="18" output="!"', 'code="18" ' .. case[1])
			local result, err = Rows.apply(Fixture.file({ selects = selects, maps = maps, after = actions }), DIGITS_FIRST, Fixture.CODES)
			helpers.assert_eq(result ~= nil, case[3], "case " .. index)
			if not case[3] then helpers.assert_eq(err, "shared_keymap: keyMap 2 serves two presses that now differ on key 18", "case " .. index) end
		end
		local maps = Fixture.maps()
		maps[2] = Fixture.keys(Fixture.SYMBOLS)
		helpers.assert_eq(applied(helpers, Fixture.file({ selects = selects, maps = maps })).changed, true, "equal levels may share")
	end)
end

--- Files the rewrite refuses, each with its reason.
local function refusal_cases(helpers)
	helpers.it("refuses a file it cannot rewrite whole", function()
		local function without(index)
			local maps = Fixture.maps()
			maps[index] = nil
			return maps
		end
		local function inline(selects) return (Fixture.file({ selects = selects }):gsub('<key code="18" output="a"/>', '<key code="18" output="a"></key>')) end
		local function unclosed(selects) return (Fixture.file({ selects = selects }):gsub('(<keyMap index="2">.-)</keyMap>', "%1")) end
		local apart = Fixture.APART
		local cases = {
			{ "<keyboard/>", 'no <layout first="0"> element' }, { inline(apart), "key 18 holds an inline action" },
			{ Fixture.file():gsub('code="18" output="!"', 'code="18" action="ghost"'), "key 18 uses undefined action 'ghost'" },
			{ Fixture.file({ selects = apart, maps = without(2) }), "keyMap index 2 of keyMapSet 's' is not defined" }, { unclosed(apart), "keyMap index 2 is not closed" },
			{ Fixture.file({ selects = apart, after = '<keyMapSet id="s"/>' }), "keyMapSet 's' is defined twice" },
			{ Fixture.file({ after = '<keyMapSet id="s"/>' }), "keyMapSet 's' is defined twice" },
			{ Fixture.file({ selects = Fixture.SELECTS:gsub('keys="caps"/>', 'keys="caps command?"/>'), maps = without(2) }), "keyMap index 2 is not in the text" },
			{ unclosed(Fixture.SELECTS:gsub('keys="caps"/>', 'keys="caps command?"/>')), "keyMap index 2 is not in the text" },
			{ Fixture.file():gsub('modifiers="m"', ""):gsub('modifierMap id="m"', 'modifierMap id=""'), 'no <layout first="0"> modifiers or keyMapSet' },
			-- The reader gives the selects after an empty modifierMap to it; there is no place to add one.
			{ Fixture.file():gsub('<modifierMap id="m" defaultIndex="0">', '<modifierMap id="m"/>'):gsub("</modifierMap>", ""), "modifierMap 'm' is empty" },
			{ Fixture.file():gsub("</keyMapSet>", ""), "the keyMapSet 's' is not closed" },
		}
		for index, case in ipairs(cases) do
			local result, err = Rows.apply(case[1], DIGITS_FIRST, Fixture.CODES)
			helpers.assert_eq({ result == nil, err }, { true, case[2] }, "case " .. index)
		end
		local result, err = Rows.apply(Fixture.file(), nil, Fixture.CODES)
		helpers.assert_eq({ result == nil, err }, { true, "the number-row options are missing" })
		local raised = helpers.assert_throws(function() Rows.apply(Fixture.file(), DIGITS_FIRST, nil) end, "a caller's defect is not a refusal")
		helpers.assert_eq(select(2, raised:gsub("%.lua:%d+:", "")), 1, "it names the place it was raised at, once")
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout number-row build (shared contract)", function()
		moved_cases(helpers)
		report_cases(helpers)
		copy_cases(helpers)
		based_cases(helpers)
		shared_cases(helpers)
		refusal_cases(helpers)
	end)
end

return M
