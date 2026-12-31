--- tests/unit/metrics/engine/context_tracker/test_native_context_probe_refusals.lua

--- The probe proves privacy transitions on a real Mac: a stale, early or late
--- answer must never enter the receipt, and every failure must reach the caller.
local helpers = require("tests.helpers")

local TIMEOUT_NS = 2000000000
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/hs274/target/hs274-context-probe.lua")

local function scope(options, callback)
	helpers.with_stub_scope({ "hs" }, function()
		local state = { now = 0, completed = 0, errors = {}, callbacks = {}, stops = 0 }
		local observations, receipt = { { allowed = options.initial ~= false } }, {}
		local timer = {}
		function timer:stop()
			state.stops = state.stops + 1
			if state.stop_refused then return false end
			return self
		end
		_G.hs = { timer = {
			absoluteTime = function() return state.now end,
			doEvery = function(interval, fn)
				state.interval, state.poll = interval, fn
				if options.no_timer then return nil end
				return timer
			end,
		} }
		local view = {}
		function view:request(_, done) state.callbacks[#state.callbacks + 1] = done end
		local factory = assert(loadfile(FIXTURE))()
		local probe = factory.new(view, observations, receipt,
			function() state.completed = state.completed + 1 end,
			function(err) state.errors[#state.errors + 1] = err end)
		callback(probe, state, observations, receipt)
	end)
end

local function observe(observations, allowed)
	observations[#observations + 1] = { allowed = allowed }
end

helpers.describe("native context probe refusals (hs274)", function()
	helpers.it("ignores an observation that predates the request", function()
		scope({ initial = false }, function(probe, state, _, receipt)
			probe.start()
			state.callbacks[1]()
			state.poll()
			helpers.assert_eq(#receipt, 0)
		end)
	end)

	helpers.it("waits for the target request even when the observation arrives first", function()
		scope({}, function(probe, state, observations, receipt)
			probe.start()
			observe(observations, false)
			state.poll()
			helpers.assert_eq(#receipt, 0)
			state.callbacks[1]()
			state.poll()
			helpers.assert_eq(#receipt, 1)
			helpers.assert_eq(receipt[1], { phase = "private", observation = 2 })
			observe(observations, true)
			state.poll()
			helpers.assert_eq(#receipt, 1, "The previous phase's request cannot prove the next one")
		end)
	end)

	helpers.it("ignores a new observation with the wrong privacy answer", function()
		scope({}, function(probe, state, observations, receipt)
			probe.start()
			state.callbacks[1]()
			observe(observations, true)
			state.poll()
			helpers.assert_eq(#receipt, 0)
		end)
	end)

	helpers.it("does not let a late completion of an earlier phase prove the next", function()
		scope({}, function(probe, state, observations, receipt)
			probe.start()
			state.callbacks[1]()
			observe(observations, false)
			state.poll()
			state.callbacks[1]()
			observe(observations, true)
			state.poll()
			helpers.assert_eq(#receipt, 1)
		end)
	end)
end)

helpers.describe("native context probe lifecycle (hs274)", function()
	helpers.it("accepts an answer up to two seconds after each request, and none later", function()
		scope({}, function(probe, state, observations, receipt)
			state.now = 5
			probe.start()
			state.callbacks[1]()
			observe(observations, false)
			state.now = 5 + TIMEOUT_NS
			state.poll()
			helpers.assert_eq(#receipt, 1)
			helpers.assert_eq(state.errors, {})
			state.callbacks[2]()
			observe(observations, true)
			state.now = state.now + TIMEOUT_NS + 1
			state.poll()
			helpers.assert_eq(#receipt, 1)
			helpers.assert_true(state.errors[1]:find("observation timed out: public", 1, true) ~= nil)
		end)
	end)

	helpers.it("polls every 20 ms", function()
		scope({}, function(probe, state)
			probe.start()
			helpers.assert_eq(state.interval, 0.02)
		end)
	end)

	helpers.it("reports a refused poll timer and never completes", function()
		scope({ no_timer = true }, function(probe, state)
			probe.start()
			helpers.assert_eq(#state.errors, 1)
			helpers.assert_true(state.errors[1]:find("Native context probe timer was refused", 1, true) ~= nil)
			helpers.assert_eq(#state.callbacks, 0)
			helpers.assert_eq(state.completed, 0)
		end)
	end)

	helpers.it("cannot be restarted", function()
		scope({}, function(probe, state)
			probe.start()
			local ok, detail = pcall(probe.start)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("cannot restart", 1, true) ~= nil)
			helpers.assert_eq(#state.callbacks, 1)
		end)
	end)

	helpers.it("stops its timer once, and stops nothing before it started", function()
		scope({}, function(probe, state)
			probe.stop()
			helpers.assert_eq(state.stops, 0)
		end)
		scope({}, function(probe, state)
			probe.start()
			probe.stop()
			probe.stop()
			helpers.assert_eq(state.stops, 1)
		end)
	end)

	helpers.it("names the failure alone when cleanup succeeds, and both when it is refused", function()
		for _, refused in ipairs({ false, true }) do
			scope({}, function(probe, state)
				probe.start()
				state.stop_refused = refused
				state.now = TIMEOUT_NS + 1
				state.poll()
				local reason = state.errors[1]
				helpers.assert_true(reason:find("timed out: private", 1, true) ~= nil)
				helpers.assert_eq(reason:find("timer refused stop", 1, true) ~= nil, refused)
				if refused then
					helpers.assert_true(reason:find("\n[^\n\t]*:%d+: Native context probe timer refused stop") ~= nil)
				else
					helpers.assert_true(reason:find("\nnil$") == nil)
				end
			end)
		end
	end)
end)
