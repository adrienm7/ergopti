--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_number_row.lua

--- ==============================================================================
--- MODULE: XKB Capture Number Row Receipt Tests
--- DESCRIPTION:
--- Which number-row requests are answered, with which reason the others are
--- refused, and when a receipt stops opening its levels.
---
--- FEATURES & RATIONALE:
--- 1. A receipt describes one keymap, one group and one list of ten keys: each of
---    them is changed alone, at every native call.
--- 2. A wrong question does not end a receipt; a changed source ends it for good.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
package.loaded["tests.support.layouts.adapters.number_row_native_levels_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local Rows = require("tests.support.layouts.adapters.number_row_native_levels_fixture")
local helpers = Session.helpers

local CHANGED = "number-row-native-source-changed"

--- The ten codes of the number row, with some of them replaced.
local function codes(changes)
	local list = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
	for index, code in pairs(changes or {}) do list[index] = code end
	return list
end

--- with_session over a backend that reads the number row of the fixture.
local function with_row(body)
	Session.with_session(function(capture, state, backend)
		Session.install(state, backend, "number_row_levels", function() return Rows.rows() end)
		body(capture, state, backend)
	end)
end

--- Asserts that no receipt is issued, for this reason.
local function assert_refused(capture, request, expected, what)
	local receipt, reason = capture.number_row_levels(request)
	helpers.assert_nil(receipt, what)
	helpers.assert_eq(reason, expected, what)
end

local CHANGES = {
	["the session"] = Session.CHANGES["the session"],
	["the native map"] = Session.CHANGES["the native map"],
	["the desktop reader"] = Session.CHANGES["the desktop reader"],
	["the enumerator"] = Session.replace_function("number_row_levels"),
	["the group count"] = function(_, state) state.session.groups = 3 end,
}





-- =========================================
-- =========================================
-- ======= 1/ Requests =====================
-- =========================================
-- =========================================

local function requests()
	helpers.it("answers for ten keys and describes the source it read", function()
		with_row(function(capture, state)
			state.group = 1
			local asked
			state.on.number_row_levels = function(session, list, group)
				asked = { session == state.session, #list, group }
			end
			local receipt, reason = capture.number_row_levels(codes())
			helpers.assert_nil(reason)
			helpers.assert_eq(asked, { true, 10, 1 })
			local view = capture.number_row_view(receipt, codes())
			helpers.assert_eq(view.generation, capture.source_generation())
			helpers.assert_eq({ view.group, view.groups, view.keymap }, { 1, 2, "controlled-map" })
			helpers.assert_eq(view.codes, codes())
			helpers.assert_eq(view.levels[true][10].shift.text, ")")
		end)
	end)

	helpers.it("issues an opaque receipt nobody can write to", function()
		with_row(function(capture)
			local receipt = capture.number_row_levels(codes())
			helpers.assert_eq(next(receipt), nil)
			helpers.assert_eq(getmetatable(receipt), false)
			local written, reason = pcall(function() receipt.levels = {} end)
			helpers.assert_eq(written, false)
			helpers.assert_contains(reason, "native row receipts are immutable")
			helpers.assert_contains(reason, "test_xkb_capture_number_row", "the message names the writer")
			helpers.assert_nil(rawget(receipt, "levels"))
		end)
	end)

	helpers.it("refuses a request that is not ten distinct registered keys", function()
		with_row(function(capture, state)
			local unavailable, invalid = "number-row-source-unavailable", "number-row-invalid-positions"
			local nine, eleven = codes(), codes({ [11] = 12 })
			nine[10] = nil
			for _, request in ipairs({ "row", setmetatable(codes(), {}), nine, eleven }) do
				assert_refused(capture, request, unavailable, helpers.inspect(request))
			end
			local hole = codes()
			hole[5] = nil
			helpers.assert_eq(#hole, 10, "a hole the length does not show")
			for _, stray in ipairs({ 0, 1.5, 14 }) do
				local shifted = codes({ [stray] = 12 })
				shifted[5] = nil
				helpers.assert_eq(#shifted, 10)
				assert_refused(capture, shifted, invalid, "ten keys, one at position " .. stray)
			end
			for _, request in ipairs({ codes({ 0 }), codes({ 768 }), codes({ 2.5 }), codes({ "2" }), codes({ 3 }),
				codes({ [0] = 12 }), codes({ [1.5] = 12 }), codes({ extra = 12 }), hole }) do
				assert_refused(capture, request, invalid, helpers.inspect(request))
			end
			helpers.assert_eq(state.calls, {})
			for _, edge in ipairs({ 1, 767 }) do
				assert_refused(capture, codes({ edge }), "number-row-native-levels-refused", "a registered key is asked for")
			end
		end)
	end)
end

helpers.describe("xkb_capture number row: requests", requests)

local function unproved_sources()
	helpers.it("needs a session, an enumerator and desktop evidence", function()
		Session.with_backend(function(capture, state, backend)
			Session.install(state, backend, "number_row_levels", function() return Rows.rows() end)
			assert_refused(capture, codes(), "number-row-source-unavailable")
			capture.load("keymap", "C")
			state.answer.source_group = function() return nil, "no display" end
			assert_refused(capture, codes(), "number-row-native-source-unverified")
			backend.number_row_levels = nil
			assert_refused(capture, codes(), "number-row-source-unavailable")
		end)
	end)

	helpers.it("answers the native qualification only with a session that can", function()
		Session.with_backend(function(capture, state, backend)
			helpers.assert_nil(capture._capture_number_row_levels_for_test(codes()))
			capture.load("keymap", "C")
			helpers.assert_nil(capture._capture_number_row_levels_for_test(codes()))
			Session.install(state, backend, "number_row_levels", function() return "rows" end)
			helpers.assert_eq(capture._capture_number_row_levels_for_test(codes()), "rows")
			state.capture_group = "none"
			helpers.assert_nil(capture._capture_number_row_levels_for_test(codes()))
		end)
	end)

	helpers.it("needs a countable keymap with a text", function()
		with_row(function(capture, state)
			for _, groups in ipairs({ 0, 33, 1.5, "2", false }) do
				state.session.groups = groups
				assert_refused(capture, codes(), "number-row-native-groups-unavailable", tostring(groups))
			end
			for _, groups in ipairs({ 1, 32 }) do
				state.session.groups = groups
				helpers.assert_true(capture.number_row_levels(codes()) ~= nil, groups .. " groups")
			end
			for _, map in ipairs({ "", 7 }) do
				state.session.identity = map
				assert_refused(capture, codes(), "number-row-native-map-unavailable")
			end
		end)
	end)

	helpers.it("refuses rows it cannot use", function()
		with_row(function(capture, state)
			state.answer.number_row_levels = function() return "rows" end
			assert_refused(capture, codes(), CHANGED)
			state.answer.number_row_levels = Session.raise("translation failed")
			assert_refused(capture, codes(), CHANGED)
			state.answer.number_row_levels = function() return {} end
			assert_refused(capture, codes(), "number-row-native-levels-refused")
		end)
	end)
end

helpers.describe("xkb_capture number row: unproved sources", unproved_sources)





-- =========================================
-- =========================================
-- ======= 2/ Sources that change ==========
-- =========================================
-- =========================================

--- Rows whose first text is read through `change`, so it lands inside the validation.
local function rows_changing(change)
	local rows = Rows.rows()
	local text = rows[1].text
	rows[1].text = nil
	setmetatable(rows[1], { __index = function(_, key)
		if key ~= "text" then return nil end
		change()
		return text
	end })
	return rows
end

local function changing_sources()
	for what, change in pairs(CHANGES) do
		helpers.it("issues nothing when " .. what .. " changes at any moment", function()
			local moments = { { "source_group", 1 }, { "number_row_levels", 1 }, { "source_group", 2 } }
			-- The map and its group count are first read after the first observation.
			if what == "the native map" or what == "the group count" then table.remove(moments, 1) end
			for _, moment in ipairs(moments) do
				with_row(function(capture, state, backend)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					-- Rows that would be refused too: the change must be found first.
					if moment[2] == 2 then state.answer.number_row_levels = function() return {} end end
					assert_refused(capture, codes(), CHANGED, moment[1] .. moment[2])
					helpers.assert_eq(Session.count(state, "source_group"), moment[2], "a lost source is not read again")
				end)
			end
			with_row(function(capture, state, backend)
				state.answer.number_row_levels = function()
					return rows_changing(function() change(capture, state, backend) end)
				end
				assert_refused(capture, codes(), CHANGED, "validation")
			end)
		end)

		helpers.it("ends a receipt for good when " .. what .. " changes", function()
			for _, inside in ipairs({ false, true }) do
				with_row(function(capture, state, backend)
					local receipt = capture.number_row_levels(codes())
					local before = {}
					for name, call in pairs(backend) do before[name] = call end
					local function apply() change(capture, state, backend) end
					if inside then state.on.source_group = apply else apply() end
					state.calls = {}
					helpers.assert_nil(capture.number_row_view(receipt, codes()))
					helpers.assert_eq(Session.count(state, "source_group"), inside and 1 or 0)
					for name, call in pairs(before) do backend[name] = call end
					state.on = {}
					state.session.identity, state.session.groups = "controlled-map", 2
					helpers.assert_nil(capture.number_row_view(receipt, codes()), "for good")
				end)
			end
		end)
	end

	helpers.it("follows the desktop, not only the capture's owners", function()
		for _, field in ipairs({ "group", "generation" }) do
			with_row(function(capture, state)
				local receipt = capture.number_row_levels(codes())
				Session.during(state, "number_row_levels", 1, function() state[field] = state[field] + 1 end)
				assert_refused(capture, codes(), CHANGED, field)
				helpers.assert_nil(capture.number_row_view(receipt, codes()))
			end)
		end
	end)

	helpers.it("answers only for its own keys and stays open after a wrong question", function()
		with_row(function(capture, state)
			local receipt = capture.number_row_levels(codes())
			helpers.assert_nil(capture.number_row_view({}, codes()))
			local nine = codes()
			nine[10] = nil
			local hole = codes()
			hole[5] = nil
			for _, question in ipairs({ "row", hole, nine, setmetatable(codes(), {}), codes({ 12 }), codes({ extra = 12 }) }) do
				helpers.assert_nil(capture.number_row_view(receipt, question))
			end
			for _, spoil in ipairs({ function(list) list[10] = nil end, function(list) setmetatable(list, {}) end,
				function(list) list[1] = 12 end }) do
				local question = codes()
				state.on.source_group = function() spoil(question) end
				helpers.assert_nil(capture.number_row_view(receipt, question))
				state.on = {}
			end
			helpers.assert_true(capture.number_row_view(receipt, codes()) ~= nil)
		end)
	end)
end

helpers.describe("xkb_capture number row: changing sources", changing_sources)
