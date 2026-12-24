--- tests/unit/platform/input/keyboard_hook/dispatch/test_number_row_admission.lua

--- ==============================================================================
--- MODULE: Which Keys The Number Row Takes
--- DESCRIPTION:
--- With a digits or symbols number row, the hook asks the row for each of its ten
--- keys and passes every other key as itself. A shortcut, AltGr, a game, a key
--- another owner consumed and a source the row does not accept keep the native
--- key. A key the row pressed stays the row's until its release.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local KEY_1, KEY_2, KEY_0 = 2, 3, 11
local ROW_CODES = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }

helpers.describe("number row: the keys it takes", function()
	helpers.it("types each of the ten keys and leaves their neighbours native", function()
		for _, case in ipairs({ { 1, false }, { KEY_1, true }, { 6, true }, { KEY_0, true }, { 12, false } }) do
			Rows.session(nil, function(s, rows)
				s.type({ case[1], 1 }, { case[1], 0 })
				local native = { case[1] .. ":1", case[1] .. ":0" }
				local typed = { "42:1", case[1] .. ":1", "42:0", case[1] .. ":0" }
				assert_eq(s.wire, case[2] and typed or native, "key " .. case[1])
				assert_eq(#rows.prepared, case[2] and 1 or 0, "the row is asked only for its own keys: " .. case[1])
			end)
		end
	end)

	helpers.it("asks for the whole row, its mode, the key's place and Shift", function()
		Rows.session(nil, function(s, rows)
			s.type({ KEY_2, 1 }, { KEY_2, 0 }, { 42, 1 }, { KEY_0, 1 })
			assert_eq(rows.prepared[1], { codes = ROW_CODES, mode = "digits", position = 2, shift = false })
			assert_eq(rows.prepared[2], { codes = ROW_CODES, mode = "digits", position = 10, shift = true })
		end)
	end)

	helpers.it("gives the row's text to the physical, consumer and character callbacks", function()
		local asked = {}
		Rows.session({ start = { onConsume = function(detail) asked[#asked + 1] = detail.key .. "/" .. detail.char end } }, function(s)
			s.type({ KEY_2, 1 }, { KEY_2, 2 }, { KEY_2, 0 })
			assert_eq(s.physical[1][3], "2", "the physical callback hears the row's text")
			assert_eq(asked, { "row 2/2" }, "the consumer hears the row's identity and text, once per press")
			assert_eq(s.first(s.chars), { "2", "2" }, "the press and its repeat each type the digit")
			assert_eq(s.wire, { "42:1", "3:1", "42:0", "42:1", "3:2", "42:0", "3:0" })
		end)
	end)

	helpers.it("keeps the native key under a shortcut modifier and under AltGr", function()
		for _, modifier in ipairs({ 29, 56, 125, 100 }) do
			Rows.session(nil, function(s, rows)
				s.type({ modifier, 1 }, { KEY_1, 1 })
				assert_eq(s.wire, { modifier .. ":1", "2:1" }, "modifier " .. modifier)
				assert_eq(#rows.prepared, 0)
			end)
		end
	end)

	helpers.it("passes a key the tap-hold engine produced as itself", function()
		local asked = 0
		local engine = { process = function(_, _, value) return { { code = KEY_1, value = value } } end,
			release_all = function() return {} end, tick = function() return {} end }
		Rows.session({ engine = engine }, function(s, rows)
			s.hook.set_number_row_native_gate(function() asked = asked + 1; return false end)
			s.type({ 30, 1 }, { 30, 0 })
			assert_eq(s.wire, { "2:1", "2:0" })
			assert_eq(#rows.prepared, 0)
			assert_eq(asked, 0, "the engine's key is no game key either")
		end)
	end)
end)

helpers.describe("number row: a game keeps its digit keys", function()
	helpers.it("leaves a press native only while the gate says true", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			Rows.session(nil, function(s)
				s.hook.set_number_row_native_gate(function() return case[1] end)
				s.type({ KEY_1, 1 })
				assert_eq(s.wire, case[2] and { "2:1" } or { "42:1", "2:1", "42:0" }, "gate " .. tostring(case[1]))
			end)
		end
	end)

	helpers.it("lets a key end as it began when the game starts or stops meanwhile", function()
		Rows.session(nil, function(s, rows)
			local gate = false
			s.hook.set_number_row_native_gate(function() return gate end)
			s.type({ KEY_1, 1 })
			gate = true
			s.type({ KEY_1, 2 }, { KEY_1, 0 })
			assert_eq(s.wire, { "42:1", "2:1", "42:0", "42:1", "2:2", "42:0", "2:0" }, "a row key repeats and lifts as a row key")
			s.wire = {}
			s.type({ KEY_1, 1 })
			gate = false
			s.type({ KEY_1, 2 }, { KEY_1, 0 })
			assert_eq(s.wire, { "2:1", "2:2", "2:0" }, "a native key repeats and lifts as itself")
			assert_eq(#rows.prepared, 2, "the row was asked for its own press and repeat only")
		end)
	end)
end)

helpers.describe("number row: refusals before anything is typed", function()
	--- The key's wire when one port refuses it, and what the row gave back.
	local function refused(prepare)
		local seen
		Rows.session(nil, function(s, rows)
			prepare(rows)
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			seen = { wire = s.wire, retired = rows.retired, running = s.hook.isRunning(), prepared = #rows.prepared }
		end)
		return seen
	end

	helpers.it("types the native key when the row has no plan for it", function()
		assert_eq(refused(function(rows) rows.on.prepare = function() return nil end end),
			{ wire = { "2:1", "2:0" }, retired = {}, running = true, prepared = 0 })
	end)

	helpers.it("types the native key and returns the plan when the text is unknown", function()
		assert_eq(refused(function(rows) rows.on.preview = function() return nil end end),
			{ wire = { "2:1", "2:0" }, retired = { 1 }, running = true, prepared = 1 })
	end)

	helpers.it("types the native key when the source is not one the row accepts", function()
		assert_eq(refused(function(rows) rows.on.input_allowed = function() return false end end),
			{ wire = { "2:1", "2:0" }, retired = {}, running = true, prepared = 0 })
	end)

	helpers.it("returns the plan when the source is refused while its text is read", function()
		assert_eq(refused(function(rows)
			rows.on.preview = function(base, plan)
				rows.on.input_allowed = function() return false end
				return base(plan)
			end
		end), { wire = { "2:1", "2:0" }, retired = { 1 }, running = true, prepared = 1 })
	end)
end)

helpers.describe("number row: a key it no longer owns", function()
	helpers.it("swallows a held row key once its source is refused, until its release", function()
		Rows.session(nil, function(s, rows)
			s.type({ KEY_1, 1 })
			rows.on.input_allowed = function() return false end
			s.type({ KEY_1, 2 })
			assert_eq(s.wire, { "42:1", "2:1", "42:0", "2:0" }, "the row releases the key and repeats nothing")
			assert_eq(rows.closes, 1, "the refused row is closed")
			rows.on.input_allowed = nil
			s.type({ KEY_1, 2 }, { KEY_1, 0 })
			assert_eq(#s.wire, 4, "the rest of that press reaches nobody")
			assert_eq(s.first(s.chars), { "1" })
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq({ s.wire[5], s.wire[#s.wire] }, { "2:1", "2:0" }, "the next press is a new one")
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("does not ask the row about a second press of a consumed key", function()
		Rows.session({ start = { onConsume = function() return true end } }, function(s, rows)
			s.type({ KEY_1, 1 }, { KEY_1, 1 }, { KEY_1, 0 })
			assert_eq(#rows.prepared, 1)
			assert_eq(s.wire, {}, "a consumed digit reaches nobody")
		end)
	end)

	helpers.it("types nothing through the row in native mode", function()
		Dispatch.session(nil, function(s)
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq(s.wire, { "2:1", "2:0" })
			assert_eq(s.first(s.chars), { "1" })
		end)
	end)
end)
