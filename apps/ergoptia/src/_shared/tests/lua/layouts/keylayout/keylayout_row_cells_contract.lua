--- _shared/tests/lua/layouts/keylayout/keylayout_row_cells_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Row Cells Contract
--- DESCRIPTION:
--- What `layouts.engine.composer.keylayout_rows` reads from a .keylayout and
--- how it names a build: the number-row cells the driver compares with what
--- the system reports, the key codes of a convention, and the keyboard name
--- and id, which macOS caches the typed cells under.
--- ==============================================================================

local M = {}

local Rows = require("layouts.engine.composer.keylayout_rows")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_rows_fixture")

--- The plain cell of one <key> element in an otherwise empty layout.
local function cell(key, more)
	local text = '<layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"/><keyMapSet id="s"><keyMap index="0">' .. key .. "</keyMap></keyMapSet>"
		.. (more or "")
	local cells, err = Rows.cells(text, { digits = { 18 }, edges = {} })
	return cells and cells.digits[1].plain, err
end

local function cell_cases(helpers)
	helpers.it("reads the plain and Shift cells of the digit and edge keys", function()
		local cells = Rows.cells(Fixture.file(), Fixture.CODES)
		helpers.assert_eq({ #cells.digits, #cells.edges }, { 10, 3 })
		helpers.assert_eq(cells.digits[1], { plain = { Kind = "text", Text = "!" }, shift = { Kind = "text", Text = "1" } })
		helpers.assert_eq(cells.digits[10], { plain = { Kind = "text", Text = ")" }, shift = { Kind = "text", Text = "0" } })
		helpers.assert_eq(cells.edges[3], { plain = { Kind = "text", Text = "=" }, shift = { Kind = "text", Text = "+" } })
	end)

	helpers.it("describes what one key types from rest", function()
		local actions = '<actions><action id="t"><when state="none" output="x"/></action><action id="d"><when state="none" next="s1" output="no"/></action>'
			.. '<action id="e"><when state="none" next="s2"/></action><action id="f"><when state="none" next="s3"/></action><action id="g"><when state="s1" output="x"/></action>'
			.. '<action id="h"><when state="none" output="&#x10;"/></action><action id="i"><when state="none" next="" output="y"/></action>'
			.. '<action id="j"><when state="none"/></action></actions><terminators><when state="s1" output="^"/><when state="s2"/></terminators>'
		local cases = {
			{ 'output="é"', { Kind = "text", Text = "é" } }, { 'action="t"', { Kind = "text", Text = "x" } }, { 'action="i"', { Kind = "text", Text = "y" } },
			{ 'action="d"', { Kind = "dead", Action = "d", State = "s1", Text = "^" } }, { 'action="e"', { Kind = "dead", Action = "e", State = "s2", Text = "s2" } },
			{ 'action="f"', { Kind = "dead", Action = "f", State = "s3", Text = "s3" } }, { 'action="g"' }, { 'action="h"' }, { 'action="j"' }, { 'output=""' },
			{ 'output=" "', { Kind = "text", Text = " " } }, { 'output="&#x1F;"' }, { 'output="a&#x7F;"' }, { 'output="~"', { Kind = "text", Text = "~" } },
			{ 'output="&#x80;"' }, { 'output="a&#x9F;"' }, { 'output="&#xA0;"', { Kind = "text", Text = "\194\160" } },
			{ 'output="\194"', { Kind = "text", Text = "\194" } }, { 'output="\194z"', { Kind = "text", Text = "\194z" } },
			{ 'output="\195\128"', { Kind = "text", Text = "\195\128" } },
		}
		for _, case in ipairs(cases) do
			local found, err = cell('<key code="18" ' .. case[1] .. "/>", actions)
			helpers.assert_eq({ found, err }, { case[2] }, case[1])
		end
		helpers.assert_nil((cell("")), "a key the keyMap lacks")
		local absent = Rows.cells(Fixture.file({ default_index = 40 }), Fixture.CODES)
		helpers.assert_eq(absent.digits[1], { shift = { Kind = "text", Text = "1" } }, "a keyMap the set lacks")
	end)

	helpers.it("follows a base chain nine keyMaps deep and refuses a longer one", function()
		local function chain(length)
			local maps = {}
			for index = 1, length - 1 do maps[index] = '<keyMap index="' .. index .. '" baseIndex="' .. (index + 1) .. '"/>' end
			maps[length] = '<keyMap index="' .. length .. '"><key code="18" output="deep"/></keyMap>'
			return '<layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m" defaultIndex="1"/><keyMapSet id="s">' .. table.concat(maps) .. "</keyMapSet>"
		end
		local codes = { digits = { 18 }, edges = {} }
		helpers.assert_eq(Rows.cells(chain(9), codes).digits[1].plain, { Kind = "text", Text = "deep" })
		local cells, err = Rows.cells(chain(10), codes)
		helpers.assert_eq({ cells == nil, err }, { true, "keyMap base chain is too deep (cycle?)" })
	end)

	helpers.it("names why the cells cannot be read", function()
		local found, err = cell('<key code="18" action="ghost"/>')
		helpers.assert_eq({ found == nil, err }, { true, "key 18 uses undefined action 'ghost'" })
		local text = '<layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"/><keyMapSet id="s"><keyMap index="0" baseMapSet="x" baseIndex="0"/></keyMapSet>'
		found, err = Rows.cells(text, { digits = { 18 }, edges = {} })
		helpers.assert_eq({ found == nil, err }, { true, "keyMapSet 'x' is not defined" })
		found, err = Rows.cells("<keyMapSet/>", Fixture.CODES)
		helpers.assert_eq({ found == nil, err }, { true, "keyMapSet without id" })
		local raised = helpers.assert_throws(function() Rows.cells(Fixture.file(), nil) end, "a caller's defect is raised")
		helpers.assert_eq(select(2, raised:gsub("%.lua:%d+:", "")), 1, "with the place it was raised at, once")
	end)
end

local function code_cases(helpers)
	helpers.it("reads the moved keys' codes under each convention", function()
		local names, keys = { "AE01", "AE02", "AE03", "AE04", "AE05", "AE06", "AE07", "AE08", "AE09", "AE10", "AE11", "AE12" }, {}
		for index, name in ipairs(names) do keys[index] = { xkb = name, mac = 100 + index } end
		keys[13] = { xkb = "TLDE", mac = { iso = 10, ansi = 50 } }
		local data = { conventions = { "iso", "ansi" }, keys = keys }
		local digits = { 101, 102, 103, 104, 105, 106, 107, 108, 109, 110 }
		helpers.assert_eq(Rows.key_codes(data, "iso"), { digits = digits, edges = { 10, 111, 112 } })
		helpers.assert_eq(Rows.key_codes(data, "ansi"), { digits = digits, edges = { 50, 111, 112 } })
		local malformed, lacks = "the keycode table is malformed", "the keycode table lacks a number-row key"
		local function edited(index, key)
			local copy = {}
			for position, value in ipairs(keys) do copy[position] = value end
			copy[index] = key
			return { conventions = data.conventions, keys = copy }
		end
		for index, case in ipairs({ { nil, "iso", malformed }, { "text", "iso", malformed }, { 5, "iso", malformed }, { {}, "iso", malformed },
			{ data, "jis", "unknown keycode convention 'jis'" }, { { keys = keys }, "iso", "unknown keycode convention 'iso'" },
			{ edited(10, { xkb = "AE99", mac = 1 }), "iso", lacks }, { edited(13, { xkb = "TLDE", mac = { ansi = 50 } }), "iso", lacks },
			{ edited(13, { xkb = "TLDE", mac = "10" }), "iso", lacks } }) do
			local codes, err = Rows.key_codes(case[1], case[2])
			helpers.assert_eq({ codes == nil, err }, { true, case[3] }, "case " .. index)
		end
	end)
end

local function name_cases(helpers)
	helpers.it("derives the keyboard id of the composer from the name's characters", function()
		-- FNV-1a over the code points, computed outside this module.
		for name, id in pairs({ [""] = -2736261, ["a"] = -2702220, ["Minimal 2"] = -2750470, ["é"] = -2787940, ["À"] = -2760799, ["★"] = -2703296, ["😀"] = -2748959, ["Sample‑L 1"] = -2737117,
			["д"] = -2798915, ["ߊ"] = -2727485, ["ก"] = -2787052, ["！"] = -2731820 }) do helpers.assert_eq(Rows.keyboard_id(name), id, name) end
		helpers.assert_eq(Rows.keyboard_id("\195"), Rows.keyboard_id("\195\128"), "a cut character reads its missing byte as empty")
		-- Bytes no character starts with: a lone C0 reads as a cut character, a lone BF as itself.
		helpers.assert_eq(Rows.keyboard_id("\192"), Rows.keyboard_id("\0"))
		helpers.assert_eq(Rows.keyboard_id("\191"), Rows.keyboard_id("\194\191"))
	end)

	helpers.it("replaces the name and the id and nothing else", function()
		helpers.assert_eq(Rows.rename('<?xml?><keyboards/><keyboard group="1" id="-5" maxid="3"\n name = "Old" note=\' name="x" id="y"\'>REST name="kept"', 'A&B<>"\'%1'),
			'<?xml?><keyboards/><keyboard group="1" id="' .. Rows.keyboard_id('A&B<>"\'%1') .. '" maxid="3"\n name = "A&#x0026;B&#x003C;&#x003E;&#x0022;&#x0027;%1" note=\' name="x" id="y"\'>REST name="kept"')
	end)

	helpers.it("refuses a name or a file it cannot rename", function()
		local bad_name, no_element = "the keyboard name is empty or not printable", "no <keyboard> element"
		local lacks, stuck = "the <keyboard> element lacks its name or id", "the <keyboard> element could not be renamed"
		local file = '<keyboard name="a" id="1">'
		for index, case in ipairs({ { file, nil, bad_name }, { file, 5, bad_name }, { file, "", bad_name }, { file, "a\16", bad_name }, { "<x/>", "n", no_element },
			{ "<keyboard name=>", "n", no_element }, { '<keyboard id="1">', "n", lacks }, { '<keyboard name="a">', "n", lacks },
			{ "<keyboard name='a' id=\"1\">", "n", stuck }, { "<keyboard name=\"a\" id='1'>", "n", stuck } }) do
			local text, err = Rows.rename(case[1], case[2])
			helpers.assert_eq({ text == nil, err }, { true, case[3] }, "case " .. index)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout number-row cells (shared contract)", function()
		cell_cases(helpers)
		code_cases(helpers)
		name_cases(helpers)
	end)
end

return M
