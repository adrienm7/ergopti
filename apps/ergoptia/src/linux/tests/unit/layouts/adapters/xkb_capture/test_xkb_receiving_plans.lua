--- tests/unit/layouts/adapters/xkb_capture/test_xkb_receiving_plans.lua

--- ==============================================================================
--- MODULE: XKB Receiving Number Row Plan Tests
--- DESCRIPTION:
--- Who may plan a number-row key on the keyboard the driver types with, and when a
--- plan stops matching what that keyboard would do.
---
--- FEATURES & RATIONALE:
--- 1. The receiving device has its own keymap and modifiers. Each field it reports
---    is changed alone: a plan that ignored one would type another character.
--- 2. The device is retired exactly once, whoever ends the session.
--- ==============================================================================

-- LuaJIT alone has ffi, which this file needs to reach libxkbcommon.
if not pcall(require, "ffi") then return true end

package.loaded["tests.support.layouts.adapters.xkb_receiving_fixture"] = nil
local Receiving = require("tests.support.layouts.adapters.xkb_receiving_fixture")
local Native, helpers, codes = Receiving.Native, Receiving.helpers, Receiving.codes

local NumberRow = require("layouts.engine.layout.number_row_native")

--- Runs body with one function of a table replaced by an equivalent one.
local function with_replaced(owner, name, body)
	local original = owner[name]
	owner[name] = function(...) return original(...) end
	local called, failure = pcall(body)
	owner[name] = original
	if not called then error(failure, 0) end
end





-- =========================================
-- =========================================
-- ======= 1/ Owning the device ============
-- =========================================
-- =========================================

local function refused_owners()
	helpers.it("needs a keymap loaded by the native backend", function()
		Receiving.with_device(function(capture, state)
			capture.clear()
			helpers.assert_nil(capture.capture_receiving_rows("writer"))
			capture._reset_backend()
			helpers.assert_nil(capture.capture_receiving_rows("writer"))
			capture._set_backend({ desktop_proof = true, create = function() return {} end,
				number_row_levels = function() end, source_group = function() end })
			helpers.assert_eq(capture.load("keymap", "C"), true)
			helpers.assert_nil(capture.capture_receiving_rows("writer"), "a backend that only claims a desktop")
			helpers.assert_nil(state.writer, "the device was never asked for")
		end)
	end)

	helpers.it("needs a probe that can find the device", function()
		for _, name in ipairs({ "capture_receiving_source", "receiving_source_ports" }) do
			Receiving.with_device(function(capture, state)
				state.probe[name] = nil
				helpers.assert_nil(capture.capture_receiving_rows("writer"), name)
			end)
		end
		for _, answer in ipairs({ function() return nil end, function() return {} end,
			function() error("no device", 0) end }) do
			Receiving.with_device(function(capture, state)
				state.probe.capture_receiving_source = answer
				helpers.assert_nil(capture.capture_receiving_rows("writer"))
				helpers.assert_eq(state.retired, 0, "nothing was acquired")
			end)
		end
	end)

	helpers.it("refuses a replaced constructor and an unknown token", function()
		Receiving.with_device(function(capture)
			local original = capture.capture_receiving_rows
			capture.capture_receiving_rows = function(...) return original(...) end
			helpers.assert_nil(original("writer"))
			helpers.assert_nil(capture.receiving_row_ports({}))
		end)
	end)

	helpers.it("retires a device whose session ended while it was being found", function()
		Receiving.with_device(function(capture, state)
			state.on_capture = function() helpers.assert_eq(capture.reset_state(), true) end
			helpers.assert_nil(capture.capture_receiving_rows("writer"))
			helpers.assert_eq(state.retired, 1)
		end)
	end)
end

helpers.describe("xkb_capture receiving: refused owners", refused_owners)

-- Everything that ends the session a device was captured for.
local ENDINGS = {
	["a reset"] = function(capture) capture.reset_state() end,
	["a new keymap"] = function(capture) capture.load(Native.keymap(), "en_US.UTF-8") end,
	["a clear"] = function(capture) capture.clear() end,
	["another backend"] = function(capture) capture._set_backend({}) end,
}

local function owned_device()
	helpers.it("hands the device's own ports to the row owner", function()
		Receiving.with_ports(function(ports, state)
			helpers.assert_eq(state.writer, "writer")
			helpers.assert_eq(ports.drive(), "driven")
			helpers.assert_eq(ports.input_allowed("/dev/input/event3"), true)
			helpers.assert_eq(ports.input_allowed("/dev/input/event4"), false)
			helpers.assert_eq({ ports.current(), ports.capture_current() }, { true, true })
			state.target_current = false
			helpers.assert_eq({ ports.current(), ports.capture_current() }, { false, true },
				"the device ended, not the capture")
		end)
	end)

	for what, ending in pairs(ENDINGS) do
		helpers.it("retires the device once after " .. what, function()
			Receiving.with_ports(function(ports, state, capture)
				ending(capture)
				helpers.assert_eq(state.retired, 1)
				helpers.assert_eq({ ports.current(), ports.capture_current() }, { false, false })
				helpers.assert_nil(ports.prepare(codes(), "digits", 1, false))
				if capture.is_ready() then capture.reset_state() end
				helpers.assert_eq(state.retired, 1, "a later session does not own it")
			end)
		end)
	end

	helpers.it("reports whether closing released the device", function()
		for _, answer in ipairs({ true, false }) do
			Receiving.with_ports(function(ports, state)
				state.retire_answer = answer
				helpers.assert_eq(ports.close(), answer)
				helpers.assert_eq(ports.current(), false)
			end)
		end
	end)

	helpers.it("ends when its probe, its constructor or the capture's group changes", function()
		for _, change in ipairs({
			function() package.loaded[Native.PROBE] = {} end,
			function(state) state.probe.capture_receiving_source = function() end end,
			function(state) state.probe.receiving_source_ports = function() end end,
			function(_, capture) capture.capture_receiving_rows = function() end end,
			function(_, capture) capture.select_group(1) capture.process(42, 0) end,
		}) do
			Receiving.with_ports(function(ports, state, capture)
				change(state, capture)
				helpers.assert_eq({ ports.current(), ports.capture_current() }, { false, false })
			end)
		end
	end)
end

helpers.describe("xkb_capture receiving: the owned device", owned_device)





-- =========================================
-- =========================================
-- ======= 2/ Preparing a plan =============
-- =========================================
-- =========================================

-- mode, position, physical Shift, CapsLock, then the key that types it.
local PLANS = {
	{ "digits", 1, false, false, 2, false, "1", 0x31 },
	{ "digits", 1, true, false, 2, true, "!", 0x21 },
	{ "symbols", 1, false, false, 2, true, "!", 0x21 },
	{ "symbols", 1, true, false, 2, false, "1", 0x31 },
	{ "digits", 3, false, true, 4, true, "3", 0x33 },
	{ "digits", 10, false, false, 11, false, "0", 0x30 },
	{ "symbols", 6, false, false, 7, true, "", 0xfe52, true },
}

local function preparing()
	helpers.it("plans the key that types each digit or symbol on the device", function()
		Receiving.with_ports(function(ports, state)
			for _, plan in ipairs(PLANS) do
				state.scope.caps = plan[4]
				state.scope.depressed = plan[3] and state.scope.shift_mask or 0
				local token = assert(ports.prepare(codes(), plan[1], plan[2], plan[3]))
				helpers.assert_eq(ports.desired(token), { code = plan[5], shift = plan[6], physical_shift = plan[3] })
				helpers.assert_eq(ports.observe(token, plan[3]), { code = plan[5], shift = plan[6], text = plan[7],
					native_action = { keysym = plan[8], dead = plan[9] == true } })
			end
			helpers.assert_contains(state.inspected[1], "xkb_symbols")
			helpers.assert_eq(state.inspected[2], 2)
		end)
	end)

	helpers.it("plans nothing for a request the row cannot serve", function()
		Receiving.with_ports(function(ports)
			local nine = codes()
			nine[10] = nil
			for _, case in ipairs({ { codes(), "digits", 0 }, { codes(), "digits", 11 }, { codes(), "native", 1 },
				{ nine, "digits", 1 } }) do
				helpers.assert_nil(ports.prepare(case[1], case[2], case[3], false))
			end
			helpers.assert_nil(ports.prepare(codes(), "digits", 1, "no"))
			helpers.assert_true(ports.prepare(codes(), "digits", 1, false) ~= nil, "a refusal does not block the next plan")
		end)
	end)

	helpers.it("plans nothing while another modifier is held or latched", function()
		Receiving.with_ports(function(ports, state)
			for _, held in ipairs({ { "depressed", 4 }, { "depressed", 5 }, { "latched", 1 } }) do
				state.scope[held[1]] = held[2]
				helpers.assert_nil(ports.prepare(codes(), "digits", 1, false), held[1])
				state.scope[held[1]] = 0
			end
			helpers.assert_true(ports.prepare(codes(), "digits", 1, false) ~= nil)
		end)
	end)

	helpers.it("plans nothing on a device that is lost while it is read", function()
		Receiving.with_ports(function(ports, state)
			for _, moment in ipairs({ 1, 2 }) do
				state.scope_lost_at = moment
				helpers.assert_nil(ports.prepare(codes(), "digits", 1, false), "scope lost at " .. moment)
			end
			state.scope_lost_at = nil
			state.on_inspect = function() error("the device is gone", 0) end
			helpers.assert_nil(ports.prepare(codes(), "digits", 1, false))
			state.on_inspect = function() state.target_current = false end
			helpers.assert_nil(ports.prepare(codes(), "digits", 1, false))
			helpers.assert_nil(ports.prepare(codes(), "digits", 1, false), "and none afterwards")
			state.inspected = nil
			helpers.assert_nil(ports.prepare(codes(), "digits", 1, false))
			helpers.assert_nil(state.inspected, "a lost device is not read again")
			state.on_inspect, state.target_current = nil, true
			helpers.assert_true(ports.prepare(codes(), "digits", 1, false) ~= nil)
		end)
	end)
end

helpers.describe("xkb_capture receiving: preparing", preparing)

local function guarded_plans()
	helpers.it("refuses a plan made inside another one", function()
		Receiving.with_ports(function(ports, state)
			local nested = "not asked"
			state.on_inspect = function()
				state.on_inspect = nil
				nested = ports.prepare(codes(), "digits", 2, false)
			end
			helpers.assert_true(ports.prepare(codes(), "digits", 1, false) ~= nil)
			helpers.assert_nil(nested)
		end)
	end)

	helpers.it("ends when the row rules are replaced", function()
		for _, name in ipairs({ "levels", "select" }) do
			Receiving.with_ports(function(ports)
				with_replaced(NumberRow, name, function()
					helpers.assert_eq(ports.current(), false, name)
					helpers.assert_nil(ports.prepare(codes(), "digits", 1, false))
				end)
				helpers.assert_eq(ports.current(), true)
			end)
		end
	end)
end

helpers.describe("xkb_capture receiving: guarded plans", guarded_plans)





-- =========================================
-- =========================================
-- ======= 3/ Observing a plan =============
-- =========================================
-- =========================================

local function observing()
	helpers.it("needs the device to report what it reported", function()
		for _, change in ipairs({ { "caps", true }, { "group", 1 }, { "locked", 16 }, { "shift_mask", 2 },
			{ "device", 8 }, { "attachment", 4 }, { "raw_map", "other" }, { "latched", 1 }, { "depressed", 1 } }) do
			Receiving.with_ports(function(ports, state)
				local plan = ports.prepare(codes(), "digits", 1, false)
				local before = state.scope[change[1]]
				state.scope[change[1]] = change[2]
				helpers.assert_nil(ports.observe(plan, false), change[1])
				state.scope[change[1]] = before
				helpers.assert_true(ports.observe(plan, false) ~= nil, "an observation revokes nothing")
			end)
		end
	end)

	helpers.it("needs Shift on the device to be what the caller says", function()
		Receiving.with_ports(function(ports, state)
			local plan = ports.prepare(codes(), "digits", 1, false)
			helpers.assert_nil(ports.observe(plan, true))
			state.scope.depressed = state.scope.shift_mask
			helpers.assert_true(ports.observe(plan, true) ~= nil)
			helpers.assert_nil(ports.observe(plan, false))
			helpers.assert_nil(ports.observe(plan, 1))
			helpers.assert_nil(ports.observe(plan, nil))
		end)
	end)

	helpers.it("needs the same key to type the same symbol", function()
		for _, symbols in ipairs({ "[2, exclam]", "[exclam, 1]" }) do
			Receiving.with_ports(function(ports, state)
				local plan = ports.prepare(codes(), "digits", 1, false)
				local original = state.scope.keymap
				local changed = Native.keymap({ extra = " replace key <AE01> {" .. symbols .. "};" })
				Native.with_compiled(changed, function(keymap)
					state.scope.keymap = keymap
					helpers.assert_nil(ports.observe(plan, false), symbols)
					state.scope.keymap = original
				end)
				helpers.assert_true(ports.observe(plan, false) ~= nil)
			end)
		end
	end)
end

helpers.describe("xkb_capture receiving: observing", observing)

local function kept_plans()
	helpers.it("hands out copies and keeps its own request", function()
		Receiving.with_ports(function(ports)
			local requested = codes()
			local plan = ports.prepare(requested, "digits", 1, false)
			requested[1] = 30
			local action = ports.observe(plan, false)
			action.code, action.native_action.keysym = 30, 0
			ports.desired(plan).code = 30
			helpers.assert_eq(ports.desired(plan).code, 2)
			helpers.assert_eq(ports.observe(plan, false).native_action.keysym, 0x31)
		end)
	end)

	helpers.it("forgets a retired plan and knows no other", function()
		Receiving.with_ports(function(ports)
			local plan = ports.prepare(codes(), "digits", 1, false)
			local other = ports.prepare(codes(), "digits", 2, false)
			helpers.assert_eq(ports.retire(plan), true)
			helpers.assert_nil(ports.desired(plan))
			helpers.assert_nil(ports.observe(plan, false))
			helpers.assert_eq(ports.desired(other).code, 3)
			helpers.assert_eq(ports.retire({}), false)
			helpers.assert_nil(ports.desired({}))
			helpers.assert_nil(ports.observe({}, false))
		end)
	end)

	helpers.it("answers nothing for a device that fails or a question inside another", function()
		Receiving.with_ports(function(ports, state)
			local plan = ports.prepare(codes(), "digits", 1, false)
			state.on_inspect = function() error("the device is gone", 0) end
			helpers.assert_nil(ports.observe(plan, false))
			local nested = "not asked"
			state.on_inspect = function()
				state.on_inspect = nil
				nested = ports.observe(plan, false)
			end
			helpers.assert_true(ports.observe(plan, false) ~= nil)
			helpers.assert_nil(nested)
			state.target_current = false
			helpers.assert_nil(ports.observe(plan, false))
			helpers.assert_nil(ports.desired(plan))
		end)
	end)
end

helpers.describe("xkb_capture receiving: kept plans", kept_plans)
