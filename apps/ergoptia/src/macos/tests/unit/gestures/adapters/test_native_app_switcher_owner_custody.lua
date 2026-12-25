--- tests/unit/gestures/adapters/test_native_app_switcher_owner_custody.lua

--- ==============================================================================
--- MODULE: Native App Switcher Owner Custody (macOS)
--- DESCRIPTION:
--- The acknowledged edges, the clock, the retirement retries and what the
--- finished operation releases.
--- In the macOS suite because only macOS owns this switcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.native_switcher_owner_fixture")
local eq = helpers.assert_eq

local fixture, admitted = Fixture.new, Fixture.admitted

helpers.describe("native switcher edges", function()
	helpers.it("acknowledges only the awaited ordinal of the live operation", function()
		local f, cap = admitted(function(x) x.observe = false end)
		eq(f.observed(cap, nil), false, "nothing awaited yet")
		eq(f.owner.tick(), false)
		eq(f.observed(cap, 2), false)
		eq(f.observed({}, 1), false)
		eq(f.observed(cap, 1), true)
		f.input_ack = false
		f.owner.cancel(cap)
		eq(f.observed(cap, 1), false, "cancelled")
	end)

	helpers.it("answers false while the operation continues and confirms each edge once", function()
		local f, cap = admitted(function(x) x.release = false end)
		for _ = 1, 4 do eq(f.owner.tick(), false) end
		eq(f.posts, { 1, 2, 3, 4 })
		eq(f.observations, 3)
		eq(f.owner.tick(), false)
		eq(f.owner.tick(), false)
		eq(f.observations, 4)
		eq(f:count("frontmost"), 1, "nothing to read before the release")
		f.release = true
		eq(f.owner.tick(), false, "the front application did not change")
		eq(f.owner.status(cap), nil)
		f.front = 101
		eq(f.owner.tick(), true)
		eq(f.owner.status(cap), "switched")
		eq(f.completed, { { cap = cap, status = "switched" } })
	end)

	helpers.it("ignores a front application it cannot read", function()
		for _, answer in ipairs({ "raise", 1.5, "101" }) do
			local f, cap = admitted()
			f:ticks(4)
			f:on("frontmost", function()
				if answer == "raise" then error(101, 0) end
				return true, answer
			end)
			eq(f.owner.tick(), false, tostring(answer))
			eq(f.owner.status(cap), nil, tostring(answer))
		end
	end)

	helpers.it("refuses a post, release or front read that loses the source", function()
		for _, name in ipairs({ "post", "released", "frontmost" }) do
			local f, cap = admitted()
			if name ~= "post" then f:ticks(4) end
			f.front = 101
			f:once(name, function() f.source = false end)
			f.owner.tick()
			eq(f.owner.status(cap), "refused", name)
		end
		local f, cap = admitted()
		f:on("post", function() return true, 1 end)
		f.owner.tick()
		eq(f.owner.status(cap), "refused", "truthy post")
	end)
end)

helpers.describe("native switcher edge refusals", function()
	helpers.it("sends no further edge after a refused or revoking observation", function()
		for _, answer in ipairs({ "refused", "revoking" }) do
			local f, cap = admitted()
			f.owner.tick()
			f:on("observed", function()
				if answer == "revoking" then f.source = false return false end
				return true, false
			end)
			f.owner.tick()
			eq(f.posts, { 1 }, answer)
			eq(f.owner.status(cap), "refused", answer)
		end
	end)

	helpers.it("ignores a tick made from inside a tick", function()
		local f = admitted()
		local inner
		f:once("post", function() inner = f.owner.tick() end)
		f.owner.tick()
		eq(inner, false)
		eq(f:count("post"), 1)
	end)

	helpers.it("refuses a clock that raises, stops or steps back", function()
		for name, value in pairs({ raise = "raise", text = "11", infinite = math.huge }) do
			local f, cap = admitted()
			if value == "raise" then f:on("now", function() error(11, 0) end) else f.time = value end
			f.owner.tick()
			eq(f.owner.status(cap), "refused", name)
			eq(#f.posts, 0, name)
		end
		local f, cap = admitted()
		f.time = 11
		f.owner.tick()
		f.time = 11
		f.owner.tick()
		eq(f.owner.status(cap), nil, "a clock may stand still")
		f.time = 10.5
		f.owner.tick()
		eq(f.owner.status(cap), "refused")
	end)

	helpers.it("times out exactly at the deadline", function()
		local f, cap = admitted()
		f.time = 11.999
		f.owner.tick()
		eq(f.owner.status(cap), nil)
		f.time = 12
		f.owner.tick()
		eq(f.owner.status(cap), "timeout")
	end)
end)

helpers.describe("native switcher custody and retirement", function()
	helpers.it("reports availability only while idle with a ready, current provider", function()
		local f = fixture()
		eq(f.owner.available(), true)
		f.ready = false
		eq(f.owner.available(), false)
		f.ready = true
		f.provider = false
		eq(f.owner.available(), false)
		f.provider = true
		local reentered, cap, ok
		f:once("ready", function()
			reentered = f.owner.available()
			cap, ok = f:start()
		end)
		eq(f.owner.available(), true)
		eq({ reentered, cap, ok }, { false, nil, false })
		eq(f:count("prepare"), 0)
		cap, ok = f:start()
		eq(ok, true, "a finished probe leaves the owner free")
		local asked = f:count("ready")
		eq(f.owner.available(), false)
		eq(f:count("ready"), asked, "a busy owner is not probed")
		f.owner.cancel(cap)
		f:once("ready", function() setmetatable(f.ports, {}) end)
		eq(f.owner.available(), false)
		asked = f:count("ready")
		eq(f.owner.available(), false)
		eq(f:count("ready"), asked, "changed ports are not called")
	end)

	helpers.it("settles cancel, stop and retry without an operation or with a foreign one", function()
		local f = fixture()
		eq(f.owner.cancel({}), false)
		eq(f.owner.retry({}), false)
		eq(f.owner.stop(), true)
		eq(f.owner.tick(), false)
		local _, cap = admitted()
		local g, held = admitted()
		eq(g.owner.cancel(cap), false)
		eq(g.owner.retry(cap), false)
		eq(g.owner.retry(held), false, "a live operation is not retired by a retry")
		eq(g.retired, 0)
		eq(g.owner.has_pending(), true)
	end)
end)

helpers.describe("native switcher retirement", function()
	helpers.it("retries retirement of a switched operation from a tick or a retry", function()
		for _, method in ipairs({ "tick", "retry" }) do
			local f, cap = admitted()
			f:ticks(4)
			f.front = 101
			f.input_ack = false
			eq(f.owner.tick(), false)
			eq(f.owner.status(cap), nil)
			local posts = #f.posts
			f.input_ack = true
			eq(f.owner[method](cap), true, method)
			eq(f.owner.status(cap), "switched", method)
			eq(#f.posts, posts)
			eq(f.cancelled, 0)
		end
	end)

	helpers.it("retries a cancelled operation from a tick", function()
		local f, cap = admitted()
		f.input_ack = false
		eq(f.owner.cancel(cap), false)
		eq(f.owner.cancel(cap), false)
		eq(f.cancelled, 1, "the input is cancelled once")
		f.input_ack = true
		eq(f.owner.tick(), true)
		eq(f.owner.status(cap), "cancelled")
		eq(#f.posts, 0)
	end)

	helpers.it("releases the completion and the capability once settled", function()
		local held = setmetatable({}, { __mode = "v" })
		local f = fixture()
		do
			local token = {}
			local complete = function() return token end
			local cap = f.owner.request(f.publication, complete)
			held.complete, held.cap = complete, cap
			f.owner.stop()
		end
		collectgarbage("collect")
		collectgarbage("collect")
		eq(held.complete, nil, "the completion is not retained by the native callbacks")
		f.cap, f.observed, f.admission, f.timer_callback = nil, nil, nil, nil
		collectgarbage("collect")
		collectgarbage("collect")
		eq(held.cap, nil, "the status table holds its keys weakly")
	end)
end)

--- A switched operation whose input retirement was refused once.
local function switched_but_held()
	local f, cap = admitted()
	f:ticks(4)
	f.front, f.input_ack = 101, false
	f.owner.tick()
	f.input_ack = true
	return f, cap
end

helpers.describe("native switcher reentry and stale checks", function()
	helpers.it("asks nothing for a finished or cancelled operation", function()
		local f, cap = admitted()
		f.input_ack = false
		f.owner.cancel(cap)
		local asked = #f.log
		eq(f.admission(), false)
		eq(#f.log, asked)
		local g = switched_but_held()
		eq(g.owner.retry(g.cap), true)
		asked = #g.log
		eq(g.admission(), false)
		eq(#g.log, asked)
	end)

	helpers.it("stops checking once a check itself retired the operation", function()
		for _, observer in ipairs({ "current", "provider", "cached" }) do
			local f, cap = switched_but_held()
			local asked
			f:once(observer, function() eq(f.owner.retry(cap), true); asked = #f.log end)
			eq(f.admission(), false, observer)
			for index = asked + 1, #f.log do
				eq(f.log[index] == "provider" or f.log[index] == "cached", false, observer)
			end
		end
	end)

	helpers.it("retries a switched operation without clock or edge, even past the deadline", function()
		local f, cap = switched_but_held()
		f.time = 100
		local clocks = f:count("now")
		eq(f.owner.tick(), true)
		eq(f.owner.status(cap), "switched")
		eq(f:count("now"), clocks)
		local g = admitted()
		g.input_ack = false
		g.owner.stop()
		g.input_ack = true
		clocks = g:count("now")
		eq(g.owner.tick(), true)
		eq(g:count("now"), clocks)
	end)

	helpers.it("does not cancel input it never reserved or already retired", function()
		local f = fixture()
		f.front = 0
		f:start()
		eq(f.cancelled, 0)
		local g, cap = admitted()
		g:ticks(4)
		g.front, g.timer_ack = 101, false
		eq(g.owner.tick(), false)
		eq(g.owner.cancel(cap), false)
		eq(g.cancelled, 0)
	end)

	helpers.it("retries only the capability it retains", function()
		local f, cap = admitted()
		f.input_ack = false
		f.owner.cancel(cap)
		f.input_ack = true
		eq(f.owner.retry({}), false)
		eq(f.owner.has_pending(), true)
		eq(f.retired, 1)
	end)

	helpers.it("answers false to a tick that leaves the operation pending or already gone", function()
		local f = admitted(function(x) x.observe = false end)
		f.owner.tick()
		eq(f.owner.tick(), false, "waiting for the edge")
		local g, cap = admitted()
		g:once("current", function() g.owner.cancel(cap) end)
		eq(g.owner.tick(), false)
		eq(g.owner.status(cap), "cancelled")
	end)

end)

helpers.describe("native switcher stale answers", function()
	helpers.it("ignores a tick made while the release is being read", function()
		local f = admitted()
		f:ticks(4)
		local inner
		f:once("released", function() inner = f.owner.tick() end)
		f.owner.tick()
		eq(inner, false)
		eq(f:count("released"), 1)
	end)

	helpers.it("refuses a source lost by a release or front read that shows nothing new", function()
		local f, cap = admitted()
		f:ticks(4)
		f:once("released", function() f.source = false; return true, false end)
		f.owner.tick()
		eq(f.owner.status(cap), "refused")
		local g, held = admitted()
		g:ticks(4)
		g:once("frontmost", function() g.source = false end)
		g.owner.tick()
		eq(g.owner.status(held), "refused")
	end)

	helpers.it("asks no captured function of a changed publication", function()
		for _, change in ipairs({
			function(f) setmetatable(f.publication, {}) end,
			function(f) f.publication.current = function() return true end end,
			function(f) f.publication.cached = function() return true end end,
			function(f) f.ports.released = function() return true end end,
		}) do
			local f = admitted()
			change(f)
			local currents = f:count("current")
			f.owner.tick()
			eq(f:count("current"), currents)
		end
	end)

	helpers.it("answers false, not nothing, when a port changes while probing", function()
		local f = fixture()
		f:once("ready", function() f.ports.post = function() return true end end)
		eq(f.owner.available(), false)
	end)

	helpers.it("keeps custody when the timer constructor raises no value", function()
		for _, raised in ipairs({ { nil }, { false } }) do
			local f = fixture()
			f:on("every", function() error(raised[1], 0) end)
			f:start()
			eq(f.owner.has_pending(), true)
		end
	end)
end)
