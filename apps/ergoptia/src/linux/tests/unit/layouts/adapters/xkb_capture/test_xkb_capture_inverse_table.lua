--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_inverse_table.lua

--- ==============================================================================
--- MODULE: XKB Capture Injection Table Tests
--- DESCRIPTION:
--- When inverse_table() may publish the characters the injector types with, and
--- what it says when it may not.
---
--- FEATURES & RATIONALE:
--- 1. A table read while its source changed types wrong characters, so each owner
---    that can change under the reader is changed alone, before and during it.
--- 2. A malformed native row is refused as a whole, at every bound.
--- 3. A caller that needs desktop evidence gets a table only with that evidence.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers

local CHANGED = "inverse-source-changed"
local INVALID = "invalid-inverse-table"

--- Asserts that no table is published, for this reason.
local function assert_refused(capture, require_source, reason, what)
	local built, why, receipt = capture.inverse_table(require_source)
	helpers.assert_nil(built, what)
	helpers.assert_eq(why, reason, what)
	helpers.assert_nil(receipt, what)
end





-- =========================================
-- =========================================
-- ======= 1/ Published tables =============
-- =========================================
-- =========================================

local function published()
	helpers.it("enumerates the live session in its group and returns a receipt", function()
		Session.with_session(function(capture, state)
			state.capture_group = 1
			local asked
			state.on.inverse = function(session, group) asked = { session == state.session, group } end
			state.rows = { A = { keycode = 0, level = 1, mods = {} },
				B = { keycode = 48, level = 4, mods = { "shift", "altgr" }, extra = true } }
			local built, reason, receipt = capture.inverse_table()
			helpers.assert_eq(asked, { true, 1 })
			helpers.assert_nil(reason)
			helpers.assert_eq(built, { A = { keycode = 0, level = 1, mods = {} },
				B = { keycode = 48, level = 4, mods = { "shift", "altgr" } } })
			helpers.assert_eq(capture.inverse_current(receipt), true)
			helpers.assert_eq({ capture.inverse_receipt_group(receipt) }, { 2 }, "groups count from 1 in the text model")
			helpers.assert_eq(capture.inverse_receipt_watched(receipt), false, "no desktop revokes it")
			helpers.assert_eq(Session.count(state, "source_group"), 0, "the desktop was not needed")
		end)
	end)

	helpers.it("binds the receipt to the desktop when its evidence is required", function()
		Session.with_session(function(capture, state)
			state.generation = 0
			local built, reason, receipt = capture.inverse_table(true)
			helpers.assert_eq(built.a.keycode, 30)
			helpers.assert_nil(reason)
			helpers.assert_eq(capture.inverse_receipt_watched(receipt), true)
			helpers.assert_eq({ capture.inverse_receipt_group(receipt) }, { 1 })
		end)
	end)

	helpers.it("knows no foreign receipt", function()
		Session.with_session(function(capture)
			helpers.assert_eq(capture.inverse_receipt_watched({}), false)
			local group, reason = capture.inverse_receipt_group({})
			helpers.assert_nil(group)
			helpers.assert_eq(reason, "inverse-receipt-unknown")
		end)
	end)

	helpers.it("reads the group from the desktop reader when it is the only one", function()
		Session.with_session(function(capture, state, backend)
			backend.capture_group, state.group = nil, 1
			local _, _, receipt = capture.inverse_table()
			helpers.assert_eq({ capture.inverse_receipt_group(receipt) }, { 2 })
			backend.source_group = nil
			local built, reason, none = capture.inverse_table()
			helpers.assert_eq(built.a.keycode, 30, "a backend without groups still enumerates")
			helpers.assert_nil(reason)
			helpers.assert_nil(none, "but proves nothing")
		end)
	end)

	helpers.it("accepts any group of a keymap whose groups were not counted", function()
		Session.with_backend(function(capture, state)
			state.groups, state.capture_group = nil, 5
			capture.load("keymap", "C")
			helpers.assert_true(capture.inverse_table() ~= nil)
		end)
	end)
end

helpers.describe("xkb_capture injection table: published", published)





-- =========================================
-- =========================================
-- ======= 2/ Refused sources ==============
-- =========================================
-- =========================================

local function refused_sources()
	helpers.it("needs a keymap and a backend that can enumerate", function()
		Session.with_backend(function(capture, state, backend)
			assert_refused(capture, nil, "XKB capture state is not ready")
			capture.load("keymap", "C")
			backend.inverse = nil
			assert_refused(capture, nil, "the capture backend cannot enumerate the keymap")
			helpers.assert_eq(Session.count(state, "capture_group"), 0)
		end)
	end)

	helpers.it("refuses a group outside the keymap before enumerating", function()
		Session.with_session(function(capture, state)
			for _, group in ipairs({ -1, 0.5, 2, "1" }) do
				state.capture_group = group
				assert_refused(capture, nil, "inverse-group-unavailable", tostring(group))
			end
			state.answer.capture_group = Session.raise("lost")
			assert_refused(capture, nil, "inverse-group-unavailable")
			helpers.assert_eq(Session.count(state, "inverse"), 0)
		end)
	end)

	helpers.it("refuses desktop evidence that is not complete", function()
		local current = function() return true end
		for _, answer in ipairs({ { nil, "no display" }, { 0, nil, current }, { 0, "7", current }, { 0, -1, current },
			{ 0, 1.5, current }, { 0, 7 }, { 0, 7, true }, { -1, 7, current }, { 0.5, 7, current } }) do
			Session.with_session(function(capture, state)
				state.answer.source_group = function() return answer[1], answer[2], answer[3] end
				assert_refused(capture, true, "inverse-desktop-source-unavailable")
				helpers.assert_eq(Session.count(state, "inverse"), 0)
			end)
		end
	end)

	helpers.it("passes on why the enumeration failed", function()
		Session.with_session(function(capture, state)
			state.answer.inverse = Session.raise("enumeration failed")
			assert_refused(capture, nil, "enumeration failed")
		end)
	end)
end

helpers.describe("xkb_capture injection table: refused sources", refused_sources)





-- =========================================
-- =========================================
-- ======= 3/ Sources that change ==========
-- =========================================
-- =========================================

-- The calls inside which a change can land, and whether the enumeration has run.
local MOMENTS = { { "source_group", 1, 0 }, { "capture_group", 1, 0 }, { "inverse", 1, 1 },
	{ "source_group", 2, 1 }, { "capture_group", 2, 1 }, { "seal", 1, 1 } }

local function changing_sources()
	for what, change in pairs(Session.CHANGES) do
		helpers.it("publishes nothing when " .. what .. " changes at any moment", function()
			for _, moment in ipairs(MOMENTS) do
				Session.with_session(function(capture, state, backend)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					local where = moment[1] .. " " .. moment[2]
					assert_refused(capture, true, CHANGED, where)
					helpers.assert_eq(Session.count(state, "inverse"), moment[3], where)
				end)
			end
		end)
	end

	helpers.it("ignores the desktop reader when no desktop evidence was asked", function()
		Session.with_session(function(capture, state, backend)
			Session.during(state, "inverse", 1, function()
				Session.CHANGES["the desktop reader"](capture, state, backend)
			end)
			helpers.assert_true(capture.inverse_table() ~= nil)
		end)
	end)

	helpers.it("refuses a desktop that moved during the enumeration", function()
		for _, move in ipairs({
			function(state) state.generation = 8 end,
			function(state) state.group, state.capture_group = 1, 0 end,
			function(state) state.answer.source_group = function() return nil end end,
			function(state) state.on.seal = Session.raise("the seal is gone") end,
		}) do
			Session.with_session(function(capture, state)
				Session.during(state, "inverse", 1, function() move(state) end)
				assert_refused(capture, true, CHANGED)
			end)
		end
	end)

	helpers.it("refuses a desktop that moves right after its last observation", function()
		Session.with_session(function(capture, state)
			Session.during(state, "capture_group", 2, function() state.generation = 8 end)
			assert_refused(capture, true, CHANGED)
		end)
	end)

	helpers.it("refuses a desktop another reader saw move and come back inside the seal", function()
		Session.with_session(function(capture, state)
			Session.during(state, "seal", 1, function()
				state.generation = 8
				capture.source_generation()
				state.generation = 7
			end)
			assert_refused(capture, true, CHANGED)
		end)
	end)

	helpers.it("refuses a capture that changed group, even when it changed back", function()
		for _, final in ipairs({ 1, 0 }) do
			Session.with_session(function(capture, state)
				Session.during(state, "inverse", 1, function()
					state.capture_group = 1
					capture.process(99, 1)
					state.capture_group = final
				end)
				assert_refused(capture, nil, CHANGED)
			end)
		end
	end)
end

helpers.describe("xkb_capture injection table: changing sources", changing_sources)





-- =========================================
-- =========================================
-- ======= 4/ Malformed rows ===============
-- =========================================
-- =========================================

--- A valid row with some fields replaced.
local function row(fields)
	local built = { keycode = 30, level = 1, mods = {} }
	for key, value in pairs(fields) do built[key] = value end
	return built
end

local MALFORMED = {
	{ "no table", "rows" },
	{ "a table with a metatable", setmetatable({}, {}) },
	{ "a character that is no string", { [97] = row({}) } },
	{ "a row that is no table", { a = 30 } },
	{ "a row with a metatable", { a = setmetatable(row({}), {}) } },
	{ "a keycode that is no number", { a = row({ keycode = "30" }) } },
	{ "a negative keycode", { a = row({ keycode = -1 }) } },
	{ "a fractional keycode", { a = row({ keycode = 1.5 }) } },
	{ "a level that is no number", { a = row({ level = "1" }) } },
	{ "a level below 1", { a = row({ level = 0 }) } },
	{ "a fractional level", { a = row({ level = 1.5 }) } },
	{ "modifiers that are no table", { a = row({ mods = "shift" }) } },
	{ "modifiers with a metatable", { a = row({ mods = setmetatable({}, {}) }) } },
	{ "a modifier that is no string", { a = row({ mods = { 1 } }) } },
	{ "a named modifier", { a = row({ mods = { "shift", held = "altgr" } }) } },
	{ "a modifier at 0", { a = row({ mods = { "shift", [0] = "altgr" } }) } },
	{ "a modifier between two others", { a = row({ mods = { "shift", "altgr", [1.5] = "ctrl" } }) } },
	{ "a modifier after a hole", { a = row({ mods = { "shift", [3] = "altgr" } }) } },
}

helpers.describe("xkb_capture injection table: malformed rows", function()
	for _, case in ipairs(MALFORMED) do
		helpers.it("refuses " .. case[1], function()
			Session.with_session(function(capture, state)
				state.answer.inverse = function() return case[2] end
				assert_refused(capture, nil, INVALID)
			end)
		end)
	end
end)
