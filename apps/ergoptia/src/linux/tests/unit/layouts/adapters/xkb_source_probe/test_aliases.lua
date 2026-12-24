--- tests/unit/layouts/adapters/xkb_source_probe/test_aliases.lua

--- ==============================================================================
--- MODULE: Keymap Text Normalization Of The X11 Source Probe
--- DESCRIPTION:
--- X11 and xkbcomp print the same keymap with key aliases in another order and
--- group names escaped another way. Neither changes what a key types, so both are
--- normalized before two keymaps are compared; everything else must stay.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

--- Normalizes a text through a fresh probe.
local function ordered(text)
	local result
	Fixture.with({}, function(probe) result = probe._ordered_aliases(text) end)
	return result
end

local function map(codes, symbols)
	return "xkb_keymap {\nxkb_keycodes \"evdev\" {\n" .. codes .. "\n};\nxkb_symbols \"us\" {\n" .. symbols .. "\n};\n};\n"
end

helpers.describe("xkb source probe: alias order", function()
	helpers.it("sorts the aliases among the places they already hold", function()
		local text = map("\t<AC01> = 38;\n\talias <LALT> = <C>;\n\t<AC02> = 39;\n\talias <ALGR> = <B>;\n\talias <BKSP> = <A>;",
			"\tkey <AC01> { [ a ] };")
		helpers.assert_eq(ordered(text), map(
			"\t<AC01> = 38;\n\talias <ALGR> = <B>;\n\t<AC02> = 39;\n\talias <BKSP> = <A>;\n\talias <LALT> = <C>;",
			"\tkey <AC01> { [ a ] };"))
	end)

	helpers.it("sorts aliases aligned in columns", function()
		helpers.assert_eq(ordered(map("\talias   <B>  =\t<Y>;\n\talias <A> = <X>;", "")),
			map("\talias   <B>  =\t<Y>;\n\talias <A> = <X>;", ""), "a wider column sorts first, as text")
		helpers.assert_eq(ordered(map("\talias   <B>  =\t<Y>;\n\talias   <A>  =\t<X>;", "")),
			map("\talias   <A>  =\t<X>;\n\talias   <B>  =\t<Y>;", ""))
	end)

	helpers.it("touches the key codes only", function()
		local text = map("\t<AC01> = 38;", "\talias <B> = <Y>;\n\talias <A> = <X>;")
		helpers.assert_eq(ordered(text), text)
	end)

	helpers.it("refuses a text without exactly one key code section", function()
		local text = map("\t<AC01> = 38;", "\tkey <AC01> { [ a ] };")
		helpers.assert_nil(ordered("xkb_keymap {\n};\n"))
		helpers.assert_nil(ordered(text .. text))
	end)
end)

helpers.describe("xkb source probe: group names", function()
	helpers.it("blanks each group name and no other text", function()
		local codes = "\t<AC01> = 38;"
		local text = map(codes, '\tname[1]="Français — bépo";\n  name[Group2] = "a \\"quoted\\" name";\n\tkey <AC01> { [ a ] };')
		helpers.assert_eq(ordered(text), map(codes, '\tname[1]="";\n  name[Group2] = "";\n\tkey <AC01> { [ a ] };'))
		text = map(codes, '\tsurname[1]="kept";\n\tname[]="kept";\n\tlevel_name[1]="kept";')
		helpers.assert_eq(ordered(text), text)
	end)

	helpers.it("acknowledges the server's keymap printed the other way", function()
		Fixture.with({}, function(probe, x)
			x.keymap = map("\talias <B> = <Y>;\n\talias <A> = <X>;", '\tname[1]="bépo";')
			local printed = map("\talias <A> = <X>;\n\talias <B> = <Y>;", '\tname[1]="b\\37777777703\\37777777651po";')
			helpers.assert_eq(probe.read(printed, 1).group, 0)
			local moved = map("\talias <A> = <Y>;\n\talias <B> = <X>;", '\tname[1]="bépo";')
			helpers.assert_eq(select(2, probe.read(moved, 1)), "native-keymap-unacknowledged")
		end)
	end)
end)
