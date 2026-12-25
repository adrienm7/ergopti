--- tests/unit/core/ui/window/test_webview_controller_pool.lua

--- ==============================================================================
--- MODULE: WebView Controller Pool Answers
--- DESCRIPTION:
--- The exact answer of each lease operation, valid or not, and what the native
--- controller is asked in each case. A lease that is bound, attached or committed
--- out of order must not deliver a page's message, and a native refusal must keep
--- the debt until the controller acknowledged the release. The pool is driven
--- alone, over a controller double whose setCallback returns itself as the real
--- userdata's does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pool = require("core.ui.ui.webview_controller_pool")

local BUSY = "Usercontent callback mutation remains active"
local UNBINDABLE = "Usercontent lease is not bindable"
local ROLES = {
	action_picker = "action_picker_bridge",
	layout_editor_window = "layout_editor_window_bridge",
	layout_manager = "layout_manager_bridge",
	permission_dialog = "permission_dialog_bridge",
	permission_assistant = "permission_assistant_bridge",
}

--- Builds a pool over recorded native controllers.
--- @param native table { new?, set? } functions replacing an answer; editable.
--- @return table pool, table record
local function new_pool(native)
	native = native or {}
	local record = { controllers = {}, errors = {}, native = native }
	local pool = Pool.new(function(port)
		if native.new then return native.new(port, record) end
		local controller = { port = port, sets = {} }
		function controller:setCallback(work)
			self.sets[#self.sets + 1] = work and "bind" or "release"
			self.work = work
			if native.set then return native.set(work, self) end
			return self
		end
		record.controllers[#record.controllers + 1] = controller
		return controller
	end, { error = function(log, format, ...)
		record.errors[#record.errors + 1] = { log, (string.format(format, ...):match("^[^\n]+")) }
	end })
	return pool, record
end

--- Reserves, binds, attaches and commits one lease.
--- @return table token, table view, table received The messages delivered.
local function live(pool, role)
	local token, view, received = assert(pool.reserve(role or "action_picker")), {}, {}
	helpers.assert_eq({ pool.bind(token, function(message) received[#received + 1] = message end) }, { true })
	helpers.assert_eq(pool.attach(token, view), true)
	helpers.assert_eq(pool.commit(token), true)
	return token, view, received
end

local function message(view, port) return { name = port or "action_picker_bridge", webView = view } end





-- ===============================
-- ===============================
-- ======= 1/ Reservations =======
-- ===============================
-- ===============================

helpers.describe("controller pool reservations", function()
	helpers.it("needs a native constructor", function()
		for _, invalid in ipairs({ false, {}, "new" }) do
			local ok, err = pcall(Pool.new, invalid, {})
			helpers.assert_eq({ ok, (tostring(err):gsub("^.-:%d+: ", "")) }, { false, "Missing usercontent constructor" })
		end
	end)

	helpers.it("creates one controller per role, on that role's bridge, and shares it", function()
		local pool, record = new_pool()
		for role, port in pairs(ROLES) do
			local token, controller = pool.reserve(role)
			helpers.assert_type(token, "table")
			helpers.assert_eq(controller.port, port)
			local second, shared = pool.reserve(role)
			helpers.assert_true(rawequal(shared, controller))
			helpers.assert_eq(rawequal(second, token), false, "each window has its own lease")
		end
		helpers.assert_eq(#record.controllers, 5)
		helpers.assert_eq({ pool.reserve("other") }, { nil, "Unknown usercontent role" })
	end)

	helpers.it("forgets a role whose controller could not be created", function()
		for _, case in ipairs({ { function() return nil end, "nil" }, { function() return false end, "false" },
			{ function() error("no WebKit", 0) end, "no WebKit" } }) do
			local pool, record = new_pool({ new = case[1] })
			local token, detail = pool.reserve("action_picker")
			helpers.assert_eq({ token, detail:match("^[^\n]+") }, { nil, case[2] })
			record.native.new = nil
			helpers.assert_type((pool.reserve("action_picker")), "table")
		end
	end)

	helpers.it("refuses to reserve the role it is still creating", function()
		local nested
		local pool, record
		pool, record = new_pool({ new = function(_, seen)
			seen.native.new = nil
			nested = table.pack(pool.reserve("action_picker"))
			return { setCallback = function(self) return self end }
		end })
		helpers.assert_type((pool.reserve("action_picker")), "table")
		helpers.assert_eq({ nested[1], nested[2], #record.controllers }, { nil, BUSY, 0 })
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Delivery =======
-- ===========================
-- ===========================

helpers.describe("controller pool delivery", function()
	helpers.it("delivers a committed window's own messages only", function()
		local pool, record = new_pool()
		local _, view, received = live(pool)
		local dispatch = record.controllers[1].work
		local good = message(view)
		dispatch(good)
		helpers.assert_eq(#received, 1)
		helpers.assert_true(rawequal(received[1], good))
		for _, bad in ipairs({ "text", {}, message(view, "layout_manager_bridge"), message({}),
			setmetatable({ webView = view }, { __index = { name = "action_picker_bridge" } }),
			setmetatable({ name = "action_picker_bridge" }, { __index = { webView = view } }) }) do
			dispatch(bad)
		end
		dispatch(nil)
		helpers.assert_eq({ #received, record.errors }, { 1, {} })
	end)

	helpers.it("waits for the commit", function()
		local pool, record = new_pool()
		local received, view = 0, {}
		local token = pool.reserve("action_picker")
		pool.bind(token, function() received = received + 1 end)
		pool.attach(token, view)
		record.controllers[1].work(message(view))
		helpers.assert_eq(received, 0)
		pool.commit(token)
		record.controllers[1].work(message(view))
		helpers.assert_eq(received, 1)
	end)

	helpers.it("contains a receiver that raises, even when the logger raises too", function()
		local pool, record = new_pool()
		local token, view = pool.reserve("action_picker"), {}
		pool.bind(token, function() error("bad message", 0) end)
		pool.attach(token, view)
		pool.commit(token)
		record.controllers[1].work(message(view))
		helpers.assert_eq(record.errors, { { "ui_builder", "WebView bridge delivery failed: bad message" } })
		local silent = Pool.new(function() return { setCallback = function(self, work) self.work = work; return self end } end,
			{ error = function() error("log refused", 0) end })
		local lease, controller = silent.reserve("action_picker")
		silent.bind(lease, function() error("bad message", 0) end)
		silent.attach(lease, view)
		silent.commit(lease)
		helpers.assert_eq({ pcall(controller.work, message(view)) }, { true })
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Bind, Attach ========
-- ================================
-- ================================

helpers.describe("controller pool binding", function()
	helpers.it("binds the native callback once for every window of a role", function()
		local pool, record = new_pool()
		live(pool)
		live(pool)
		helpers.assert_eq(record.controllers[1].sets, { "bind" })
	end)

	helpers.it("refuses a second receiver, a missing one and a lease it does not know", function()
		local pool, record = new_pool()
		local token = pool.reserve("action_picker")
		helpers.assert_eq({ pool.bind(token, "receive") }, { false, UNBINDABLE })
		helpers.assert_eq({ pool.bind({}, function() end) }, { false, UNBINDABLE })
		helpers.assert_eq({ pool.bind(token, function() end) }, { true })
		helpers.assert_eq({ pool.bind(token, function() end) }, { false, UNBINDABLE })
		pool.release(token)
		helpers.assert_eq({ pool.bind(token, function() end) }, { false, UNBINDABLE })
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release" })
	end)

	helpers.it("keeps the debt of a refused binding, which holds back every other window", function()
		for _, case in ipairs({ { function() return nil end, "nil" }, { function() return {} end },
			{ function() error("no callback", 0) end, "no callback" } }) do
			local pool, record = new_pool()
			local first, second = pool.reserve("action_picker"), pool.reserve("action_picker")
			record.native.set = case[1]
			local bound, detail = pool.bind(first, function() end)
			helpers.assert_eq(bound, false)
			if case[2] then helpers.assert_eq(detail:match("^[^\n]+"), case[2]) end
			record.native.set = nil
			helpers.assert_eq({ pool.bind(second, function() end) }, { false, BUSY })
			helpers.assert_eq(pool.attach(first, {}), false, "the refused lease is over")
			helpers.assert_eq({ pool.release(first) }, { true })
			helpers.assert_eq(record.controllers[1].sets, { "bind", "release" })
			helpers.assert_eq({ pool.bind(second, function() end) }, { true })
			helpers.assert_eq(record.controllers[1].sets, { "bind", "release", "bind" })
		end
	end)

	helpers.it("answers a lease released while it was being bound", function()
		local pool, record = new_pool()
		local token, released = pool.reserve("action_picker"), nil
		record.native.set = function(_, controller)
			record.native.set = nil
			released = table.pack(pool.release(token))
			helpers.assert_eq({ pool.reserve("action_picker") }, { nil, BUSY })
			helpers.assert_eq({ pool.bind(token, function() end) }, { false, UNBINDABLE })
			return controller
		end
		helpers.assert_eq({ pool.bind(token, function() end) }, { false, "Usercontent lease retired during binding" })
		helpers.assert_eq({ released[1], released[2] }, { false, BUSY })
		helpers.assert_eq(pool.commit(token), false)
		helpers.assert_eq({ pool.release(token) }, { true })
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release" })
	end)

	helpers.it("refuses another window's binding while one is in progress", function()
		local pool, record = new_pool()
		local first, second = pool.reserve("action_picker"), pool.reserve("action_picker")
		local nested
		record.native.set = function(_, controller)
			record.native.set = nil
			nested = table.pack(pool.bind(second, function() end))
			return controller
		end
		helpers.assert_eq({ pool.bind(first, function() end) }, { true })
		helpers.assert_eq({ nested[1], nested[2] }, { false, BUSY })
		helpers.assert_eq({ pool.bind(second, function() end) }, { true }, "it was not marked as bound")
	end)
end)

helpers.describe("controller pool window association", function()
	helpers.it("gives a window to one lease and a lease to one window", function()
		local pool = new_pool()
		local first, second = pool.reserve("action_picker"), pool.reserve("action_picker")
		local view, other = {}, {}
		for _, invalid in ipairs({ false, 5, "view" }) do helpers.assert_eq(pool.attach(first, invalid), false) end
		helpers.assert_eq(pool.attach(first, view), true)
		helpers.assert_eq(pool.attach(first, view), true, "the same window again is no change")
		helpers.assert_eq(pool.attach(first, other), false)
		helpers.assert_eq(pool.attach(second, view), false)
		helpers.assert_eq(pool.attach(second, io.stdout), true, "a native window is userdata")
		pool.release(first)
		helpers.assert_eq(pool.attach(first, view), false)
		local third = pool.reserve("action_picker")
		helpers.assert_eq(pool.attach(third, view), true, "a released window can be leased again")
	end)

	helpers.it("commits only a lease that is bound and attached, on a settled controller", function()
		local pool, record = new_pool()
		local bare, attached, bound = pool.reserve("action_picker"), pool.reserve("action_picker"),
			pool.reserve("action_picker")
		helpers.assert_eq(pool.commit(bare), false)
		pool.attach(attached, {})
		helpers.assert_eq(pool.commit(attached), false, "no receiver")
		local during
		record.native.set = function(_, controller)
			record.native.set = nil
			during = pool.commit(bound)
			return controller
		end
		pool.attach(bound, {})
		pool.bind(bound, function() end)
		helpers.assert_eq(during, false, "the native callback is not set yet")
		helpers.assert_eq(pool.commit(bound), true)
		helpers.assert_eq(pool.commit(attached), false, "still no receiver, although the callback is set")
		pool.release(bound)
		helpers.assert_eq(pool.commit(bound), false)
		pool.bind(bare, function() end)
		helpers.assert_eq(pool.commit(bare), false, "no window")
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Releases =======
-- ===========================
-- ===========================

helpers.describe("controller pool releases", function()
	helpers.it("answers for a lease it does not know and repeats a finished release for free", function()
		local pool, record = new_pool()
		helpers.assert_eq({ pool.release({}) }, { false, "Unknown usercontent lease" })
		local token, view, received = live(pool)
		local dispatch = record.controllers[1].work
		helpers.assert_eq({ pool.release(token) }, { true })
		helpers.assert_eq({ pool.release(token) }, { true })
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release" })
		dispatch(message(view))
		helpers.assert_eq(#received, 0)
		live(pool)
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release", "bind" }, "the next window binds again")
	end)

	helpers.it("detaches the native callback only with the last window", function()
		local pool, record = new_pool()
		local first, first_view, first_received = live(pool)
		local second, second_view, second_received = live(pool)
		local dispatch = record.controllers[1].work
		helpers.assert_eq({ pool.release(first) }, { true })
		helpers.assert_eq(record.controllers[1].sets, { "bind" })
		dispatch(message(first_view))
		dispatch(message(second_view))
		helpers.assert_eq({ #first_received, #second_received }, { 0, 1 })
		helpers.assert_eq({ pool.release(second) }, { true })
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release" })
	end)

	helpers.it("delivers nothing from a refused release, and settles it before the next window", function()
		for _, case in ipairs({ { function() return nil end, "nil" }, { function() return false end, "false" },
			{ function() error("no callback", 0) end, "no callback" } }) do
			local pool, record = new_pool()
			local token, view, received = live(pool)
			local dispatch = record.controllers[1].work
			record.native.set = case[1]
			local released, detail = pool.release(token)
			helpers.assert_eq({ released, detail:match("^[^\n]+") }, { false, case[2] })
			dispatch(message(view))
			helpers.assert_eq(#received, 0)
			local reserved, why = pool.reserve("action_picker")
			helpers.assert_eq({ reserved, why:match("^[^\n]+") }, { nil, case[2] })
			helpers.assert_eq(record.controllers[1].sets, { "bind", "release", "release" })
			record.native.set = nil
			helpers.assert_eq(#select(3, live(pool)), 0)
			helpers.assert_eq(record.controllers[1].sets, { "bind", "release", "release", "release", "bind" })
			helpers.assert_eq({ #record.controllers, pool.release(token) }, { 1, true })
		end
	end)

	helpers.it("asks the native side again for a refused release", function()
		local pool, record = new_pool()
		local first = live(pool)
		record.native.set = function() record.native.set = nil; return nil end
		helpers.assert_eq((pool.release(first)), false)
		helpers.assert_eq({ pool.release(first) }, { true })
		helpers.assert_eq(record.controllers[1].sets, { "bind", "release", "release" })
	end)
end)

helpers.describe("controller pool releases beside other windows", function()
	helpers.it("gives a window up at once, and leaves it to the lease that took it over", function()
		local pool, record = new_pool()
		local first, second = pool.reserve("action_picker"), pool.reserve("action_picker")
		local view, received = {}, {}
		helpers.assert_eq(pool.attach(first, view), true)
		record.native.set = function() return nil end
		helpers.assert_eq((pool.bind(first, function() received[#received + 1] = "first" end)), false)
		helpers.assert_eq((pool.release(first)), false)
		helpers.assert_eq(pool.attach(second, view), true, "the refused lease no longer holds the window")
		record.native.set = nil
		helpers.assert_eq({ pool.release(first) }, { true })
		helpers.assert_eq({ (pool.bind(second, function() received[#received + 1] = "second" end)), pool.commit(second) },
			{ true, true })
		record.controllers[1].work(message(view))
		helpers.assert_eq(received, { "second" }, "settling the first keeps the second's window")
	end)

	helpers.it("keeps one window's debt while another window is released", function()
		local pool, record = new_pool()
		local pending, other, waiting = pool.reserve("action_picker"), pool.reserve("action_picker"),
			pool.reserve("action_picker")
		record.native.set = function() return nil end
		helpers.assert_eq((pool.bind(pending, function() end)), false)
		record.native.set = nil
		helpers.assert_eq({ pool.release(other) }, { true })
		helpers.assert_eq({ pool.bind(waiting, function() end) }, { false, BUSY }, "the refused binding is still owed")
		helpers.assert_eq({ pool.release(pending) }, { true })
		helpers.assert_eq({ pool.bind(waiting, function() end) }, { true })
	end)

	helpers.it("refuses to work on a role while its callback is being released", function()
		local pool, record = new_pool()
		local token = live(pool)
		local seen
		record.native.set = function(_, controller)
			record.native.set = nil
			seen = { pool.reserve("action_picker") }
			seen.release = { pool.release(token) }
			return controller
		end
		helpers.assert_eq({ pool.release(token) }, { true })
		helpers.assert_eq({ seen[1], seen[2] }, { nil, BUSY })
		helpers.assert_eq(seen.release, { false, BUSY })
	end)
end)

return true
