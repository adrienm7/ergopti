--- _shared/tests/lua/layouts/emulation/number_row_native_contract.lua

--- ==============================================================================
--- MODULE: Native Number Row Levels Contract
--- DESCRIPTION:
--- Pins layouts/engine/layout/number_row_native.lua on hand-built native facts:
--- which forty rows it accepts from each platform, when a row can be reordered,
--- and which native action a number key then sends.
--- ==============================================================================

local Native = require("layouts.engine.layout.number_row_native")

local M = {}

local CODES = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }

--- Forty rows: the digit on Shift, a symbol on the base level (AZERTY like).
local function native_rows(platform)
	local rows = {}
	for index = 1, 40 do
		local position = (index - 1) % 10 + 1
		local caps = index > 20
		local shift = (index > 10 and index <= 20) or index > 30
		local digit = tostring(position % 10)
		local row = { code = CODES[position], caps = caps, shift = shift, text = shift and digit or "&" }
		if platform == "hs" then
			row.dead_state = 0
		else
			row.keysym, row.dead = 100 + index, false
		end
		rows[index] = row
	end
	return rows
end

local function codes_copy()
	local codes = {}
	for index, code in ipairs(CODES) do codes[index] = code end
	return codes
end

local function typed(platform, edit)
	local rows, codes = native_rows(platform), codes_copy()
	if edit then edit(rows, codes) end
	return Native.levels(platform, rows, codes)
end

local function accept_cases(helpers)
	helpers.it("publishes forty ten-key rows", function()
		helpers.assert_eq(Native.POSITIONS, 10)
		helpers.assert_eq(Native.LEVELS, 40)
	end)

	for _, platform in ipairs({ "hs", "linux" }) do
		helpers.it("types each " .. platform .. " row into its caps, position and shift level", function()
			local levels = typed(platform, function(rows)
				for index, row in ipairs(rows) do row.text = "t" .. index end
			end)
			for _, case in ipairs({ { false, 1, "plain", 1 }, { false, 1, "shift", 11 }, { true, 1, "plain", 21 },
				{ true, 10, "shift", 40 }, { false, 10, "plain", 10 }, { true, 3, "plain", 23 } }) do
				local pair = levels[case[1]][case[2]]
				local level = pair[case[3]]
				helpers.assert_eq(level.text, "t" .. case[4])
				helpers.assert_eq(level.caps, case[1])
				helpers.assert_eq(level.shift, case[3] == "shift")
				helpers.assert_eq(level.code, CODES[case[2]])
				helpers.assert_eq(pair.code, CODES[case[2]])
				helpers.assert_eq(pair.digit, tostring(case[2] % 10))
				helpers.assert_eq(level.dead, false)
				if platform == "hs" then
					helpers.assert_eq(level.native_action.dead_state, 0)
				else
					helpers.assert_eq(level.native_action.keysym, 100 + case[4])
					helpers.assert_eq(level.native_action.dead, false)
				end
			end
		end)
	end

	helpers.it("keeps a dead key's native action, empty output included", function()
		local hs = typed("hs", function(rows) rows[1].dead_state, rows[1].text = 4294967295, "" end)
		helpers.assert_eq(hs[false][1].plain.dead, true)
		helpers.assert_eq(hs[false][1].plain.native_action.dead_state, 4294967295)
		local linux = typed("linux", function(rows) rows[1].dead, rows[1].keysym = true, 4294967295 end)
		helpers.assert_eq(linux[false][1].plain.dead, true)
		helpers.assert_eq(linux[false][1].plain.native_action.keysym, 4294967295)
		helpers.assert_true(typed("linux", function(rows) rows[1].keysym = 0 end) ~= nil)
	end)

	helpers.it("accepts each platform's key code and text bounds", function()
		helpers.assert_true(typed("hs", function(rows, codes)
			codes[1] = 0
			for index = 1, 40, 10 do rows[index].code = 0 end
		end) ~= nil)
		for platform, code in pairs({ hs = 127, linux = 767 }) do
			helpers.assert_true(typed(platform, function(rows, codes)
				codes[1] = code
				for index = 1, 40, 10 do rows[index].code = code end
			end) ~= nil, platform)
		end
		helpers.assert_true(typed("hs", function(rows)
			rows[1].text = string.rep("a", Native.MAX_TEXT_BYTES)
		end) ~= nil)
	end)
end

local function refusal_cases(helpers)
	--- Sets the first key's code in the list and in its four rows.
	local function recoded(code)
		return function(rows, codes)
			codes[1] = code
			for index = 1, 40, 10 do rows[index].code = code end
		end
	end
	local function row_with(index, key, value)
		return function(rows) rows[index][key] = value end
	end
	local both = {
		recoded(-1), recoded(1.5), recoded("2"), recoded(768), recoded(3),
		function(rows) rows[40] = nil end, function(rows) rows[41] = rows[40] end,
		function(rows) rows[5] = nil end, function(rows) rows.extra = true end, function(rows) rows[0] = true end,
		function(_, codes) codes[10] = nil end, function(_, codes) codes[11] = 12 end,
		-- A hole hidden behind a stray key keeps the length and the key count.
		function(rows) rows[5], rows.extra = nil, true end, function(rows) rows[5], rows[0] = nil, true end,
		function(rows) rows[5], rows[1.5] = nil, true end, function(_, codes) codes[5], codes.extra = nil, 6 end,
		row_with(2, "text", "\0a"), function(rows) rows[2] = "row" end, row_with(2, "code", 99), row_with(2, "caps", true),
		row_with(22, "caps", false), row_with(2, "shift", true), row_with(12, "shift", false),
		row_with(2, "text", 4), row_with(2, "text", "a\0b"), row_with(2, "text", "\255"),
		function(rows) rows[2].text = string.rep("a", Native.MAX_TEXT_BYTES + 1) end,
	}
	local platform_only = {
		hs = { recoded(128), row_with(3, "dead_state", -1), row_with(3, "dead_state", 4294967296),
			row_with(3, "dead_state", "0") },
		linux = { recoded(0), row_with(3, "keysym", -1), row_with(3, "keysym", 4294967296), row_with(3, "keysym", "1"),
			row_with(3, "dead", 0), function(rows) rows[3].dead, rows[3].keysym = true, 0 end },
	}

	helpers.it("refuses every malformed native fact", function()
		for _, platform in ipairs({ "hs", "linux" }) do
			for index, edit in ipairs(both) do
				helpers.assert_nil(typed(platform, edit), platform .. " shared " .. index)
			end
			for index, edit in ipairs(platform_only[platform]) do
				helpers.assert_nil(typed(platform, edit), platform .. " own " .. index)
			end
		end
		helpers.assert_nil(Native.levels("ahk", native_rows("linux"), codes_copy()))
		helpers.assert_nil(Native.levels("linux", "rows", codes_copy()))
		helpers.assert_nil(Native.levels("linux", native_rows("linux"), "codes"))
	end)
end

--- Expects capable() to refuse the levels once `edit` spoiled one pair.
local function spoiled(edit, caps)
	local levels = typed("linux")
	edit(levels[caps == true][4], levels)
	return levels
end

local function capable_cases(helpers)
	helpers.it("reorders a row with the digit on exactly one level of every key", function()
		for _, mode in ipairs({ "digits", "symbols" }) do
			helpers.assert_eq(Native.capable(typed("linux"), mode), true, mode)
		end
		helpers.assert_eq(Native.capable(typed("linux"), "native"), false)
		helpers.assert_eq(Native.capable(typed("linux"), "other"), false)
		helpers.assert_eq(Native.capable(nil, "digits"), false)
	end)

	helpers.it("reorders a key at the highest Linux key code", function()
		local top = typed("linux", function(rows, codes)
			codes[1] = 767
			for index = 1, 40, 10 do rows[index].code = 767 end
		end)
		helpers.assert_eq(Native.capable(top, "digits"), true)
	end)

	helpers.it("refuses a row one of whose keys cannot be reordered", function()
		local edits = {
			function(_, levels) levels[false] = nil end,
			function(_, levels) levels[false][10] = nil end,
			function(_, levels) levels[false][4] = "pair" end,
			function(pair) pair.digit = "5" end,
			function(pair) pair.code = 1.5 end,
			function(pair) pair.code, pair.plain.code, pair.shift.code = 768, 768, 768 end,
			function(pair) pair.plain = 5 end,
			-- A wrong digit stays wrong even when a level types it.
			function(pair) pair.digit, pair.shift.text = "5", "5" end,
			function(pair) pair.shift = false end,
			function(pair) pair.plain.dead = nil end,
			function(pair) pair.shift.dead = 0 end,
			function(pair) pair.plain.text = 3 end,
			function(pair) pair.shift.text = "a\0" end,
			function(pair) pair.plain.code = 99 end,
			function(pair) pair.shift.code = 99 end,
			function(pair) pair.plain.caps = not pair.plain.caps end,
			function(pair) pair.shift.caps = not pair.shift.caps end,
			function(pair) pair.plain.shift = true end,
			function(pair) pair.shift.shift = false end,
			function(pair) pair.plain.native_action = nil end,
			function(pair) pair.shift.native_action = 1 end,
			function(pair) pair.plain.text = "4" end,
			function(pair) pair.shift.text = "x" end,
			function(pair) pair.shift.dead = true end,
		}
		for index, edit in ipairs(edits) do
			for _, caps in ipairs({ false, true }) do
				if not (caps and index <= 2) then
					helpers.assert_eq(Native.capable(spoiled(edit, caps), "digits"), false, index .. " " .. tostring(caps))
				end
			end
		end
		local caps_missing = typed("linux")
		caps_missing[true] = nil
		helpers.assert_eq(Native.capable(caps_missing, "digits"), false)
	end)

	helpers.it("needs something to type as the symbol only when symbols come first", function()
		local silent = spoiled(function(pair) pair.plain.text = "" end)
		helpers.assert_eq(Native.capable(silent, "symbols"), false)
		helpers.assert_eq(Native.capable(silent, "digits"), true)
		local dead = spoiled(function(pair) pair.plain.text, pair.plain.dead = "", true end)
		helpers.assert_eq(Native.capable(dead, "symbols"), true)
		local digit_dead = spoiled(function(pair) pair.plain.text, pair.plain.dead = "4", true end)
		helpers.assert_eq(Native.capable(digit_dead, "digits"), true, "a dead key is never the digit")
	end)
end

local function select_cases(helpers)
	helpers.it("sends the digit first or the symbol first, inverted by a held Shift", function()
		-- position 4 base level types "&" and Shift types "4"; reversed below.
		local forward = typed("linux")
		local reversed = typed("linux", function(rows)
			for index, row in ipairs(rows) do row.text = row.shift and "&" or tostring(((index - 1) % 10 + 1) % 10) end
		end)
		for _, levels in ipairs({ forward, reversed }) do
			for _, caps in ipairs({ false, true }) do
				for _, case in ipairs({ { "digits", false, "4" }, { "digits", true, "&" },
					{ "symbols", false, "&" }, { "symbols", true, "4" } }) do
					local level = Native.select(levels, case[1], 4, caps, case[2])
					helpers.assert_eq(level.text, case[3], case[1] .. " " .. tostring(case[2]))
					helpers.assert_eq(level.caps, caps)
				end
			end
		end
		helpers.assert_eq(Native.select(forward, "digits", 10, false, false).text, "0")
	end)

	helpers.it("selects nothing for an impossible request", function()
		local levels = typed("linux")
		for index, case in ipairs({
			{ levels, "native", 1, false, false }, { levels, "other", 1, false, false },
			{ levels, "digits", 0, false, false }, { levels, "digits", 11, false, false },
			{ levels, "digits", 1.5, false, false }, { levels, "digits", 1, nil, false },
			{ levels, "digits", 1, false, nil }, { levels, "digits", 1, 0, false },
			{ spoiled(function(pair) pair.shift.text = "x" end), "digits", 1, false, false },
		}) do
			helpers.assert_nil(Native.select(case[1], case[2], case[3], case[4], case[5]), "case " .. index)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("native number-row levels: typing the facts (shared contract)", function()
		accept_cases(helpers)
		refusal_cases(helpers)
	end)
	helpers.describe("native number-row levels: ordering (shared contract)", function()
		capable_cases(helpers)
		select_cases(helpers)
	end)
end

return M
