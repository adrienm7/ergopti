--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_source_requests.lua

--- ==============================================================================
--- MODULE: XKB Capture Source Request Tests
--- DESCRIPTION:
--- The two readers other modules build on: source_generation(), which numbers the
--- desktop source and seals an observation, and direct_sources(), which reports
--- what physical keys type in the active group.
---
--- FEATURES & RATIONALE:
--- 1. An invalid request is refused by its reason before anything native runs, at
---    both ends of the range the virtual keyboard registers.
--- 2. A source that changes while it answers gives no rows, whichever owner moved.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers

local NO_GROUP = "the capture backend returned no active group"
local NO_PROOF = "the capture backend cannot prove its active group"
local CHANGED = "direct-source-changed"
local INVALID_CODES = "invalid direct source codes"

--- Asserts a nil answer with this reason.
local function assert_refused(expected, what, value, reason)
	helpers.assert_nil(value, what)
	helpers.assert_eq(reason, expected, what)
end





-- =========================================
-- =========================================
-- ======= 1/ The numbered source ==========
-- =========================================
-- =========================================

local OWNERS = {
	["the session"] = Session.CHANGES["the session"],
	["the native map"] = Session.CHANGES["the native map"],
	["the desktop reader"] = Session.CHANGES["the desktop reader"],
	["the backend"] = function(capture) capture._reset_backend() end,
	["the capture's group"] = function(capture, state)
		state.capture_group = 1
		capture.process(99, 1)
	end,
}

local function numbered_source()
	helpers.it("numbers a change of group or of native generation, and nothing else", function()
		Session.with_session(function(capture, state)
			local first = capture.source_generation()
			helpers.assert_eq(capture.source_generation(), first)
			state.group = 1
			helpers.assert_eq(capture.source_generation(), first + 1)
			state.generation = 8
			helpers.assert_eq(capture.source_generation(), first + 2)
			helpers.assert_eq(capture.source_generation(), first + 2)
		end)
	end)

	helpers.it("says why there is no number", function()
		Session.with_backend(function(capture, state, backend)
			assert_refused(NO_PROOF, "no keymap", capture.source_generation())
			capture.load("keymap", "C")
			for _, case in ipairs({
				{ function() return nil, "no display" end, "no display" }, { function() return nil end, NO_GROUP },
				{ function() return "0", 7 end, NO_GROUP }, { function() return -1, 7 end, NO_GROUP },
				{ function() return 0.5, 7 end, NO_GROUP }, { Session.raise("lost"), NO_GROUP },
			}) do
				state.answer.source_group = case[1]
				assert_refused(case[2], case[2], capture.source_generation())
			end
			backend.source_group = nil
			assert_refused(NO_PROOF, "no desktop reader", capture.source_generation())
		end)
	end)

	helpers.it("passes on an answer that has no seal", function()
		Session.with_session(function(capture, state)
			state.answer.source_group = function() return 0, 7, "no function" end
			local generation, reason, current = capture.source_generation()
			helpers.assert_type(generation, "number")
			helpers.assert_nil(reason)
			helpers.assert_eq(current, "no function")
		end)
	end)

	for what, change in pairs(OWNERS) do
		helpers.it("refuses a read during which " .. what .. " changes", function()
			Session.with_session(function(capture, state, backend)
				Session.during(state, "source_group", 1, function() change(capture, state, backend) end)
				assert_refused("native-source-owner-changed", what, capture.source_generation())
			end)
		end)
		helpers.it("ends its seal when " .. what .. " changes, before or inside it", function()
			for _, inside in ipairs({ false, true }) do
				Session.with_session(function(capture, state, backend)
					local _, _, current = capture.source_generation()
					helpers.assert_eq(current(), true)
					local function apply() change(capture, state, backend) end
					local asked = 0
					if inside then Session.during(state, "seal", 1, apply) else
						apply()
						state.on.seal = function() asked = asked + 1 end
					end
					helpers.assert_eq(current(), false)
					helpers.assert_eq(asked, 0, "a lost owner's seal is not asked")
				end)
			end
		end)
	end

	helpers.it("ends its seal when the desktop moves, observed or not", function()
		Session.with_session(function(capture, state)
			local _, _, current = capture.source_generation()
			state.generation = 8
			helpers.assert_eq(current(), false)
			capture.source_generation()
			state.generation = 7
			helpers.assert_eq(current(), false, "a later observation retired it")
			local _, _, raising = capture.source_generation()
			state.on.seal = Session.raise("the seal is gone")
			helpers.assert_eq(raising(), false)
		end)
	end)
end

helpers.describe("xkb_capture requests: the numbered source", numbered_source)





-- =========================================
-- =========================================
-- ======= 2/ Plain key requests ===========
-- =========================================
-- =========================================

local function plain_requests()
	helpers.it("asks for exactly the requested keys in the active group", function()
		Session.with_session(function(capture, state)
			state.group = 1
			local asked
			state.on.direct_sources = function(session, codes, group)
				asked = { session == state.session, { codes[1], codes[2] }, #codes, group }
			end
			local rows = { { code = 1 } }
			state.answer.direct_sources = function() return rows end
			local answered, reason = capture.direct_sources({ 1, 767 })
			helpers.assert_true(rawequal(answered, rows))
			helpers.assert_nil(reason)
			helpers.assert_eq(asked, { true, { 1, 767 }, 2, 1 })
			helpers.assert_true(capture.direct_sources({}) ~= nil, "no key is a valid request")
		end)
	end)

	helpers.it("refuses an invalid request before any native read", function()
		Session.with_backend(function(capture, state)
			assert_refused("XKB capture state is not ready", nil, capture.direct_sources({ 30 }))
			capture.load("keymap", "C")
			state.calls = {}
			assert_refused("direct source codes are required", nil, capture.direct_sources("30"))
			assert_refused("direct source codes are required", nil, capture.direct_sources(setmetatable({ 30 }, {})))
			for _, codes in ipairs({ { 0 }, { 768 }, { 1.5 }, { "30" }, { 30, 30 }, { 30, extra = 40 },
				{ 30, [0] = 40 }, { 30, 31, [1.5] = 40 }, { 30, [9] = 40 } }) do
				assert_refused(INVALID_CODES, helpers.inspect(codes), capture.direct_sources(codes))
			end
			local hole = { 30, 31, 40, 41 }
			hole[2] = nil
			helpers.assert_eq(#hole, 4, "a hole the length does not show")
			assert_refused("direct source codes must be dense", nil, capture.direct_sources(hole))
			helpers.assert_eq(state.calls, {})
		end)
	end)

	helpers.it("answers the native qualification only with a reconstructed group", function()
		Session.with_backend(function(capture)
			assert_refused("no reconstructed native capture group", nil, capture._capture_direct_sources_for_test({ 30 }))
			capture.load("keymap", "C")
			helpers.assert_eq(capture._capture_direct_sources_for_test({ 30 }), {})
		end)
	end)

	helpers.it("passes on the desktop's and the enumeration's own refusals", function()
		Session.with_session(function(capture, state, backend)
			for _, case in ipairs({
				{ function() return nil, "no table" end, "no table" },
				{ function() return "rows" end, "the capture backend returned no direct sources" },
				{ Session.raise("enumeration failed"), "enumeration failed" },
			}) do
				state.answer.direct_sources = case[1]
				assert_refused(case[2], nil, capture.direct_sources({ 30 }))
			end
			state.answer.source_group = function() return nil, "no display" end
			assert_refused("no display", nil, capture.direct_sources({ 30 }))
			backend.direct_sources = nil
			assert_refused("the capture backend cannot prove direct sources", nil, capture.direct_sources({ 30 }))
		end)
	end)
end

helpers.describe("xkb_capture requests: plain keys", plain_requests)

local READ_CHANGES = {
	["the session"] = Session.CHANGES["the session"],
	["the native map"] = Session.CHANGES["the native map"],
	["the desktop reader"] = Session.CHANGES["the desktop reader"],
	["the enumerator"] = Session.replace_function("direct_sources"),
	["the group count"] = function(_, state) state.session.groups = 3 end,
}

-- What a native callback may do to the codes it was handed.
local TAMPERING = {
	["another key"] = function(codes) codes[1] = 31 end,
	["a key more"] = function(codes) codes[3] = 32 end,
	["a key less"] = function(codes) codes[2] = nil end,
	["a metatable"] = function(codes) setmetatable(codes, {}) end,
}

local function unsteady_requests()
	for what, change in pairs(READ_CHANGES) do
		helpers.it("gives no rows when " .. what .. " changes at any moment", function()
			for _, moment in ipairs({ { "source_group", 1, 0 }, { "direct_sources", 1, 1 }, { "source_group", 2, 1 } }) do
				Session.with_session(function(capture, state, backend)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					assert_refused(CHANGED, moment[1] .. moment[2], capture.direct_sources({ 30 }))
					helpers.assert_eq(Session.count(state, "direct_sources"), moment[3])
				end)
			end
		end)
	end

	helpers.it("gives no rows of a desktop that moved", function()
		for _, field in ipairs({ "group", "generation" }) do
			Session.with_session(function(capture, state)
				Session.during(state, "direct_sources", 1, function() state[field] = state[field] + 1 end)
				assert_refused(CHANGED, field, capture.direct_sources({ 30 }))
			end)
		end
	end)

	for what, tamper in pairs(TAMPERING) do
		helpers.it("gives no rows for a request that became " .. what, function()
			for _, later in ipairs({ false, true }) do
				Session.with_session(function(capture, state)
					state.on.direct_sources = function(_, codes)
						if not later then tamper(codes) return end
						state.on.source_group = function() tamper(codes) end
					end
					local requested = { 30, 40 }
					assert_refused("direct-source-invalid-response", what, capture.direct_sources(requested))
					helpers.assert_eq(Session.count(state, "source_group"), later and 2 or 1)
					helpers.assert_eq(requested, { 30, 40 }, "the caller's list is its own")
				end)
			end
		end)
	end
end

helpers.describe("xkb_capture requests: unsteady sources", unsteady_requests)
