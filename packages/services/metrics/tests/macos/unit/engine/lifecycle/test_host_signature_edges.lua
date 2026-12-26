--- tests/unit/metrics/engine/lifecycle/test_host_signature_edges.lua

--- ==============================================================================
--- MODULE: Host Signature Probe Edges
--- DESCRIPTION:
--- The bound that cannot be armed, a raising waiter, the exact accepted length
--- and what cancel keeps.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"metrics.engine.capture.host_signature", "core.logger.engine.logger",
	"core.process.adapters.shell_runner", "core.timing.engine.deferred_work",
}

local function line(uuid) return '  "IOPlatformUUID" = "' .. uuid .. '"' end

local function with_probe(armed, run)
	helpers.with_fresh_modules(OWNERS, function()
		local env = { runs = {}, delays = {} }
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.process.adapters.shell_runner"] = {
			run = function(_, _, done) env.runs[#env.runs + 1] = done; return true, {} end,
		}
		package.loaded["core.timing.engine.deferred_work"] = {
			after = function(delay, callback)
				env.delays[#env.delays + 1] = delay
				env.expire = callback
				return armed
			end,
		}
		run(require("metrics.engine.capture.host_signature"), env)
	end)
end

helpers.describe("host signature probe edges", function()
	helpers.it("accepts eight characters and refuses seven", function()
		with_probe(true, function(module)
			helpers.assert_eq(module.parse(line("ABCDEFGH")), "ABCDEFGH")
			helpers.assert_nil(module.parse(line("ABCDEFG")))
			helpers.assert_eq(module.parse(line("ABCD EFGH")), "ABCDEFGH")
		end)
	end)

	helpers.it("spawns nothing when the bound cannot be armed", function()
		with_probe(false, function(module, env)
			helpers.assert_eq(module.prefetch(function() error("the caller proceeds itself") end), true)
			helpers.assert_eq(module.status(), "failed")
			helpers.assert_eq(#env.runs, 0)
		end)
	end)

	helpers.it("wakes the remaining waiters after one raises, each once", function()
		with_probe(true, function(module, env)
			local woken = 0
			module.prefetch(function() error("injected waiter failure") end)
			module.prefetch(function() woken = woken + 1 end)
			helpers.assert_eq(env.delays, { 3.0 })
			env.runs[1](true, line("ABCDEFGH"))
			env.runs[1](true, line("OTHERUUID"))
			helpers.assert_eq(woken, 1)
			helpers.assert_eq(module.value(), "ABCDEFGH")
		end)
	end)

	helpers.it("keeps a settled value through cancel and probes again after a cancel", function()
		with_probe(true, function(module, env)
			helpers.assert_eq(pcall(module.prefetch, true), false)
			module.prefetch()
			module.cancel()
			helpers.assert_eq(module.status(), "idle")
			module.prefetch()
			env.runs[1](true, line("STALEUUID"))
			helpers.assert_eq(module.status(), "pending")
			env.runs[2](true, line("ABCDEFGH"))
			module.cancel()
			helpers.assert_eq(module.status(), "resolved")
			helpers.assert_eq(module.value(), "ABCDEFGH")
		end)
	end)
end)
