--- tests/unit/gestures/adapters/test_switcher_facade_admission.lua

--- ==============================================================================
--- MODULE: Native Switcher Facade Admission
--- DESCRIPTION:
--- The facade alone, over a recording native owner: each missing or replaced
--- port and each unusable publication refused one at a time, the calls before
--- initialization, and the source that a pause or a new epoch revokes.
--- ==============================================================================

local helpers = require("tests.helpers")
local eq = helpers.assert_eq

local INPUT = {
	ready = "system_switcher_available", prepare = "prepare_system_switcher",
	post = "post_system_switcher_edge", observed = "system_switcher_observation_current",
	released = "system_switcher_release_current", cancel_input = "cancel_system_switcher",
	retire_input = "retire_system_switcher",
}
local SCHEDULER = { every = "every", cancel_timer = "cancel", now = "awake_time" }
local NAMES = { "gestures.adapters.native_app_switcher", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "platform.focus.window_manager",
	"core.ui.engine.native_app_switcher_owner" }

--- Loads the facade over distinct port functions and a recording owner.
local function with_facade(body, configure)
	helpers.with_fresh_modules(NAMES, function()
		local f = { input = {}, scheduler = {}, windows = {}, requests = {}, stops = 0,
			available = true, pending = false, settled = true, cap = {} }
		for _, name in pairs(INPUT) do f.input[name] = function() return name end end
		for _, name in pairs(SCHEDULER) do f.scheduler[name] = function() return name end end
		f.windows.frontmost_pid = function() return 1 end
		f.source = true
		f.publication = { current = function() return f.source end, cached = function() return f.source end }
		local owner = {
			available = function() return f.available end,
			request = function(publication, complete)
				f.requests[#f.requests + 1] = { publication = publication, complete = complete }
				return f.cap, true
			end,
			stop = function() f.stops = f.stops + 1; return f.settled end,
			has_pending = function() return f.pending end,
			cancel = function(cap) f.cancelled = cap; return f.settled end,
			status = function(cap) return cap == f.cap and "switched" or nil end,
		}
		if configure then configure(f) end
		package.loaded["platform.input.synthetic_input"] = f.input
		package.loaded["core.events.timer_scheduler"] = f.scheduler
		package.loaded["platform.focus.window_manager"] = f.windows
		package.loaded["core.ui.engine.native_app_switcher_owner"] = {
			new = function(ports, policy)
				f.ports, f.policy = ports, policy
				if f.no_owner then return nil end
				return owner
			end,
		}
		f.facade = require("gestures.adapters.native_app_switcher")
		body(f)
	end)
end

helpers.describe("native switcher facade before initialisation", function()
	helpers.it("answers every call without an owner", function()
		with_facade(function(f)
			eq(f.facade.available(), false)
			eq(table.pack(f.facade.request(f.publication)), { n = 2, [2] = false })
			eq(f.facade.pause(), false)
			eq(f.facade.stop(), false)
			eq(f.facade.resume(), false)
			eq(f.facade.has_pending(), false)
			eq(f.facade.cancel(f.cap), false)
			eq(f.facade.status(f.cap), nil)
			eq(#f.requests, 0)
		end)
	end)

	helpers.it("refuses to start while any port is missing", function()
		for _, case in ipairs({ { "scheduler", "every" }, { "scheduler", "cancel" },
				{ "scheduler", "awake_time" }, { "windows", "frontmost_pid" } }) do
			with_facade(function(f)
				eq(f.facade.init({}), false, case[2])
				eq(f.ports, nil)
			end, function(f) f[case[1]][case[2]] = nil end)
		end
		for _, name in pairs(INPUT) do
			with_facade(function(f)
				eq(f.facade.init({}), false, name)
				eq(f.ports, nil)
			end, function(f) f.input[name] = "not a function" end)
		end
	end)

	helpers.it("stays uninitialized when the owner refuses the policy", function()
		with_facade(function(f)
			f.no_owner = true
			eq(f.facade.init({}), false)
			eq(f.facade.available(), false)
			f.no_owner = false
			eq(f.facade.init({}), true)
			eq(f.facade.init({}), false, "a second initialization is refused")
		end)
	end)
end)

helpers.describe("native switcher facade ports", function()
	helpers.it("hands the owner the exact functions under their roles, and the policy", function()
		with_facade(function(f)
			local policy = { deadline_sec = 2 }
			eq(f.facade.init(policy), true)
			helpers.assert_true(rawequal(f.policy, policy))
			for role, name in pairs(INPUT) do
				helpers.assert_true(rawequal(f.ports[role], f.input[name]), role)
			end
			for role, name in pairs(SCHEDULER) do
				helpers.assert_true(rawequal(f.ports[role], f.scheduler[name]), role)
			end
			helpers.assert_true(rawequal(f.ports.frontmost, f.windows.frontmost_pid))
			eq(f.ports.provider_current(), true)
			eq(f.facade.pause(), true)
			eq(f.ports.provider_current(), false)
			eq(f.facade.available(), false, "a paused facade is not ready, whatever its owner says")
			eq(table.pack(f.facade.request(f.publication)), { n = 2, [2] = false })
			eq(#f.requests, 0)
		end)
	end)

	helpers.it("is unavailable as soon as any one port is replaced", function()
		local ports = { { "windows", "frontmost_pid" } }
		for _, name in pairs(INPUT) do ports[#ports + 1] = { "input", name } end
		for _, name in pairs(SCHEDULER) do ports[#ports + 1] = { "scheduler", name } end
		for _, port in ipairs(ports) do
			with_facade(function(f)
				eq(f.facade.init({}), true)
				eq(f.facade.available(), true)
				f[port[1]][port[2]] = function() end
				eq(f.facade.available(), false, port[2])
				eq(f.ports.provider_current(), false, port[2])
				eq(table.pack(f.facade.request(f.publication)), { n = 2, [2] = false }, port[2])
				eq(f.facade.resume(), false, port[2])
				eq(#f.requests, 0)
			end)
		end
	end)

	helpers.it("follows the owner's own readiness, debt, cancellation and status", function()
		with_facade(function(f)
			eq(f.facade.init({}), true)
			f.available = false
			eq(f.facade.available(), false)
			eq(f.facade.has_pending(), false)
			f.pending = true
			eq(f.facade.has_pending(), true)
			eq(f.facade.resume(), false, "a retained operation cannot be bypassed")
			eq(f.facade.cancel(f.cap), true)
			helpers.assert_true(rawequal(f.cancelled, f.cap))
			eq(f.facade.status(f.cap), "switched")
			eq(f.facade.status({}), nil)
			f.settled = false
			eq(f.facade.cancel(f.cap), false)
			eq(f.facade.pause(), false)
			eq(f.facade.stop(), false)
			eq(f.stops, 2)
		end)
	end)
end)

--- Initializes the facade before a case.
local function ready(body)
	with_facade(function(f)
		eq(f.facade.init({}), true)
		body(f)
	end)
end

helpers.describe("native switcher facade publications", function()
	helpers.it("refuses a publication that is not a plain pair of functions", function()
		ready(function(f)
			local noop = function() return true end
			for _, publication in ipairs({ "publication", setmetatable({ current = noop, cached = noop }, {}),
					{ current = noop }, { cached = noop }, { current = true, cached = noop },
					{ current = noop, cached = true } }) do
				eq(table.pack(f.facade.request(publication)), { n = 2, [2] = false })
			end
			eq(table.pack(f.facade.request(nil)), { n = 2, [2] = false })
			eq(#f.requests, 0)
		end)
	end)

	helpers.it("passes the completion and answers the owner's capability", function()
		ready(function(f)
			local complete = function() end
			local cap, admitted = f.facade.request(f.publication, complete)
			helpers.assert_true(rawequal(cap, f.cap))
			eq(admitted, true)
			helpers.assert_true(rawequal(f.requests[1].complete, complete))
			eq(f.requests[1].publication.current(), true)
			eq(f.requests[1].publication.cached(), true)
		end)
	end)
end)

--- Requests once and returns the guarded check the owner was given.
local function guarded(f, side, answer)
	local publication = { current = function() return true end, cached = function() return true end }
	publication[side] = answer(publication)
	f.facade.request(publication)
	return f.requests[#f.requests].publication[side], publication
end

--- States the guard of one of the two source callbacks.
local function source_cases(side)
	helpers.it(side .. " source: only a true answer admits", function()
		ready(function(f)
			for _, value in ipairs({ false, 1, "true" }) do
				local check = guarded(f, side, function() return function() return value end end)
				eq(check(), false)
			end
		end)
	end)

	helpers.it(side .. " source: a replaced callback or a metatable revokes it unasked", function()
		ready(function(f)
			for _, change in ipairs({
				function(p) p.current = function() return true end end,
				function(p) p.cached = function() return true end end,
				function(p) setmetatable(p, {}) end,
			}) do
				local asked = 0
				local check, publication = guarded(f, side, function()
					return function() asked = asked + 1; return true end
				end)
				change(publication)
				eq(check(), false)
				eq(asked, 0)
			end
		end)
	end)

	helpers.it(side .. " source: a replaced port revokes it unasked", function()
		ready(function(f)
			local asked = 0
			local check = guarded(f, side, function() return function() asked = asked + 1; return true end end)
			f.scheduler.every = function() end
			eq(check(), false)
			eq(asked, 0)
		end)
	end)

	helpers.it(side .. " source: a revocation during its own answer refuses it", function()
		ready(function(f)
			local check = guarded(f, side, function(publication)
				return function() setmetatable(publication, {}); return true end
			end)
			eq(check(), false)
		end)
	end)

	helpers.it(side .. " source: a pause and a resume never revive it", function()
		ready(function(f)
			local asked = 0
			local check = guarded(f, side, function() return function() asked = asked + 1; return true end end)
			eq(f.facade.pause(), true)
			eq(check(), false)
			eq(f.facade.resume(), true)
			eq(check(), false)
			eq(asked, 0)
			local later = guarded(f, side, function() return function() return true end end)
			eq(later(), true)
		end)
	end)
end

helpers.describe("native switcher facade source checks", function()
	source_cases("current")
	source_cases("cached")
end)
