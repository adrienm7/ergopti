--- tests/unit/layouts/engine/composer/test_keylayout_rows.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Number-Row Options
--- DESCRIPTION:
--- The macOS driver installs a .keylayout that already types the number-row
--- options (layouts/engine/composer/keylayout_rows.lua). {tools.test}/test-keylayout-row-options.cjs
--- proves the cells against the Linux converter; these cases pin what that
--- differential cannot see: a refusal changes nothing and says why, a versioned
--- build carries its name and id, and the read-back the driver compares with the
--- system sees the moved cells (keylayout-rows).
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Rows = require("layouts.engine.composer.keylayout_rows")
local Keylayout = require("layouts.engine.composer.keylayout")

local REGISTRY_DIR = helpers.driver_root() .. "/" .. require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/"

--- Reads a whole file.
--- @param path string
--- @return string
local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local function codes(convention)
	return assert(Rows.key_codes(Json.decode(read(helpers.shared("layouts/data/mac_keycodes.json"))), convention))
end

-- A two-keyMap layout whose key 18 (the 1 key) holds its digit only with Shift.
local MINIMAL = [[<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-5" name="Minimal" maxout="1">
  <layouts><layout first="0" last="17" modifiers="m" mapSet="s"/></layouts>
  <modifierMap id="m" defaultIndex="0">
    <keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>
    <keyMapSelect mapIndex="1"><modifier keys="anyShift caps?"/></keyMapSelect>
  </modifierMap>
  <keyMapSet id="s">
    <keyMap index="0"><key code="18" output="&amp;"/><key code="19" output="é"/></keyMap>
    <keyMap index="1"><key code="18" output="1"/><key code="19" output="2"/></keyMap>
  </keyMapSet>
</keyboard>
]]

helpers.describe("keylayout rows: applying the number-row options to a .keylayout (keylayout-rows)", function()
	-- 2026-10-31 14:13: Ergo-L's '&' moved to the plain 7 key was written
	-- `&amp;`, and macOS read that key as typing nothing (readback_mismatch,
	-- key 26). The shipped layouts write every XML-special character as a
	-- numeric reference (keylayout-rows-numeric-refs).
	helpers.it("writes moved XML-special outputs as numeric references (keylayout-rows-numeric-refs)", function()
		local text = read(REGISTRY_DIR .. "ergol/ergol.keylayout")
		local result = assert(Rows.apply(text, { order = "symbols", edges = false }, codes("ansi")))
		helpers.assert_true(result.text:find('<key code="26" output="&#x0026;"/>', 1, true) ~= nil,
			"the moved '&' must be written the way the shipped layouts write it")
		helpers.assert_nil(result.text:find("&amp;", 1, true), "no named entity reaches the build")
		helpers.assert_nil(result.text:find("&quot;", 1, true))
		local after = assert(Rows.cells(result.text, codes("ansi")))
		helpers.assert_eq(after.digits[7].plain.Text, "&")
	end)

	helpers.it("moves Ergo-L's cells and reads them back, Ctrl keeping the layout's digit", function()
		local text = read(REGISTRY_DIR .. "ergol/ergol.keylayout")
		local before = assert(Rows.cells(text, codes("ansi")))
		local result = assert(Rows.apply(text, { order = "symbols", edges = false }, codes("ansi")))
		helpers.assert_eq(result.changed, true)
		helpers.assert_eq(result.report.order, "symbols")
		local after = assert(Rows.cells(result.text, codes("ansi")))
		for index = 1, 10 do
			helpers.assert_eq(after.digits[index].plain.Text, before.digits[index].shift.Text, "key " .. index .. " plain")
			helpers.assert_eq(after.digits[index].shift.Text, before.digits[index].plain.Text, "key " .. index .. " shift")
		end
		-- Ctrl reached the plain keyMap through defaultIndex: it now has its own copy.
		helpers.assert_contains(result.text, '<modifier keys="anyControl"/>')
	end)

	helpers.it("gives every keyMapSet of an ISO/ANSI layout its own copy of the shortcut keyMap (bépo)", function()
		local text = read(REGISTRY_DIR .. "bepo/bepo.keylayout")
		local before = assert(Keylayout.positions(text))
		local result = assert(Rows.apply(text, { order = "digits", edges = false }, codes("iso")))
		helpers.assert_eq(result.changed, true)
		local after = assert(Keylayout.positions(result.text))
		local sets = 0
		for id, set in pairs(before.key_map_sets) do
			sets = sets + 1
			local count_before, count_after = 0, 0
			for _ in pairs(set.maps) do count_before = count_before + 1 end
			for _ in pairs(after.key_map_sets[id].maps) do count_after = count_after + 1 end
			helpers.assert_true(count_after > count_before, "keyMapSet " .. id .. " received the copied keyMap")
		end
		helpers.assert_true(sets >= 2, "bépo carries an ISO and an ANSI keyMapSet")
		-- The edited layout still parses into one consistent canonical form.
		helpers.assert_true(Keylayout.parse(result.text) ~= nil)
	end)

	helpers.it("leaves a row whose keys disagree unchanged, with the reason", function()
		local result = assert(Rows.apply(MINIMAL, { order = "symbols", edges = true }, codes("iso")))
		helpers.assert_eq(result.changed, false)
		helpers.assert_eq(result.text, MINIMAL)
		helpers.assert_eq(result.report.reason, "mixed")
	end)

	helpers.it("refuses an inline action on a moved key rather than dropping it", function()
		local text = read(REGISTRY_DIR .. "ergol/ergol.keylayout")
			:gsub('<key code="18"([^/>]*)/>', '<key code="18"%1><action id="inline"/></key>', 1)
		local result, err = Rows.apply(text, { order = "symbols", edges = false }, codes("ansi"))
		helpers.assert_nil(result)
		helpers.assert_contains(tostring(err), "inline action")
	end)

	helpers.it("renames a build with the id derived from its new name", function()
		local renamed = assert(Rows.rename(MINIMAL, "Minimal 2"))
		helpers.assert_contains(renamed, 'name="Minimal 2"')
		helpers.assert_contains(renamed, 'id="' .. Rows.keyboard_id("Minimal 2") .. '"')
		helpers.assert_true(Rows.keyboard_id("Minimal 2") ~= Rows.keyboard_id("Minimal 3"), "two builds share an id")
		local refused = Rows.rename("<keyboard/>", "x")
		helpers.assert_nil(refused)
	end)
end)
