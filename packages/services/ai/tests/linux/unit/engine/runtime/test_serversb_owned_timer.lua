--- tests/unit/ai/engine/runtime/test_serversb_owned_timer.lua

--- ==============================================================================
--- MODULE: Native Bootstrap Timer Edge Tests
--- DESCRIPTION:
--- Drives construction refusals, clock and delay bounds, and every close receipt
--- of the owned one-shot timer through a scripted native table.
--- ==============================================================================

local helpers = require("tests.helpers")

local Timer = helpers.load_module("ai.engine.local_servers.owned_timer")
package.loaded["ai.engine.local_servers.owned_timer"] = nil

local MAX_INTEGER = 9007199254740991

--- A scripted native table and arm port.
--- @return table world
local function world()
	local w = { handle = {}, created = 0, closes = 0, stops = 0, fired = 0, now = 123999999 }
	local native = {}
	function native.new_timer() w.created = w.created + 1; return w.handle end
	function native.timer_stop() w.stops = w.stops + 1; return 0 end
	function native.is_closing()
		if w.closing_raises then error("handle check refused") end
		return w.closing == true
	end
	function native.close(_, done)
		w.closes = w.closes + 1
		w.done = done
		if w.close_error then return nil, w.close_error end
		if w.close_raises then error("close refused") end
		return nil
	end
	function native.hrtime() return w.now end
	local arm = {}
	function arm.start(_, _, delay, _, callback)
		w.delay, w.fire = delay, callback
		if w.start_raises then error("arm refused") end
		return w.accepted, w.start_error
	end
	w.accepted, w.native, w.arm = 0, native, arm
	function w:after(delay, callback)
		return Timer.new(native, arm).after(delay, callback or function() w.fired = w.fired + 1 end)
	end
	return w
end

helpers.describe("Owned timer: construction", function()
	for _, name in ipairs({ "new_timer", "timer_stop", "close", "is_closing", "hrtime" }) do
		helpers.it("serversb-timer: a native table without " .. name .. " is refused by name", function()
			local w = world()
			w.native[name] = nil
			local ok, reason = pcall(Timer.new, w.native, w.arm)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(reason), "native timer method missing: " .. name)
		end)
	end

	helpers.it("serversb-timer: a missing native table, arm port or arm start is refused", function()
		local w = world()
		for _, case in ipairs({ { nil, w.arm }, { w.native, nil }, { w.native, {} } }) do
			local ok, reason = pcall(Timer.new, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(reason), "native timer unavailable")
		end
	end)
end)

helpers.describe("Owned timer: clock", function()
	helpers.it("serversb-timer: truncates nanoseconds to whole milliseconds, zero included", function()
		local w = world()
		local port = Timer.new(w.native, w.arm)
		helpers.assert_eq(port.now_ms(), 123)
		w.now = 0
		helpers.assert_eq(port.now_ms(), 0)
		w.now = MAX_INTEGER * 1000000
		helpers.assert_eq(port.now_ms(), math.floor(w.now / 1000000))
	end)

	for _, case in ipairs({ { "a string", "1000000" }, { "a negative instant", -1 },
		{ "infinity", math.huge }, { "nothing", nil } }) do
		helpers.it("serversb-timer: refuses " .. case[1] .. " as an instant", function()
			local w = world()
			local port = Timer.new(w.native, w.arm)
			w.now = case[2]
			local ok, reason = pcall(port.now_ms)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(reason), "native clock unavailable")
		end)
	end

	helpers.it("serversb-timer: refuses a millisecond count beyond the exact integers", function()
		local w = world()
		local port = Timer.new(w.native, w.arm)
		w.now = (MAX_INTEGER + 1) * 1000000
		local ok, reason = pcall(port.now_ms)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(reason), "native clock overflow")
	end)
end)

helpers.describe("Owned timer: admission", function()
	for _, case in ipairs({ { "a fractional delay", 1.5 }, { "a negative delay", -1 }, { "a zero delay", 0 },
		{ "a text delay", "10" }, { "a delay beyond the exact integers", MAX_INTEGER + 1 } }) do
		helpers.it("serversb-timer: refuses " .. case[1] .. " without a handle", function()
			local w = world()
			local op = w:after(case[2])
			helpers.assert_eq(op.started, false)
			helpers.assert_eq(op.result, { ok = false, error = "native_timer_admission_invalid" })
			helpers.assert_eq(op:is_settled(), true)
			helpers.assert_eq(w.created, 0)
		end)
	end

	helpers.it("serversb-timer: refuses a callback that is not a function", function()
		local w = world()
		local op = Timer.new(w.native, w.arm).after(10, "later")
		helpers.assert_eq(op.result, { ok = false, error = "native_timer_admission_invalid" })
		helpers.assert_eq(w.created, 0)
	end)

	for _, delay in ipairs({ 1, MAX_INTEGER }) do
		helpers.it("serversb-timer: arms the bound delay " .. tostring(delay), function()
			local w = world()
			local op = w:after(delay)
			helpers.assert_eq(op.started, true)
			helpers.assert_eq(w.delay, delay)
		end)
	end
end)

helpers.describe("Owned timer: arm receipt", function()
	for _, accepted in ipairs({ true, 0 }) do
		helpers.it("serversb-timer: the receipt " .. tostring(accepted) .. " starts the timer", function()
			local w = world()
			w.accepted = accepted
			local op = w:after(10)
			helpers.assert_eq(op.started, true)
			helpers.assert_eq(op.result, nil)
			helpers.assert_eq(w.closes, 0)
		end)
	end

	for _, case in ipairs({ { "a false receipt", false }, { "a positive status", 1 },
		{ "an error beside a receipt", 0, "EINVAL" }, { "a raising arm", 0, nil, true } }) do
		helpers.it("serversb-timer: " .. case[1] .. " refuses the start and closes the handle", function()
			local w = world()
			w.accepted, w.start_error, w.start_raises = case[2], case[3], case[4]
			local op = w:after(10)
			helpers.assert_eq(op.started, false)
			helpers.assert_eq(op.result, { ok = false, error = "native_timer_start_refused" })
			helpers.assert_eq(w.closes, 1)
			w.fire()
			helpers.assert_eq(w.fired, 0)
			w.done()
			helpers.assert_eq(op:is_settled(), true)
		end)
	end
end)

helpers.describe("Owned timer: close receipts", function()
	helpers.it("serversb-timer: cancel stops then closes and reports the pending closure", function()
		local w = world()
		local op = w:after(10)
		helpers.assert_eq(op:cancel(), false)
		helpers.assert_eq(w.stops, 1)
		helpers.assert_eq(w.closes, 1)
		helpers.assert_eq(op.cleanup_error, nil)
		helpers.assert_eq(op:cancel(), false)
		helpers.assert_eq(w.closes, 1, "a closing handle is not closed twice")
		w.done()
		helpers.assert_eq(op:cancel(), true)
		helpers.assert_eq(w.closes, 1)
	end)

	for _, case in ipairs({ { "an error receipt", "close_error" }, { "a raising close", "close_raises" } }) do
		helpers.it("serversb-timer: " .. case[1] .. " keeps the handle open for a retry", function()
			local w = world()
			local op = w:after(10)
			w[case[2]] = "EBUSY"
			helpers.assert_eq(op:cancel(), false)
			helpers.assert_eq(op.cleanup_error, "native_timer_close_pending")
			w[case[2]] = nil
			helpers.assert_eq(op:cancel(), false)
			helpers.assert_eq(w.closes, 2)
			w.done()
			helpers.assert_eq(op.cleanup_error, nil, "the acknowledged closure clears the debt")
			helpers.assert_eq(op:is_settled(), true)
		end)
	end

	for _, case in ipairs({ { "a handle closed by someone else", "closing" }, { "a refused handle check", "closing_raises" } }) do
		helpers.it("serversb-timer: " .. case[1] .. " is never closed or called again", function()
			local w = world()
			local op = w:after(10)
			w[case[2]] = true
			helpers.assert_eq(op:cancel(), false)
			helpers.assert_eq(op.cleanup_error, "native_timer_foreign_close")
			helpers.assert_eq(w.closes, 0)
			helpers.assert_eq(w.stops, 0)
		end)
	end

	helpers.it("serversb-timer: a settled listener must be a function and a raising one is recorded", function()
		local w = world()
		local op = w:after(10)
		helpers.assert_eq(op:on_settled("nothing"), false)
		local after = 0
		helpers.assert_eq(op:on_settled(function() error("observer") end), true)
		helpers.assert_eq(op:on_settled(function() after = after + 1 end), true)
		op:cancel()
		helpers.assert_eq(op.observer_error, nil)
		w.done()
		helpers.assert_eq(op.observer_error, "native_timer_observer_refused")
		helpers.assert_eq(after, 1, "one failing observer does not silence the next")
		w.done()
		helpers.assert_eq(after, 1)
		helpers.assert_eq(op:on_settled(function() after = after + 1 end), true)
		helpers.assert_eq(after, 2, "a late listener hears the settlement at once")
	end)

	helpers.it("serversb-timer: a delivery after cancellation is ignored even while the handle stays open", function()
		local w = world()
		local op = w:after(10)
		w.close_error = "EBUSY"
		op:cancel()
		w.fire()
		helpers.assert_eq(w.fired, 0)
		helpers.assert_eq(w.closes, 1)
	end)
end)

helpers.describe("Owned timer: acquisition and delivery", function()
	for _, case in ipairs({ { "a raising creation", function() error("loop closed") end },
		{ "a creation that returns no handle", function() return nil, "ENOMEM" end } }) do
		helpers.it("serversb-timer: " .. case[1] .. " never arms", function()
			local w = world()
			w.native.new_timer = case[2]
			local op = w:after(10)
			helpers.assert_eq(op.started, false)
			helpers.assert_eq(w.delay, nil)
			helpers.assert_eq(w.closes, 0)
		end)
	end

	helpers.it("serversb-timer: a started timer delivers nothing before its native callback", function()
		local w = world()
		w:after(10)
		helpers.assert_eq(w.fired, 0)
		helpers.assert_eq(w.closes, 0)
		w.fire()
		helpers.assert_eq(w.fired, 1)
	end)

	helpers.it("serversb-timer: a callback raised inside a refused arm is never delivered", function()
		local w = world()
		w.arm.start = function(_, _, _, _, callback) callback(); return false end
		local op = w:after(10)
		helpers.assert_eq(w.fired, 0)
		helpers.assert_eq(op.started, false)
	end)

	helpers.it("serversb-timer: a callback raised inside the arm waits for the start receipt", function()
		local w = world()
		local delivered_inside, returned = nil, false
		w.arm.start = function(_, _, _, _, callback)
			callback()
			delivered_inside = w.fired
			returned = true
			return 0
		end
		w:after(10)
		helpers.assert_eq(delivered_inside, 0)
		helpers.assert_eq(returned, true)
		helpers.assert_eq(w.fired, 1)
		helpers.assert_eq(w.closes, 1)
	end)

	helpers.it("serversb-timer: a second delivery is ignored while the close is still refused", function()
		local w = world()
		w:after(10)
		w.close_error = "EBUSY"
		w.fire()
		w.fire()
		helpers.assert_eq(w.fired, 1)
	end)
end)
