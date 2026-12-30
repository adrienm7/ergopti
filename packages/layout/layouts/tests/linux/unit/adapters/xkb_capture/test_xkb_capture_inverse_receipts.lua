--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_inverse_receipts.lua

--- ==============================================================================
--- MODULE: XKB Capture Injection Receipt Tests
--- DESCRIPTION:
--- How long a published injection table may be typed with, and how a retired one is
--- replaced: after a state reset (inverse_republish) or after the desktop changed
--- layout (inverse_retarget).
---
--- FEATURES & RATIONALE:
--- 1. A receipt refused once is refused for good: a source put back is not the
---    source that was read.
--- 2. A replacement is minted only from the exact owners of the retired receipt,
---    and only while the desktop holds still for the whole exchange.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers

local PROVENANCE = "inverse-reset-provenance-refused"
local MOVED = "inverse-reset-source-changed"
local RENEWAL = "inverse-group-renewal-refused"

--- Runs body(capture, state, backend, receipt) over a desktop-bound receipt.
local function with_receipt(body, require_source)
	Session.with_session(function(capture, state, backend)
		local built, reason, receipt = capture.inverse_table(require_source ~= false)
		helpers.assert_true(built ~= nil, reason)
		state.calls = {}
		body(capture, state, backend, receipt)
	end)
end

--- Asserts that a replacement was refused, for this reason.
local function assert_refused(expected, what, built, reason, receipt)
	helpers.assert_nil(built, what)
	helpers.assert_eq(reason, expected, what)
	helpers.assert_nil(receipt, what)
end





-- =========================================
-- =========================================
-- ======= 1/ Currency of a receipt ========
-- =========================================
-- =========================================

-- Desktop changes that end a receipt without touching the capture's owners.
local DESKTOP_MOVES = {
	["another generation"] = function(state) state.generation = 8 end,
	["another group"] = function(state) state.group, state.capture_group = 1, 0 end,
	["a seal that fails"] = function(state) state.on.seal = Session.raise("the seal is gone") end,
}

local function currency()
	for what, change in pairs(Session.CHANGES) do
		helpers.it("ends for good when " .. what .. " changes", function()
			for _, cached in ipairs({ false, true }) do
				with_receipt(function(capture, state, backend, receipt)
					helpers.assert_eq(capture.inverse_current(receipt, cached), true)
					local before = {}
					for name, call in pairs(backend) do before[name] = call end
					change(capture, state, backend)
					helpers.assert_eq(capture.inverse_current(receipt, cached), false)
					for name, call in pairs(before) do backend[name] = call end
					state.session.identity = state.identity
					helpers.assert_eq(capture.inverse_current(receipt, cached), false, "putting it back revives nothing")
					helpers.assert_eq(capture.inverse_receipt_watched(receipt), false)
				end)
			end
		end)

		helpers.it("ends when " .. what .. " changes inside its own check", function()
			for _, moment in ipairs({ { "source_group", 1 }, { "capture_group", 1 }, { "seal", 1 } }) do
				with_receipt(function(capture, state, backend, receipt)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					helpers.assert_eq(capture.inverse_current(receipt), false, moment[1])
				end)
			end
			with_receipt(function(capture, state, backend, receipt)
				Session.during(state, "seal", 1, function() change(capture, state, backend) end)
				helpers.assert_eq(capture.inverse_current(receipt, true), false, "cached")
			end)
		end)
	end
end

helpers.describe("xkb_capture receipts: currency", currency)

local function desktop_currency()
	for what, move in pairs(DESKTOP_MOVES) do
		helpers.it("ends when the desktop shows " .. what, function()
			for _, cached in ipairs({ false, true }) do
				with_receipt(function(capture, state, _, receipt)
					move(state)
					helpers.assert_eq(capture.inverse_current(receipt, cached), false)
					state.group, state.generation, state.capture_group, state.on = 0, 7, nil, {}
					helpers.assert_eq(capture.inverse_current(receipt, cached), false, "for good")
				end)
			end
		end)
	end

	helpers.it("ends when the desktop answers without a seal or not at all", function()
		for _, answer in ipairs({ function() return 0, 7 end, function() return nil, "no display" end }) do
			with_receipt(function(capture, state, _, receipt)
				state.answer.source_group = answer
				helpers.assert_eq(capture.inverse_current(receipt), false)
			end)
		end
	end)

	helpers.it("reads nothing for a receipt whose state was reset", function()
		with_receipt(function(capture, state, _, receipt)
			capture.reset_state()
			state.calls = {}
			helpers.assert_eq(capture.inverse_current(receipt), false)
			helpers.assert_eq(state.calls, {}, "the desktop's next answer is its successor's")
		end)
	end)

	helpers.it("ends when the capture itself moved to another group", function()
		with_receipt(function(capture, state, _, receipt)
			state.capture_group = 1
			helpers.assert_eq(capture.inverse_current(receipt), false)
		end)
	end)

	for what, change in pairs(Session.CHANGES) do
		if what ~= "the desktop reader" then
			helpers.it("ends a receipt without a desktop when " .. what .. " changes", function()
				for _, cached in ipairs({ false, true }) do
					with_receipt(function(capture, state, backend, receipt)
						change(capture, state, backend)
						helpers.assert_eq(capture.inverse_current(receipt, cached), false)
					end, false)
				end
			end)
		end
	end

	helpers.it("survives a new desktop reader when no desktop was asked", function()
		with_receipt(function(capture, state, backend, receipt)
			Session.CHANGES["the desktop reader"](capture, state, backend)
			state.generation = 8
			capture.source_generation()
			helpers.assert_eq(capture.inverse_current(receipt), true)
			helpers.assert_eq(capture.inverse_current(receipt, true), true)
		end, false)
	end)

	helpers.it("seals the latest observation, without a new read", function()
		with_receipt(function(capture, state, _, receipt)
			local holds = true
			state.answer.source_group = function() return 0, 7, function() return holds end end
			helpers.assert_eq(capture.inverse_current(receipt), true)
			state.calls, holds = {}, false
			helpers.assert_eq(capture.inverse_current(receipt, true), false)
			helpers.assert_eq(state.calls, {})
		end)
	end)
end

helpers.describe("xkb_capture receipts: currency on a desktop", desktop_currency)





-- =========================================
-- =========================================
-- ======= 2/ After a state reset ==========
-- =========================================
-- =========================================

local function republishing()
	helpers.it("replaces the receipt of the state that was reset", function()
		for _, desktop in ipairs({ true, false }) do
			with_receipt(function(capture, state, _, previous)
				capture.reset_state()
				state.rows = { b = { keycode = 48, level = 1, mods = {} } }
				local built, reason, receipt = capture.inverse_republish(previous, desktop)
				helpers.assert_eq(built, { b = { keycode = 48, level = 1, mods = {} } })
				helpers.assert_nil(reason)
				helpers.assert_eq(capture.inverse_current(receipt), true)
				helpers.assert_eq(capture.inverse_receipt_watched(receipt), desktop)
				helpers.assert_eq(capture.inverse_current(previous), false)
			end, desktop)
		end
	end)

	helpers.it("refuses to change what the receipt was bound to", function()
		for _, desktop in ipairs({ true, false }) do
			with_receipt(function(capture, state, _, previous)
				capture.reset_state()
				state.calls = {}
				assert_refused(PROVENANCE, nil, capture.inverse_republish(previous, not desktop))
				helpers.assert_eq(state.calls, {})
			end, desktop)
		end
	end)

	helpers.it("refuses owners that are not those of the receipt", function()
		local swap = function(name)
			return function(_, _, backend)
				local original = backend[name]
				backend[name] = function(...) return original(...) end
			end
		end
		for what, change in pairs({
			["no reset"] = false,
			["a new keymap"] = Session.CHANGES["the session"],
			["the same keymap after a clear"] = function(capture)
				capture.clear()
				capture.load("keymap", "C")
			end,
			["a cleared capture"] = function(capture) capture.clear() end,
			["another constructor"] = swap("create"), ["another release"] = swap("destroy"),
			["another enumerator"] = swap("inverse"), ["another capture reader"] = swap("capture_group"),
			["another desktop reader"] = swap("source_group"),
			["another table"] = function(capture) swap("inverse_table")(nil, nil, capture) end,
			["another check"] = function(capture) swap("inverse_current")(nil, nil, capture) end,
		}) do
			with_receipt(function(capture, state, backend, previous)
				if change then
					capture.reset_state()
					change(capture, state, backend)
				end
				assert_refused(PROVENANCE, what, capture.inverse_republish(previous, true))
			end)
		end
	end)
end

helpers.describe("xkb_capture receipts: after a reset", republishing)

local function interrupted_reset()
	-- The constructor of a reset runs before the reset publishes its state: what
	-- ends the capture there ends the receipts taken there too.
	helpers.it("refuses a receipt taken and ended inside a reset", function()
		for what, retire in pairs({ cleared = function(capture) capture.clear() end,
			["given its backend again"] = function(capture, backend) capture._set_backend(backend) end }) do
			Session.with_session(function(capture, state, backend)
				local depth, receipt = 0, nil
				state.on.create = function()
					depth = depth + 1
					if depth == 2 then capture.clear() end
					if depth ~= 1 then return end
					helpers.assert_eq(capture.reset_state(), true)
					receipt = select(3, capture.inverse_table(false))
					retire(capture, backend)
				end
				helpers.assert_eq(capture.reset_state(), true)
				helpers.assert_true(receipt ~= nil, what)
				assert_refused(PROVENANCE, what, capture.inverse_republish(receipt, false))
			end)
		end
	end)
end

helpers.describe("xkb_capture receipts: an interrupted reset", interrupted_reset)

local function unsteady_reset()
	helpers.it("retires the old receipt even when the new table is refused", function()
		with_receipt(function(capture, state, _, previous)
			capture.reset_state()
			state.answer.inverse = Session.raise("enumeration failed")
			assert_refused("enumeration failed", nil, capture.inverse_republish(previous, true))
			helpers.assert_eq(capture.inverse_receipt_watched(previous), false)
		end)
	end)

	helpers.it("refuses a desktop that is not where the receipt left it", function()
		for _, move in ipairs({ DESKTOP_MOVES["another generation"],
			function(state) state.group = 1 end }) do
			with_receipt(function(capture, state, _, previous)
				capture.reset_state()
				move(state)
				assert_refused(MOVED, nil, capture.inverse_republish(previous, true))
			end)
		end
	end)

	helpers.it("refuses a source that changes during its last check", function()
		for what, change in pairs(Session.CHANGES) do
			with_receipt(function(capture, state, backend, previous)
				capture.reset_state()
				Session.during(state, "source_group", 3, function() change(capture, state, backend) end)
				assert_refused(MOVED, what, capture.inverse_republish(previous, true))
			end)
		end
	end)
end

helpers.describe("xkb_capture receipts: an unsteady reset", unsteady_reset)





-- =========================================
-- =========================================
-- ======= 3/ After a layout change ========
-- =========================================
-- =========================================

--- Runs body over a receipt the desktop's move has already retired.
local function with_retired(body, generation, group)
	with_receipt(function(capture, state, backend, previous)
		state.generation, state.group = generation or 8, group or 1
		helpers.assert_eq(capture.inverse_current(previous), false)
		state.calls = {}
		body(capture, state, backend, previous)
	end)
end

local function replaced(name)
	return function(_, _, target)
		local original = target[name]
		target[name] = function(...) return original(...) end
	end
end

local FOREIGN_OWNERS = {
	["a rebuilt state"] = function(capture) capture.reset_state() end,
	["a new keymap"] = Session.CHANGES["the session"],
	["another native map"] = Session.CHANGES["the native map"],
	["a session with a metatable"] = function(_, state) setmetatable(state.session, {}) end,
	["a backend with a metatable"] = function(_, _, backend) setmetatable(backend, {}) end,
	["another constructor"] = replaced("create"),
	["another release"] = replaced("destroy"),
	["another capture reader"] = replaced("capture_group"),
	["another enumerator"] = replaced("inverse"),
	["another desktop reader"] = replaced("source_group"),
	["another table"] = function(capture) replaced("inverse_table")(nil, nil, capture) end,
	["another check"] = function(capture) replaced("inverse_current")(nil, nil, capture) end,
	["another module"] = function() package.loaded["layouts.adapters.xkb_capture"] = {} end,
}

local function retargeting()
	helpers.it("mints a receipt for the group or generation now shown", function()
		for _, now in ipairs({ { 8, 1 }, { 8, 0 }, { 7, 1 } }) do
			with_retired(function(capture, state, _, previous)
				state.rows = { b = { keycode = 48, level = 1, mods = {} } }
				local built, reason, receipt = capture.inverse_retarget(previous)
				helpers.assert_eq(built, { b = { keycode = 48, level = 1, mods = {} } })
				helpers.assert_nil(reason)
				helpers.assert_eq(Session.count(state, "source_group"), 3, "the last seal reads nothing more")
				helpers.assert_eq({ capture.inverse_receipt_group(receipt) }, { now[2] + 1 })
				helpers.assert_eq(capture.inverse_current(receipt), true)
				helpers.assert_eq(capture.inverse_current(previous), false)
			end, now[1], now[2])
		end
	end)

	helpers.it("refuses a receipt that is live, foreign or bound to no desktop", function()
		with_receipt(function(capture, state, _, live)
			assert_refused(RENEWAL, "live", capture.inverse_retarget(live))
			assert_refused(RENEWAL, "foreign", capture.inverse_retarget({}))
			helpers.assert_eq(state.calls, {})
		end)
		with_receipt(function(capture, state, _, previous)
			state.capture_group = 1
			helpers.assert_eq(capture.inverse_current(previous), false)
			assert_refused(RENEWAL, "no desktop", capture.inverse_retarget(previous))
		end, false)
	end)

	for what, change in pairs(FOREIGN_OWNERS) do
		helpers.it("refuses " .. what .. ", before or during the exchange", function()
			with_retired(function(capture, state, backend, previous)
				change(capture, state, backend)
				state.calls = {}
				assert_refused(RENEWAL, "before", capture.inverse_retarget(previous))
				helpers.assert_eq(state.calls, {}, "nothing is read for a foreign owner")
			end)
			for _, moment in ipairs({ { "source_group", 1 }, { "inverse", 1 }, { "source_group", 3 }, { "seal", 2 } }) do
				with_retired(function(capture, state, backend, previous)
					Session.during(state, moment[1], moment[2], function() change(capture, state, backend) end)
					assert_refused(RENEWAL, moment[1] .. moment[2], capture.inverse_retarget(previous))
					if moment[1] .. moment[2] == "source_group1" then
						helpers.assert_eq(Session.count(state, "inverse"), 0, "a lost owner is not enumerated")
					end
				end)
			end
		end)
	end

	helpers.it("refuses when the exchange itself was replaced", function()
		with_retired(function(capture, _, _, previous)
			local retarget = capture.inverse_retarget
			capture.inverse_retarget = function(...) return retarget(...) end
			assert_refused(RENEWAL, nil, retarget(previous))
		end)
	end)
end

helpers.describe("xkb_capture receipts: after a layout change", retargeting)

local function unsteady_desktop()
	helpers.it("refuses a desktop that moves at any later observation", function()
		for _, name in ipairs({ "source_group", "seal" }) do
			local total = 0
			with_retired(function(capture, state, _, previous)
				state.on[name] = function() total = total + 1 end
				helpers.assert_true(capture.inverse_retarget(previous) ~= nil)
			end)
			helpers.assert_true(total >= 2, name .. " is observed again before publication")
			for nth = name == "seal" and 1 or 2, total do
				with_retired(function(capture, state, _, previous)
					Session.during(state, name, nth, function() state.generation = 9 end)
					assert_refused(RENEWAL, name .. nth, capture.inverse_retarget(previous))
				end)
			end
		end
	end)

	helpers.it("refuses incomplete evidence and can try again", function()
		for _, answer in ipairs({ function() return nil, "no display" end, function() return 1, 8 end }) do
			with_retired(function(capture, state, _, previous)
				state.answer.source_group = answer
				assert_refused(RENEWAL, nil, capture.inverse_retarget(previous))
				state.answer = {}
				helpers.assert_true(capture.inverse_retarget(previous) ~= nil)
			end)
		end
	end)

	helpers.it("refuses a second exchange inside the first, then ends the first", function()
		with_retired(function(capture, state, _, previous)
			local nested = "not asked"
			Session.during(state, "inverse", 1, function() nested = { capture.inverse_retarget(previous) } end)
			helpers.assert_true(capture.inverse_retarget(previous) ~= nil)
			helpers.assert_eq(nested, { nil, RENEWAL })
			state.on, state.answer.inverse = {}, Session.raise("enumeration failed")
			assert_refused(RENEWAL, nil, capture.inverse_retarget(previous))
			state.answer = {}
			helpers.assert_true(capture.inverse_retarget(previous) ~= nil, "a failed exchange does not block the next")
		end)
	end)
end

helpers.describe("xkb_capture receipts: an unsteady desktop", unsteady_desktop)
