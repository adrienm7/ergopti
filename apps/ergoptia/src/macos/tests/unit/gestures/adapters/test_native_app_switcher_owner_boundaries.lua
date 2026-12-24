--- tests/unit/gestures/adapters/test_native_app_switcher_owner_boundaries.lua

--- ==============================================================================
--- MODULE: Native App Switcher Owner Boundaries (macOS)
--- DESCRIPTION:
--- Every refused argument and port answer, the timer admission and each
--- revocation seen inside a source check.
--- In the macOS suite because only macOS owns this switcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local NativeOwner = require("core.ui.engine.native_app_switcher_owner")
local Fixture = require("tests.support.gestures.native_switcher_owner_fixture")
local eq = helpers.assert_eq

local fixture, admitted = Fixture.new, Fixture.admitted

local function assert_refused_request(f, what)
	local cap, ok = f:start()
	eq(ok, false, what)
	eq(f.owner.status(cap), "refused", what)
	eq(f.owner.has_pending(), false, what)
end

helpers.describe("native switcher construction", function()
	helpers.it("needs plain ports and a finite positive timing with a poll within the deadline", function()
		local f = fixture()
		local function made(ports, policy) return NativeOwner.new(ports, policy) ~= nil end
		local policy = { deadline_sec = 1, poll_sec = 1 }
		eq(made(f.ports, policy), true)
		eq(made("ports", policy), false)
		eq(made(nil, policy), false)
		eq(made(f.ports, "policy"), false)
		eq(made(setmetatable({}, { __index = f.ports }), policy), false)
		local guarded = {}
		for key, value in pairs(f.ports) do guarded[key] = value end
		eq(made(setmetatable(guarded, {}), policy), false)
		eq(made(f.ports, setmetatable({ deadline_sec = 1, poll_sec = 1 }, {})), false)
		for _, bad in ipairs({ { 0, 1 }, { -1, 1 }, { 0 / 0, 1 }, { math.huge, 1 }, { "1", 1 }, { 1, 0 }, { 1, -1 },
			{ 1, 0 / 0 }, { 1, "1" }, { 1, 1.5 } }) do
			eq(made(f.ports, { deadline_sec = bad[1], poll_sec = bad[2] }), false)
		end
		eq(made(f.ports, { deadline_sec = 0.25, poll_sec = 0.125 }), true)
		for name in pairs(f.ports) do
			local ports = {}
			for key, value in pairs(f.ports) do ports[key] = value end
			ports[name] = "not a function"
			eq(made(ports, policy), false, name)
		end
	end)

	helpers.it("needs a publication of two functions and an optional completion", function()
		local f = fixture()
		local function refused(publication, complete)
			local cap, ok = f.owner.request(publication, complete)
			eq(cap, nil); eq(ok, false); eq(#f.log, 0)
		end
		refused(nil); refused(3); refused("publication")
		refused(setmetatable({ current = f.publication.current, cached = f.publication.cached }, {}))
		refused({ current = true, cached = f.publication.cached })
		refused({ current = f.publication.current, cached = true })
		refused(f.publication, "complete")
		local cap, ok = f.owner.request(f.publication)
		eq(ok, true)
		eq(f.owner.stop(), true)
		eq(f.owner.status(cap), "cancelled")
	end)
end)

helpers.describe("native switcher admission", function()
	helpers.it("admits only a whole positive process id", function()
		for _, value in ipairs({ 0, -1, 1.5, 2147483648, math.huge, "100", false }) do
			local f = fixture()
			f.front = value
			assert_refused_request(f, "front " .. tostring(value))
		end
		for _, value in ipairs({ 1, 2147483647 }) do
			local f = fixture()
			f.front = value
			local _, ok = f:start()
			eq(ok, true)
		end
	end)

	helpers.it("admits only a finite clock and deadline", function()
		for _, value in ipairs({ "10", math.huge, -math.huge, 0 / 0 }) do
			local f = fixture()
			f.time = value
			assert_refused_request(f, "clock " .. tostring(value))
		end
		local f = fixture(function(x) x.time = 1e308 end, { deadline_sec = 1e308, poll_sec = 1 })
		assert_refused_request(f, "an infinite deadline")
		eq(f:count("prepare"), 0)
	end)

	helpers.it("never takes a raised value for an answer", function()
		for _, case in ipairs({ { "now", 11 }, { "frontmost", 100 }, { "ready", true }, { "current", true },
			{ "cached", true }, { "provider", true } }) do
			local f = fixture()
			f:on(case[1], function() error(case[2], 0) end)
			assert_refused_request(f, case[1] .. " raises")
		end
	end)

	helpers.it("accepts a userdata timer and owes nothing for a timer that never existed", function()
		local f = fixture(function(x) x.handle = io.stdout end)
		local _, ok = f:start()
		eq(ok, true)
		eq(f.owner.stop(), true)
		eq(f.timer_cancelled, 1)
		for _, absent in ipairs({ "nil", "false" }) do
			local g = fixture(function(x) x.committed = false end)
			g:on("every", function()
				if absent == "false" then return true, false end
				return true, nil
			end)
			assert_refused_request(g, "timer " .. absent)
			eq(g:count("cancel_timer"), 0)
		end
	end)
end)

helpers.describe("native switcher timer custody at admission", function()
	helpers.it("keeps custody when the timer's existence is unknown", function()
		local cases = {
			raises = function(f) f:on("every", function() error({}, 0) end) end,
			scalar = function(f) f.committed = false; f:on("every", function() return true, "handle" end) end,
			committed_nil = function(f) f:on("every", function() return true, nil end) end,
			committed_false = function(f) f:on("every", function() return true, false end) end,
		}
		for name, arrange in pairs(cases) do
			local f = fixture()
			arrange(f)
			local cap, ok = f:start()
			eq(ok, false, name)
			eq(f.owner.has_pending(), true, name)
			eq(f.owner.retry(cap), false, name)
			eq(f.owner.status(cap), nil, name)
			eq(f:count("cancel_timer"), 0, name)
		end
	end)

	helpers.it("retires a returned timer that was not literally committed", function()
		for _, committed in ipairs({ false, 1 }) do
			local f = fixture(function(x) x.committed = committed end)
			assert_refused_request(f, "committed " .. tostring(committed))
			eq(f.timer_cancelled, 1)
		end
	end)

	helpers.it("refuses a source lost while the timer starts", function()
		local f = fixture()
		f:on("every", function() f.source = false end)
		assert_refused_request(f, "source lost")
	end)

	helpers.it("does not finish an acquisition from inside it", function()
		local f = fixture()
		local inside
		f:on("prepare", function() inside = { f.owner.stop(), f.retired, f.owner.has_pending() } end)
		local cap, ok = f:start()
		eq(ok, false)
		eq(inside, { false, 0, true })
		eq(f.owner.status(cap), "cancelled")
		eq(f.retired, 1)
		eq(f:count("cancel_timer"), 0, "no timer was ever started")
		eq(f.cancelled, 1)
	end)

	helpers.it("admits prepare only on a literal true", function()
		local f = fixture()
		f:on("prepare", function() return true, 1 end)
		assert_refused_request(f, "truthy prepare")
		eq(f:count("every"), 0)
	end)
end)

helpers.describe("native switcher source checks", function()
	local breaks = {
		metatable = function(f) setmetatable(f.publication, {}) end,
		current_replaced = function(f) f.publication.current = function() return true end end,
		cached_replaced = function(f) f.publication.cached = function() return true end end,
		port_replaced = function(f) f.ports.released = function() return true end end,
		port_metatable = function(f) setmetatable(f.ports, {}) end,
		truthy_current = function(f) f:on("current", function() return true, 1 end) end,
		truthy_cached = function(f) f:on("cached", function() return true, 1 end) end,
		truthy_provider = function(f) f.provider = 1 end,
		source_lost = function(f) f.source = false end,
	}

	helpers.it("refuses a changed publication, port or answer before the first edge", function()
		for name, break_it in pairs(breaks) do
			local f, cap = admitted()
			break_it(f)
			f.owner.tick()
			eq(f.owner.status(cap), "refused", name)
			eq(#f.posts, 0, name)
		end
	end)

	helpers.it("sees a change made by each observation itself", function()
		for _, observer in ipairs({ "current", "provider", "cached" }) do
			for name, break_it in pairs({
				metatable = breaks.metatable, current_replaced = breaks.current_replaced,
				cached_replaced = breaks.cached_replaced, port_replaced = breaks.port_replaced,
				port_metatable = breaks.port_metatable,
			}) do
				local f, cap = admitted()
				f:once(observer, function() break_it(f) end)
				f.owner.tick()
				eq(f.owner.status(cap), "refused", name .. " from " .. observer)
				eq(#f.posts, 0, name .. " from " .. observer)
			end
		end
	end)

	helpers.it("asks nothing further once an observation cancelled the operation", function()
		for _, observer in ipairs({ "current", "provider", "cached" }) do
			local f, cap = admitted()
			local at
			f:once(observer, function()
				f.input_ack = false
				f.owner.cancel(cap)
				at = #f.log
			end)
			eq(f.owner.tick(), false, observer)
			eq(#f.posts, 0, observer)
			for index = at + 1, #f.log do
				eq(f.log[index] == "provider" or f.log[index] == "cached" or f.log[index] == "post", false,
					observer .. " then " .. f.log[index])
			end
			f.input_ack = true
			eq(f.owner.retry(cap), true)
			eq(f.owner.status(cap), "cancelled")
		end
	end)

	helpers.it("answers false to the native side for a replaced publication function", function()
		for _, field in ipairs({ "current", "cached" }) do
			local f = admitted()
			f.publication[field] = function() return true end
			eq(f.admission(), false, field)
		end
	end)

	helpers.it("admits the source again to the native side only while it holds", function()
		local f, cap = admitted()
		eq(f.admission(), true)
		f.source = false
		eq(f.admission(), false)
		f.source = true
		f.owner.cancel(cap)
		eq(f.admission(), false)
	end)
end)
