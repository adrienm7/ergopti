--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_chord_receipts.lua

--- ==============================================================================
--- MODULE: XKB Capture Chord Receipt Tests
--- DESCRIPTION:
--- Which physical shortcut chords are read, what the desktop must say about its
--- modifiers first, and which native answers are refused.
---
--- FEATURES & RATIONALE:
--- 1. A chord read while a modifier is held or latched names another symbol, so
---    every field of the desktop's modifier report is falsified alone.
--- 2. A native row that differs from its request in any way is refused whole.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers

local INVALID = "physical-source-invalid-request"
local UNVERIFIED = "physical-source-unverified"
local CHANGED = "physical-source-changed"
local BAD_ROWS = "physical-source-invalid-response"
local UNAVAILABLE = "physical-input-modifiers-unavailable"

--- The two valid rows of each request: CapsLock off, then on.
local function rows_for(requests)
	local rows = {}
	for _, request in ipairs(requests) do
		for _, caps in ipairs({ false, true }) do
			local mods = {}
			for role, wanted in pairs(request.mods) do mods[role] = wanted end
			rows[#rows + 1] = { code = request.code, mods = mods, caps = caps, dead = false,
				identity = caps and "J" or "j", keysym = caps and 0x4a or 0x6a }
		end
	end
	return rows
end

--- with_backend over a backend that also reads chords and native modifiers.
local function with_chord_backend(body)
	Session.with_backend(function(capture, state, backend)
		state.locks = { mods = 2, base_mods = 0, latched_mods = 0, locked_mods = 2,
			locked_generation = 9, input_generation = 3 }
		Session.install(state, backend, "chord_source_identity", function()
			local proof = { group = state.group, generation = state.generation,
				observed_current = function()
					if state.on.seal then state.on.seal() end
					return true
				end }
			for field, value in pairs(state.locks) do proof[field] = value end
			return proof
		end)
		Session.install(state, backend, "chord_sources", function(_, requests) return rows_for(requests) end)
		body(capture, state, backend)
	end)
end

local function with_chords(body)
	with_chord_backend(function(capture, state, backend)
		helpers.assert_eq(capture.load("keymap", "C"), true)
		state.calls = {}
		body(capture, state, backend)
	end)
end

--- One request, with some fields replaced.
local function request(changes)
	local built = { code = 36, mods = { ctrl = true, alt = false } }
	for key, value in pairs(changes or {}) do built[key] = value end
	return { built }
end

local function assert_refused(capture, requests, expected, what)
	local receipt, reason = capture.chord_sources(requests)
	helpers.assert_nil(receipt, what)
	helpers.assert_eq(reason, expected, what)
end

--- A key event between two reads: same map, same group, another physical moment.
local function key_event(capture) capture.process(42, 0) end





-- =========================================
-- =========================================
-- ======= 1/ Requests =====================
-- =========================================
-- =========================================

local function replaced_owner()
	helpers.it("refuses chords read from a capture that ended meanwhile", function()
		for what, change in pairs({
			cleared = function(capture) capture.clear() end,
			["without a backend"] = function(capture) capture._reset_backend() end,
			["reset where the desktop answers no more"] = function(capture, state)
				state.answer.source_group = function() return nil, "no answer" end
				helpers.assert_eq(capture.reset_state(), true)
			end,
		}) do
			with_chords(function(capture, state)
				state.on.chord_sources = function() change(capture, state) end
				assert_refused(capture, request(), CHANGED, what)
			end)
		end
	end)
end

helpers.describe("xkb_capture chords: an owner that ends", replaced_owner)

local function requests()
	helpers.it("reads each chord with the desktop's own locks", function()
		with_chords(function(capture, state)
			local asked
			state.on.chord_sources = function(session, list, group, locked)
				asked = { session == state.session, #list, list[2].code, list[2].mods, group, locked }
			end
			state.group = 1
			local list = { { code = 1, mods = {} }, { code = 767, mods = { shift = true, super = false } } }
			local receipt, reason = capture.chord_sources(list)
			helpers.assert_nil(reason)
			helpers.assert_eq(asked, { true, 2, 767, { shift = true, super = false }, 1, 2 })
			local view = capture.chord_source_view(receipt)
			helpers.assert_eq({ view.group, view.generation }, { 1, (capture.source_generation()) })
			helpers.assert_eq(view.chords, rows_for(list))
		end)
	end)

	helpers.it("refuses a malformed request before any native read", function()
		with_chords(function(capture, state)
			for _, list in ipairs({ request({ code = 0 }), request({ code = 768 }), request({ code = 1.5 }),
				request({ code = "36" }), request({ mods = "ctrl" }), request({ mods = setmetatable({}, {}) }),
				request({ mods = { altgr = true } }), request({ mods = { shift = 1 } }), request({ note = "x" }),
				{ "chord" }, { 5 }, { setmetatable(request()[1], {}) }, { request()[1], extra = request()[1] },
				{ request()[1], [0] = request()[1] }, { request()[1], request()[1], [1.5] = request()[1] },
				{ request()[1], [9] = request()[1] }, { request()[1], nil, request()[1] } }) do
				assert_refused(capture, list, INVALID, helpers.inspect(list))
			end
			for _, stray in ipairs({ 0, 1.5, 12 }) do
				local list = { request()[1], request()[1], request()[1], request()[1] }
				list[2], list[stray] = nil, request()[1]
				helpers.assert_eq(#list, 4)
				assert_refused(capture, list, INVALID, "four chords, one at position " .. stray)
			end
			helpers.assert_eq(state.calls, {})
		end)
	end)
end

helpers.describe("xkb_capture chords: requests", requests)

local function unproved_sources()
	helpers.it("answers the native qualification only with a session that can", function()
		with_chord_backend(function(capture, state, backend)
			helpers.assert_nil(capture._capture_chord_sources_for_test(request()))
			capture.load("keymap", "C")
			helpers.assert_eq(#capture._capture_chord_sources_for_test(request()), 2)
			state.capture_group = "none"
			helpers.assert_nil(capture._capture_chord_sources_for_test(request()))
			state.capture_group, backend.chord_sources = nil, nil
			helpers.assert_nil(capture._capture_chord_sources_for_test(request()))
		end)
	end)

	helpers.it("needs a session and both native readers", function()
		with_chord_backend(function(capture)
			assert_refused(capture, request(), "physical-source-unavailable")
		end)
		for _, name in ipairs({ "chord_sources", "chord_source_identity" }) do
			with_chords(function(capture, _, backend)
				assert_refused(capture, "chords", "physical-source-unavailable")
				assert_refused(capture, setmetatable(request(), {}), "physical-source-unavailable")
				backend[name] = nil
				assert_refused(capture, request(), "physical-source-unavailable", name)
			end)
		end
	end)

	helpers.it("needs the desktop's group and generation to agree with its modifiers", function()
		for _, break_it in ipairs({
			function(state) state.answer.source_group = function() return nil, "no display" end end,
			function(state) state.locks.group = 1 end,
			function(state) state.locks.generation = 8 end,
		}) do
			with_chords(function(capture, state)
				break_it(state)
				assert_refused(capture, request(), UNVERIFIED)
				helpers.assert_eq(Session.count(state, "chord_sources"), 0)
			end)
		end
	end)

	helpers.it("does not read the modifiers of an unproved desktop", function()
		with_chords(function(capture, state)
			state.answer.source_group = function() return nil, "no display" end
			assert_refused(capture, request(), UNVERIFIED)
			helpers.assert_eq(Session.count(state, "chord_source_identity"), 0)
		end)
	end)

	helpers.it("refuses a session or a key event that changes the start of the read", function()
		for _, name in ipairs({ "source_group", "chord_source_identity" }) do
			for _, change in ipairs({ Session.CHANGES["the session"], key_event }) do
				with_chords(function(capture, state, backend)
					Session.during(state, name, 1, function() change(capture, state, backend) end)
					assert_refused(capture, request(), UNVERIFIED, name)
					helpers.assert_eq(Session.count(state, "chord_source_identity"), name == "source_group" and 0 or 1)
					helpers.assert_eq(Session.count(state, "chord_sources"), 0)
				end)
			end
		end
	end)
end

helpers.describe("xkb_capture chords: unproved sources", unproved_sources)





-- =========================================
-- =========================================
-- ======= 2/ The modifier report ==========
-- =========================================
-- =========================================

local FIELDS = { "group", "generation", "locked_mods", "locked_generation", "input_generation", "mods",
	"base_mods", "latched_mods" }

local function modifier_report()
	helpers.it("needs every field as a whole number", function()
		for _, field in ipairs(FIELDS) do
			for _, value in ipairs({ "0", -1, 0.5, false }) do
				with_chords(function(capture, state)
					state.locks[field] = value
					assert_refused(capture, request(), UNAVAILABLE, field .. " " .. tostring(value))
				end)
			end
		end
	end)

	helpers.it("accepts masks of eight real modifiers and no wider one", function()
		with_chords(function(capture, state)
			state.locks.mods, state.locks.locked_mods = 255, 255
			helpers.assert_true(capture.chord_sources(request()) ~= nil)
		end)
		for _, field in ipairs({ "mods", "base_mods", "latched_mods", "locked_mods" }) do
			with_chords(function(capture, state)
				state.locks[field] = 256
				assert_refused(capture, request(), UNAVAILABLE, field)
			end)
		end
	end)

	helpers.it("refuses modifiers that are held or latched", function()
		for _, field in ipairs({ "base_mods", "latched_mods", "mods" }) do
			with_chords(function(capture, state)
				state.locks[field] = 1
				assert_refused(capture, request(), "physical-input-modifiers-unsupported", field)
			end)
		end
	end)

	helpers.it("refuses a report that fails", function()
		for _, answer in ipairs({ function() return nil, "no display" end, Session.raise("lost") }) do
			with_chords(function(capture, state)
				state.answer.chord_source_identity = answer
				assert_refused(capture, request(), UNAVAILABLE)
			end)
		end
	end)

	helpers.it("refuses a report that differs after the read, and ends an issued receipt", function()
		for _, field in ipairs({ "locked_generation", "input_generation", "group", "generation" }) do
			with_chords(function(capture, state)
				state.on.chord_sources = function() state.locks[field] = 5 end
				assert_refused(capture, request(), CHANGED, field)
			end)
			with_chords(function(capture, state)
				local receipt = capture.chord_sources(request())
				state.locks[field] = 5
				local view, reason = capture.chord_source_view(receipt)
				helpers.assert_nil(view)
				helpers.assert_eq(reason, CHANGED, field)
			end)
		end
		with_chords(function(capture, state)
			state.on.chord_sources = function() state.locks.mods, state.locks.locked_mods = 0, 0 end
			assert_refused(capture, request(), CHANGED, "another lock")
		end)
	end)
end

helpers.describe("xkb_capture chords: the modifier report", modifier_report)





-- =========================================
-- =========================================
-- ======= 3/ Native rows ==================
-- =========================================
-- =========================================

-- One way each to spoil the two rows of one chord.
local SPOILED = {
	["another key"] = function(rows) rows[2].code = 37 end,
	["no modifiers"] = function(rows) rows[1].mods = nil end,
	["a modifier less"] = function(rows) rows[1].mods.alt = nil end,
	["a modifier more"] = function(rows) rows[1].mods.super = false end,
	["another modifier value"] = function(rows) rows[1].mods.ctrl = false end,
	["no dead flag"] = function(rows) rows[1].dead = nil end,
	["CapsLock on first"] = function(rows) rows[1].caps = true end,
	["CapsLock off second"] = function(rows) rows[2].caps = false end,
	["a symbol that is no number"] = function(rows) rows[1].keysym = "j" end,
	["symbol 0"] = function(rows) rows[1].keysym = 0 end,
	["a fractional symbol"] = function(rows) rows[1].keysym = 1.5 end,
	["a symbol above 32 bits"] = function(rows) rows[1].keysym = 4294967296 end,
	["an identity that is no text"] = function(rows) rows[1].identity = 106 end,
	["a row that is no table"] = function(rows) rows[2] = "row" end,
	["a missing row"] = function(rows) rows[2] = nil end,
	["a third row"] = function(rows) rows[3] = rows[1] end,
	["a row at 0"] = function(rows) rows[0] = rows[2] end,
	["a row at a fraction"] = function(rows) rows[1.5] = rows[1] end,
	["a named row"] = function(rows) rows.extra = rows[1] end,
}

local function native_rows()
	for what, spoil in pairs(SPOILED) do
		helpers.it("refuses " .. what, function()
			with_chords(function(capture, state)
				state.answer.chord_sources = function(_, list)
					local rows = rows_for(list)
					spoil(rows)
					return rows
				end
				assert_refused(capture, request(), BAD_ROWS)
			end)
		end)
	end

	helpers.it("accepts a key without symbol or identity, and symbols from 1 to 32 bits", function()
		with_chords(function(capture, state)
			state.answer.chord_sources = function(_, list)
				local rows = rows_for(list)
				rows[1].keysym, rows[1].identity, rows[1].dead = nil, nil, true
				rows[2].keysym = 4294967295
				return rows
			end
			local view = capture.chord_source_view(capture.chord_sources(request()))
			helpers.assert_eq(view.chords[1], { code = 36, mods = { ctrl = true, alt = false }, caps = false, dead = true })
			helpers.assert_eq(view.chords[2].keysym, 4294967295)
			state.answer.chord_sources = function(_, list)
				local rows = rows_for(list)
				rows[1].keysym = 1
				return rows
			end
			helpers.assert_eq(capture.chord_source_view(capture.chord_sources(request())).chords[1].keysym, 1)
		end)
	end)

	helpers.it("refuses a read that fails or that the source did not survive", function()
		for _, answer in ipairs({ function() return "rows" end, Session.raise("translation failed") }) do
			with_chords(function(capture, state)
				state.answer.chord_sources = answer
				assert_refused(capture, request(), CHANGED)
			end)
		end
		for _, moment in ipairs({ { "chord_sources", 1 }, { "source_group", 2 }, { "chord_source_identity", 2 } }) do
			for _, change in ipairs({ Session.CHANGES["the session"], key_event }) do
				with_chords(function(capture, state, backend)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					assert_refused(capture, request(), CHANGED, moment[1])
				end)
			end
		end
	end)
end

helpers.describe("xkb_capture chords: native rows", native_rows)





-- =========================================
-- =========================================
-- ======= 4/ Opening a receipt ============
-- =========================================
-- =========================================

local function receipts()
	helpers.it("opens only its own receipts", function()
		with_chords(function(capture, state)
			local view, reason = capture.chord_source_view({})
			helpers.assert_nil(view)
			helpers.assert_eq(reason, "physical-source-unowned")
			helpers.assert_eq(capture.chord_source_current({}), false)
			helpers.assert_eq(state.calls, {})
		end)
	end)

	helpers.it("passes on why the modifiers cannot be read", function()
		with_chords(function(capture, state)
			local receipt = capture.chord_sources(request())
			state.locks.base_mods = 1
			local view, reason = capture.chord_source_view(receipt)
			helpers.assert_nil(view)
			helpers.assert_eq(reason, "physical-input-modifiers-unsupported")
		end)
	end)

	helpers.it("refuses a receipt of an earlier session or key event, before or during the read", function()
		for _, change in ipairs({ Session.CHANGES["the session"], key_event }) do
			for _, name in ipairs({ "before", "source_group", "chord_source_identity" }) do
				with_chords(function(capture, state, backend)
					local receipt = capture.chord_sources(request())
					local function apply() change(capture, state, backend) end
					if name == "before" then apply() else Session.during(state, name, 1, apply) end
					state.calls = {}
					local view, reason = capture.chord_source_view(receipt)
					helpers.assert_nil(view, name)
					helpers.assert_eq(reason, CHANGED, name)
					if name == "before" then helpers.assert_eq(state.calls, {}, "a retired receipt reads nothing") end
				end)
			end
		end
	end)

	helpers.it("asks the desktop nothing more once a key moved during the chord read", function()
		with_chords(function(capture, state, backend)
			Session.during(state, "chord_sources", 1, function() key_event(capture, state, backend) state.calls = {} end)
			assert_refused(capture, request(), CHANGED)
			helpers.assert_eq(state.calls, {})
		end)
	end)

	helpers.it("seals a receipt while nothing it saw has changed", function()
		for _, change in ipairs({ Session.CHANGES["the session"], Session.CHANGES["the native map"], key_event,
			function(capture, state) state.generation = 8 capture.source_generation() end }) do
			for _, inside in ipairs({ false, true }) do
				with_chords(function(capture, state, backend)
					local receipt = capture.chord_sources(request())
					helpers.assert_eq(capture.chord_source_current(receipt), true)
					local function apply() change(capture, state, backend) end
					local asked = 0
					if inside then Session.during(state, "seal", 1, apply) else
						apply()
						state.on.seal = function() asked = asked + 1 end
					end
					helpers.assert_eq(capture.chord_source_current(receipt), false)
					helpers.assert_eq(asked, 0, "a lost owner's seal is not asked")
				end)
			end
		end
		with_chords(function(capture, state)
			local receipt = capture.chord_sources(request())
			state.on.seal = Session.raise("the seal is gone")
			helpers.assert_eq(capture.chord_source_current(receipt), false)
		end)
	end)
end

helpers.describe("xkb_capture chords: receipts", receipts)
