--- tests/unit/apps/test_desktop_opener_receipts_mutation.lua

--- ==============================================================================
--- MODULE: Desktop Opener Receipt and Debt Tests (Linux)
--- DESCRIPTION:
--- Plays the failure paths of apps/adapters/desktop_opener.lua: malformed helper
--- operations, out-of-order physical receipts, revoked admissions and what a
--- retired request still holds.
--- ==============================================================================

local helpers = require("tests.helpers")

local OPENER = "apps.adapters.desktop_opener"

--- A controllable helper operation that records what is called on it.
local function operation()
	local op = { settled = false, listeners = {}, cancels = 0, subscriptions = 0 }
	function op.cancel() op.cancels = op.cancels + 1 end
	function op.is_settled() return op.settled end
	function op.on_settled(_, listener)
		op.subscriptions = op.subscriptions + 1
		op.listeners[#op.listeners + 1] = listener
		return true
	end
	function op.ack()
		op.settled = true
		for _, listener in ipairs(op.listeners) do listener() end
	end
	return op
end

--- A fresh adapter whose helper is whatever `build(op)` returns.
local function opener(build)
	local state = {}
	local module = helpers.fresh_module(OPENER)
	module._set_deps_for_test({
		exepath = function() return "/lua" end,
		worker = function() return "/worker.lua" end,
		timeout = function() return 500 end,
		update_time = function() end,
		start = function(_, _, settings, complete)
			state.op, state.settings, state.complete = operation(), settings, complete
			if build then return build(state.op) end
			return state.op
		end,
	})
	return module, state
end

local function callable(body)
	return setmetatable({}, { __call = function(_, ...) return body(...) end })
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("desktop opener: admission after revocation", function()
	helpers.it("refuses a target whose first byte is NUL", function()
		local module, state = opener()
		helpers.assert_eq({ module.open("\0/etc/passwd", function() end) },
			{ nil, "a literal desktop target is required" })
		helpers.assert_nil(state.op)
	end)

	helpers.it("never asks the page again once the request is revoked or admission closed", function()
		for _, revoke in ipairs({
			function(_, request) request.cancel() end,
			function(module) module.shutdown() end,
		}) do
			local module, state = opener()
			local asked = 0
			local request = assert(module.open("/t", function() end, function() asked = asked + 1; return true end))
			revoke(module, request)
			local before = asked
			helpers.assert_eq(state.settings.authorized(), false)
			helpers.assert_eq(asked, before, "a revoked request has no authority left to ask about")
			state.op.ack()
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Physical receipts =======
-- ====================================
-- ====================================

helpers.describe("desktop opener: physical receipts", function()
	helpers.it("acknowledges a cancel that the helper confirms while being cancelled", function()
		local module = opener(function(op)
			op.cancel = function() op.ack() end
			return op
		end)
		local request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.cancel(), true)
		helpers.assert_eq(module.shutdown(), true)
	end)

	helpers.it("acknowledges a cancel the helper confirms without notifying", function()
		local module = opener(function(op)
			op.cancel = function() op.settled = true end
			return op
		end)
		local request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.cancel(), true)
	end)

	helpers.it("delivers a result that arrives after the helper already closed", function()
		local module, state = opener()
		local results = {}
		assert(module.open("/t", function(result) results[#results + 1] = result end))
		state.op.settled = true
		state.complete({ ok = true, exit_code = 0 })
		helpers.assert_eq(results, { { ok = true, code = 0 } })
	end)

	helpers.it("releases the settlement listeners of a retired request", function()
		local module, state = opener()
		local request = assert(module.open("/t", function() end))
		local held = setmetatable({}, { __mode = "v" })
		do
			local payload = {}
			held[1] = function() return payload end
			assert(request.on_settled(held[1]))
		end
		state.op.ack()
		helpers.assert_eq(request.is_settled(), true)
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(held[1], "a live request handle must not keep spent listeners alive")
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Malformed operation =======
-- ======================================
-- ======================================

--- Opens over a malformed operation and checks that its debt stays owed.
local function owed(build)
	local module, state = opener(build)
	local request = assert(module.open("/t", function() end))
	helpers.assert_eq(request.cancel(), false, "an unknown helper cannot acknowledge a cancel")
	state.op.ack()
	helpers.assert_eq(request.is_settled(), false)
	helpers.assert_eq(module.shutdown(), false)
	return state
end

helpers.describe("desktop opener: malformed helper operation", function()
	helpers.it("keeps the debt of an operation without a cancel port, even once closed", function()
		owed(function(op) op.cancel = nil; return op end)
	end)

	helpers.it("subscribes to nothing when the receipt port is missing", function()
		local state = owed(function(op) op.is_settled = nil; return op end)
		helpers.assert_eq(state.op.subscriptions, 0)
	end)

	helpers.it("keeps the debt of an operation that cannot be observed, even if it claims closure", function()
		owed(function(op) op.on_settled = nil; op.settled = true; return op end)
	end)

	helpers.it("calls no port that is not a function", function()
		local called = 0
		owed(function(op)
			op.cancel = callable(function() called = called + 1 end)
			return op
		end)
		helpers.assert_eq(called, 0)
	end)

	helpers.it("accepts no operation that is not a table, even one answering every port", function()
		local module = opener(function(op)
			op.settled = true
			local proxy = newproxy(true)
			getmetatable(proxy).__index = op
			return proxy
		end)
		local request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.is_settled(), false)
		helpers.assert_eq(module.shutdown(), false)
	end)
end)
