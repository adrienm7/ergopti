--- tests/unit/onboarding/test_tcc_grant_mutation.lua

--- ==============================================================================
--- MODULE: TCC Grant Adapter, Exact Behaviour
--- DESCRIPTION:
--- Pins what tccutil is asked, which requests are refused, what the caller
--- hears for each exit, and that a refused start keeps the permission gate
--- closed until the process it may have launched has settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "onboarding.adapters.tcc_grant"
local OWN = "org.example.runtime"
local MODULES = { "core.logger.engine.logger", "onboarding.adapters.tcc_grant", "core.process.adapters.shell_runner" }

--- Runs a case against a fresh adapter over a recording task.
--- @param fn function Receives the adapter and the harness.
local function with_tcc(fn)
	helpers.with_fresh_modules(MODULES, function()
		local saved = rawget(_G, "hs")
		_G.hs = { processInfo = { bundleID = OWN } }
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local h = { lines = lines, spawns = {}, started = true, settled = false, registered = true, results = {} }
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(executable, args, done)
				h.spawns[#h.spawns + 1] = { executable = executable, args = args }
				h.done = done
				return {
					start = function() return h.started end,
					isSettled = function() return h.settled end,
					onSettled = function(callback) h.on_settled = callback; return h.registered end,
				}
			end,
		}
		h.on_done = function(...) h.results[#h.results + 1] = table.pack(...) end
		local ok, err = xpcall(function() fn(require("onboarding.adapters.tcc_grant"), h) end, debug.traceback)
		_G.hs = saved
		if not ok then error(err, 0) end
	end)
end

local function register_requests()
	helpers.it("reads only a non-empty string identifier", function()
		with_tcc(function(Tcc)
			helpers.assert_eq(table.pack(Tcc.bundle_id()), { n = 1, OWN })
			local refusal = { nil, "hs.processInfo.bundleID is unavailable" }
			for _, info in ipairs({ false, {}, { bundleID = "" }, { bundleID = 4 } }) do
				_G.hs = { processInfo = info }
				helpers.assert_eq({ Tcc.bundle_id() }, refusal)
			end
			_G.hs = nil
			helpers.assert_eq({ Tcc.bundle_id() }, refusal)
		end)
	end)

	helpers.it("refuses a caller bug before spawning, blamed on the caller", function()
		with_tcc(function(Tcc, h)
			local done = function() end
			for _, case in ipairs({
				{ function() Tcc.reset("Camera", OWN, done) end, ": tcc_grant.reset: unsupported service Camera" },
				{ function() Tcc.reset("Accessibility", "", done) end, ": tcc_grant.reset: bundle_id must be a non-empty string" },
				{ function() Tcc.reset("Accessibility", 5, done) end, ": tcc_grant.reset: bundle_id must be a non-empty string" },
				{ function() Tcc.reset("Accessibility", OWN, nil) end, ": tcc_grant.reset: on_done must be a function" },
			}) do
				local err = Log.raised(case[1])
				helpers.assert_contains(err, case[2])
				helpers.assert_contains(err, "test_tcc_grant_mutation.lua:")
			end
			helpers.assert_eq(h.spawns, {})
		end)
	end)

	helpers.it("refuses another application's identifier, or any without its own", function()
		local refusal = "error|" .. TAG .. "|Refusing to reset a privacy grant outside this process's bundle identity."
		with_tcc(function(Tcc, h)
			helpers.assert_eq(Tcc.reset("Accessibility", "org.other", h.on_done), false)
			_G.hs = {}
			helpers.assert_eq(Tcc.reset("Accessibility", OWN, h.on_done), false)
			helpers.assert_eq(h.spawns, {})
			helpers.assert_eq(h.lines, { refusal, refusal })
		end)
	end)

	helpers.it("runs tccutil for the service and reports a clean exit", function()
		for _, service in ipairs({ "Accessibility", "ScreenCapture" }) do
			with_tcc(function(Tcc, h)
				helpers.assert_eq(Tcc.reset(service, OWN, h.on_done), true)
				helpers.assert_eq(h.spawns,
					{ { executable = "/usr/bin/tccutil", args = { "reset", service, OWN } } })
				h.done(0, "", "")
				helpers.assert_eq(h.results, { { n = 1, true } })
			end)
		end
	end)

	helpers.it("reports the exit with standard error, or standard output when it is silent", function()
		with_tcc(function(Tcc, h)
			Tcc.reset("Accessibility", OWN, h.on_done)
			h.done(70, "out text", "err text")
			h.done(1, "out text", "")
			helpers.assert_eq(h.results, {
				{ n = 2, false, "tccutil exited with 70: err text" },
				{ n = 2, false, "tccutil exited with 1: out text" },
			})
		end)
	end)
end

local function register_refused_starts()
	helpers.it("answers false for a refused start that has settled", function()
		with_tcc(function(Tcc, h)
			h.started, h.settled = "yes", true
			helpers.assert_eq(Tcc.reset("Accessibility", OWN, h.on_done), false)
			helpers.assert_nil(h.on_settled)
			helpers.assert_eq(h.results, {})
		end)
	end)

	helpers.it("keeps the gate closed until an unsettled refused start settles", function()
		with_tcc(function(Tcc, h)
			h.started = false
			helpers.assert_eq(Tcc.reset("Accessibility", OWN, h.on_done), true)
			helpers.assert_eq(h.results, {})
			h.on_settled()
			helpers.assert_eq(h.results, { { n = 2, false, "tccutil start was refused after an unsettled launch" } })
			helpers.assert_eq(h.lines, {})
		end)
	end)

	helpers.it("says when the unsettled process cannot be observed, still holding the gate", function()
		with_tcc(function(Tcc, h)
			h.started, h.registered = false, "yes"
			helpers.assert_eq(Tcc.reset("Accessibility", OWN, h.on_done), true)
			helpers.assert_eq(h.lines, { "error|" .. TAG
				.. "|Could not observe the unsettled tccutil process; retaining the permission gate." })
		end)
	end)
end

helpers.describe("TCC grant adapter: exact behaviour", function()
	register_requests()
	register_refused_starts()
end)
