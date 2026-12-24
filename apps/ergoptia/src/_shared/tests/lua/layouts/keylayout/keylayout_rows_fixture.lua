--- _shared/tests/lua/layouts/keylayout/keylayout_rows_fixture.lua

--- ==============================================================================
--- MODULE: Keylayout Rows Fixture
--- DESCRIPTION:
--- A .keylayout text whose number row types its symbols first, and what each
--- press types in a file read back by the emulation, a reader independent of
--- the rewrite under test.
--- ==============================================================================

local M = {}

local Emulation = require("layouts.engine.composer.keylayout_emulation")
local Keylayout = require("layouts.engine.composer.keylayout")

-- The digit keys 1 to 0 and the three edge keys, as macOS key codes.
M.CODES = { digits = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 }, edges = { 10, 27, 24 } }

M.SELECTS = '<keyMapSelect mapIndex="1"><modifier keys="anyShift"/><modifier keys="anyShift command"/></keyMapSelect>'
	.. '<keyMapSelect mapIndex="2"><modifier keys="caps"/></keyMapSelect><keyMapSelect mapIndex="3"><modifier keys="anyShift caps"/></keyMapSelect>'
	.. '<keyMapSelect mapIndex="4"><modifier keys="anyOption anyShift? caps?"/></keyMapSelect>'

-- The same, every shortcut press on keyMap 4: no rewritten keyMap is shared.
M.APART = M.SELECTS:gsub('<modifier keys="anyShift command"/>', ""):gsub('<modifier keys="anyOption anyShift%? caps%?"/>',
	'<modifier keys="anyOption anyShift? caps? command? anyControl?"/><modifier keys="command anyShift? caps? anyControl?"/>'
	.. '<modifier keys="anyControl anyShift? caps?"/>')

--- The <key> elements of the ten digit keys, one character each.
function M.keys(characters)
	local list, index = {}, 0
	for character in characters:gmatch("%S") do
		index = index + 1
		list[index] = '<key code="' .. M.CODES.digits[index] .. '" output="' .. character .. '"/>'
	end
	return table.concat(list)
end

M.SYMBOLS, M.DIGITS = "! @ # $ % ^ ~ * ( )", "1 2 3 4 5 6 7 8 9 0"

--- The contents of the five keyMaps, new at each call.
function M.maps()
	local keep = '<key code="0" output="a"/>'
	return {
		[0] = M.keys(M.SYMBOLS) .. '<key code="10" output="`"/><key code="27" output="-"/><key code="24" output="="/>' .. keep,
		M.keys(M.DIGITS) .. '<key code="10" output="|"/><key code="27" output="_"/><key code="24" output="+"/>' .. keep,
		M.keys("a b c d e f g h i j") .. keep, M.keys("A B C D E F G H I J") .. keep, '<key code="18" output="o"/>',
	}
end

--- A whole file.
--- @param options table|nil { selects, maps, after = more elements, default_index, layout = attributes }
--- @return string text
function M.file(options)
	options = options or {}
	local maps, list = options.maps or M.maps(), {}
	for index = 0, 4 do
		if maps[index] then list[#list + 1] = '<keyMap index="' .. index .. '">' .. maps[index] .. "</keyMap>" end
	end
	return '<keyboard id="-5" name="Rows"><layouts><layout first="0" ' .. (options.layout or 'modifiers="m" mapSet="s"')
		.. '/></layouts><modifierMap id="m" defaultIndex="' .. (options.default_index or 0) .. '">' .. (options.selects or M.SELECTS)
		.. '</modifierMap><keyMapSet id="s">' .. table.concat(list) .. "</keyMapSet>" .. (options.after or "") .. "</keyboard>"
end

--- What a key types with exactly `pressed` held, "" for nothing.
--- @param text string .keylayout text.
--- @param pressed table Set of modifier tokens.
--- @param code number macOS key code.
--- @return string
function M.typed(text, pressed, code)
	local model = Emulation.compile(assert(Keylayout.parse(text)), { conventions = { "iso" }, keys = {} }, "iso")
	return Emulation.resolve(model, Emulation.key_map_index(model, pressed), code).text
end

return M
