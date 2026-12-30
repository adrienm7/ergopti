--- tests/unit/core/lifecycle/engine/test_engine_ollama_daemon_lifecycle.lua

--- ==============================================================================
--- MODULE: Managed Daemon Lifecycle Exact Contract
--- DESCRIPTION:
--- The shared foreground lifecycle over controlled transport ports: what is
--- refused, when each caller callback fires, and how each stop path settles.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lifecycle = require("core.lifecycle.engine.core.managed_ollama_daemon_lifecycle")

local counter = 0

local function fixture(o)
	o = o or {}
	counter = counter + 1
	local f = { nonce = string.format("%032x", 0xf000000 + counter), events = {}, settled = false,
		attempted = false, cancels = 0, starts = 0, task = {} }
	local function event(name, ...) f.events[#f.events + 1] = { name, ... } end
	f.ports = {
		max_protocol_bytes = 4096,
		is_settled = function() return f.settled end,
		was_start_attempted = function() return f.attempted end,
		start = function(original)
			assert(original == f.task)
			f.starts = f.starts + 1
			f.attempted = true
			if o.start then return o.start(f) end
			return true
		end,
		cancel = function(original)
			assert(original == f.task)
			f.cancels = f.cancels + 1
			if o.cancel then return o.cancel(f) end
			return true
		end,
		observe = function(original, reconcile)
			assert(original == f.task)
			f.reconcile = reconcile
			if o.observe then return o.observe(f) end
			return true
		end,
	}
	f.callbacks = {
		on_ready = function(handle) event("ready", handle) end,
		on_done = function(handle, status) event("done", handle, status) end,
		on_debt = function(handle, reason) event("debt", handle, reason) end,
		on_released = function(handle, why) event("released", handle, why) end,
	}
	if o.setup then o.setup(f) end
	f.handle, f.reason = Lifecycle.new(f.task, f.nonce, f.ports, f.callbacks)
	function f.line(role) return "ERGOPTI_MANAGED_DAEMON_V1 " .. f.nonce .. " " .. role .. "\n" end
	function f.ready() return f.handle.feed(f.line("ACTIVE") .. f.line("READY")) end
	function f.names()
		local names = {}
		for _, e in ipairs(f.events) do
			helpers.assert_true(rawequal(e[2], f.handle), "every callback names this handle")
			names[#names + 1] = e[3] == nil and e[1] or e[1] .. ":" .. tostring(e[3])
		end
		return names
	end
	return f
end

helpers.describe("daemon lifecycle admission (engine-daemon-lifecycle)", function()
	helpers.it("requires ports, callbacks and each function", function()
		local f = fixture()
		for _, args in ipairs({ { "p", f.callbacks }, { f.ports, "c" }, { nil, f.callbacks }, { f.ports } }) do
			local handle, reason = Lifecycle.new({}, string.rep("1", 32), args[1], args[2])
			helpers.assert_nil(handle)
			helpers.assert_eq(reason, "state")
		end
		for _, key in ipairs({ "start", "cancel", "observe" }) do
			local g = fixture({ setup = function(x) x.ports[key] = true end })
			helpers.assert_eq({ g.handle, g.reason }, { nil, "state" }, key)
		end
		for _, key in ipairs({ "on_ready", "on_done", "on_debt" }) do
			local g = fixture({ setup = function(x) x.callbacks[key] = nil end })
			helpers.assert_eq({ g.handle, g.reason }, { nil, "state" }, key)
		end
	end)

	helpers.it("forwards the receiver's own refusal", function()
		local f = fixture({ setup = function(x) x.nonce = "short" end })
		helpers.assert_eq({ f.handle, f.reason }, { nil, "protocol" })
		local g = fixture({ setup = function(x) x.ports.max_protocol_bytes = 0 end })
		helpers.assert_eq({ g.handle, g.reason }, { nil, "state" })
	end)

	helpers.it("forwards the start provenance predicate", function()
		local f = fixture()
		f.settled = true
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(f.names(), {}, "a prepared task rolls back without releasing a daemon")
	end)

	helpers.it("reports an unacknowledged observation as debt", function()
		for _, observe in ipairs({ function() return 1 end, function() return false end, function() error(true) end }) do
			local f = fixture({ observe = observe })
			helpers.assert_not_nil(f.handle)
			helpers.assert_eq(f.reason, nil)
			helpers.assert_eq(#f.events, 1)
			helpers.assert_eq({ f.events[1][1], f.events[1][3] }, { "debt", "observation" })
			helpers.assert_eq(f.handle.start(), false, "a handle in debt never starts")
			helpers.assert_eq(f.starts, 0)
		end
	end)
end)

helpers.describe("daemon lifecycle publication (engine-daemon-lifecycle)", function()
	helpers.it("publishes READY once, only after an acknowledged start", function()
		local f = fixture()
		helpers.assert_eq(f.ready(), true)
		helpers.assert_eq(f.names(), {}, "not started yet")
		helpers.assert_eq(f.handle.start(), true)
		f.reconcile()
		helpers.assert_eq(f.names(), { "ready" })
		helpers.assert_eq(f.handle.start(), false, "a second start is refused")
		helpers.assert_eq(f.starts, 1)
		helpers.assert_eq(f.cancels, 0)
	end)

	helpers.it("does not publish from inside the start call", function()
		local f = fixture({ start = function(f)
			f.ready()
			helpers.assert_eq(#f.events, 0, "the start is not acknowledged yet")
			helpers.assert_eq(f.handle.start(), false, "no reentrant start")
			return true
		end })
		helpers.assert_eq(f.handle.start(), true)
		helpers.assert_eq(f.starts, 1)
		helpers.assert_eq(f.names(), { "ready" })
	end)

	helpers.it("terminates a start that is not acknowledged with true", function()
		for _, start in ipairs({ function() return 1 end, function() return false end, function() error(true) end }) do
			local f = fixture({ start = start })
			helpers.assert_eq(f.handle.start(), false)
			helpers.assert_eq(f.cancels, 1)
		end
	end)

	helpers.it("joins a complete receipt to the completion status once", function()
		local f = fixture()
		f.handle.start()
		local settled = 0
		helpers.assert_eq(f.handle.onSettled("no"), false)
		helpers.assert_eq(f.handle.onSettled(function() settled = settled + 1; error("probe") end), true)
		f.handle.onSettled(function() settled = settled + 1 end)
		helpers.assert_eq(settled, 0, "nobody is told before the daemon settled")
		f.ready()
		f.settled = true
		helpers.assert_eq(f.handle.complete(0, f.line("RETIRED 0")), true)
		helpers.assert_eq(f.names(), { "ready", "done:0" })
		helpers.assert_eq(f.handle.isSettled(), true)
		helpers.assert_eq(settled, 2)
		helpers.assert_eq(f.handle.complete(0, ""), false)
		f.reconcile()
		helpers.assert_eq(f.names(), { "ready", "done:0" })
		helpers.assert_eq(settled, 2)
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(f.cancels, 0, "a joined daemon is not cancelled")
		helpers.assert_eq(f.handle.start(), false)
		local late = 0
		helpers.assert_eq(f.handle.onSettled(function() late = late + 1; error("probe") end), true)
		helpers.assert_eq(late, 1)
		helpers.assert_eq(settled, 2)
	end)
end)

helpers.describe("daemon lifecycle joining (engine-daemon-lifecycle)", function()
	helpers.it("waits for physical settlement, then joins on observation", function()
		local f = fixture()
		f.handle.start()
		f.ready()
		f.handle.complete(5, f.line("RETIRED 5"))
		helpers.assert_eq(f.names(), { "ready" }, "pending is not a debt")
		helpers.assert_eq(f.handle.isSettled(), false)
		f.settled = true
		f.reconcile()
		helpers.assert_eq(f.names(), { "ready", "done:5" })
	end)

	helpers.it("cannot join from inside the start call", function()
		local f = fixture({ start = function(f)
			f.settled = true
			f.handle.complete(78, f.line("RETIRED 78"))
			helpers.assert_eq(f.handle.isSettled(), false)
			return true
		end })
		helpers.assert_eq(f.handle.start(), true)
		helpers.assert_eq(f.names(), { "done:78" })
	end)

	helpers.it("reports one debt for a mismatched receipt and refuses a later start", function()
		local f = fixture()
		f.settled = true
		f.handle.complete(1, f.line("RETIRED 78"))
		f.reconcile()
		f.reconcile()
		helpers.assert_eq(f.names(), { "debt:protocol" })
		helpers.assert_eq(f.handle.isSettled(), false)
		helpers.assert_eq(f.handle.start(), false)
	end)

	helpers.it("reports an unusable remainder even while settlement is pending", function()
		for _, remainder in ipairs({ 5, "junk\n" }) do
			local f = fixture()
			helpers.assert_eq(f.handle.complete(0, remainder), true)
			helpers.assert_eq(f.names(), { "debt:protocol" })
		end
	end)

	helpers.it("cancels and reports a refused frame", function()
		local f = fixture({ cancel = function() error("cancel probe") end })
		f.handle.start()
		helpers.assert_eq(f.handle.feed("junk\n"), false)
		helpers.assert_eq(f.names(), { "debt:protocol" })
		helpers.assert_eq(f.cancels, 1)
		f.handle.feed("junk\n")
		helpers.assert_eq(f.names(), { "debt:protocol" }, "one debt only")
	end)

	helpers.it("does not start after completion", function()
		local f = fixture()
		f.handle.complete(0, "")
		helpers.assert_eq(f.handle.start(), false)
		helpers.assert_eq(f.starts, 0)
	end)
end)

helpers.describe("daemon lifecycle termination (engine-daemon-lifecycle)", function()
	helpers.it("answers pending with the cancellation acknowledgement", function()
		for _, case in ipairs({ { function() return true end, true }, { function() return 1 end, false },
				{ function() return false end, false }, { function() error(true) end, false } }) do
			local f = fixture({ cancel = case[1] })
			f.handle.start()
			helpers.assert_eq({ f.handle.terminate() }, { case[2], "pending" })
			helpers.assert_eq(f.handle.isSettled(), false)
		end
	end)

	helpers.it("rolls back a never-started task and tells the observers", function()
		local f = fixture()
		f.settled = true
		local seen = 0
		f.handle.onSettled(function() seen = seen + 1 end)
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(seen, 1)
		helpers.assert_eq(f.handle.isSettled(), true)
		helpers.assert_eq(f.handle.start(), false)
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(f.cancels, 1)
	end)

	helpers.it("joins a finished daemon found during termination", function()
		local f = fixture()
		f.handle.start()
		f.ready()
		f.handle.complete(0, f.line("RETIRED 0"))
		f.settled = true
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(f.names(), { "ready", "done:0" })
	end)

	helpers.it("releases a dead unpublished daemon and names why", function()
		local f = fixture()
		f.handle.start()
		f.settled = true
		local seen = 0
		f.handle.onSettled(function() seen = seen + 1 end)
		helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(f.names(), { "released:dead_unpublished" })
		helpers.assert_eq(seen, 1)
		helpers.assert_eq(f.handle.isSettled(), true)
	end)

	helpers.it("releases without an optional on_released, or with a raising one", function()
		for _, hook in ipairs({ false, function() error("probe") end }) do
			local f = fixture({ setup = function(x) x.callbacks.on_released = hook or nil end })
			f.handle.start()
			f.settled = true
			helpers.assert_eq({ f.handle.terminate() }, { true, "settled" })
		end
	end)

	helpers.it("isolates every raising caller callback", function()
		local f = fixture({ setup = function(x)
			for _, key in ipairs({ "on_ready", "on_done", "on_debt" }) do
				x.callbacks[key] = function() error("probe") end
			end
		end })
		helpers.assert_eq(f.handle.start(), true)
		helpers.assert_eq(f.ready(), true)
		f.settled = true
		helpers.assert_eq(f.handle.complete(0, f.line("RETIRED 0")), true)
		helpers.assert_eq(f.handle.isSettled(), true)
		local g = fixture({ setup = function(x) x.callbacks.on_debt = function() error("probe") end end })
		helpers.assert_eq(g.handle.feed("junk\n"), false)
	end)
end)
