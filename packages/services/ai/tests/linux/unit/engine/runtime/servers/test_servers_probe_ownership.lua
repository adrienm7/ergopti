--- tests/unit/ai/engine/runtime/servers/test_servers_probe_ownership.lua

--- ==============================================================================
--- MODULE: Local Server Probe Ownership Tests
--- DESCRIPTION:
--- Proves when a probe counts, stays owned, waits for the previous transport or is
--- acknowledged as closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local run = World.run
local yes = World.yes
local models = World.models
local entry = World.entry
local probe = World.probe

helpers.describe("Local server probe ownership", function()
	helpers.it("an answer counts once, and only while its source, consent and target hold", function()
		local withdrawals = {
			source = function(_, world) world.source = {} end,
			consent = function(_, world) world.refused = true end,
			target = function(_, world) world.entries = { entry({ token = "k" }) } end,
			shutdown = function(Servers) Servers.shutdown() end,
			cancel = function(Servers) Servers.cancel() end,
		}
		for name, withdraw in pairs(withdrawals) do
			run(function(Servers, world)
				local call = probe(Servers, world, function() return not world.refused end)
				withdraw(Servers, world)
				call.finish(models("m"))
				helpers.assert_true((Servers.result("alpha") or {}).status ~= "up", name)
				if name == "source" then
					helpers.assert_eq(Servers.result("alpha").status, "down", "the refused answer is this source's verdict")
				end
			end)
		end
		run(function(Servers, world)
			local call = probe(Servers, world)
			call.finish(models("m"))
			call.callback(models("late"))
			helpers.assert_eq(Servers.result("alpha").models, { "m" })
		end)
	end)

	helpers.it("a probe whose turn comes after a change is never sent", function()
		for _, withdraw in ipairs({ function(_, world) world.source = {} end, function(_, world) world.refused = true end,
			function(_, world) world.entries = { entry({ token = "k" }) } end }) do
			run(function(Servers, world)
				Servers.rescan(function() return not world.refused end)
				world.scanned({ beta = { running = false } })
				withdraw(Servers, world)
				world.pump()
				helpers.assert_eq(#world.calls, 0)
				helpers.assert_eq(Servers.cancel(), true)
			end)
		end
	end)

	helpers.it("an address that cannot be called is a silent server and frees its slot", function()
		run(function(Servers, world)
			world.entries = { entry({ base_url = "not an address" }) }
			helpers.assert_nil(probe(Servers, world))
			helpers.assert_eq(Servers.result("alpha").status, "down")
			helpers.assert_eq(world.logged("error", ""), 0, "a bad address is no fault")
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)
end)

helpers.describe("Local server probe ownership (2)", function()
	helpers.it("a raising collaborator is reported, contained and leaves the sweep answered", function()
		run(function(Servers, world)
			world.normalize = function() error("address policy") end
			helpers.assert_nil(probe(Servers, world))
			helpers.assert_eq(world.logged("error", "acquisition raised"), 1)
			helpers.assert_eq(Servers.result("alpha").status, "down")
		end)
		run(function(Servers, world)
			local call = probe(Servers, world)
			world.clock_raises = true
			call.finish(models("m"))
			helpers.assert_eq(world.logged("error", "HTTP callback raised"), 1)
			world.clock_raises = false
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			world.during_capture = function() error("private file") end
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(world.logged("error", "rescan raised"), 1)
			world.during_capture = nil
			helpers.assert_eq(Servers.cancel(), true)
			helpers.assert_eq(Servers.rescan(yes), true)
		end)
	end)

	helpers.it("healthy sweeps, cancellations and pauses report no error", function()
		run(function(Servers, world)
			world.sweep(Servers, { ["9001"] = models("m") }, nil, function() end)
			Servers.rescan(yes)
			world.scanned()
			world.pump()
			Servers.cancel()
			Servers.pause()
			Servers.resume()
			helpers.assert_eq(world.logged("error", ""), 0)
			helpers.assert_eq(world.logged("warn", ""), 0)
		end)
	end)

	helpers.it("a successor whose sweep was replaced is not sent when the old transport closes", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			Servers.rescan(yes)
			world.scanned({ beta = { running = false } })
			world.pump()
			Servers.rescan(yes)
			world.scanned({ alpha = { running = false }, beta = { running = false } })
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 1, "the newest sweep found the server stopped")
		end)
	end)
end)

helpers.describe("Local server probe ownership (3)", function()
	helpers.it("a transport without its capabilities is unavailable and stays owned", function()
		local builds = { function() error("constructor") end, function() return nil end }
		for _, name in ipairs({ "is_settled", "on_settled", "cancel" }) do
			builds[#builds + 1] = function(call) call.operation[name] = nil; return call.operation end
		end
		for index, build in ipairs(builds) do
			run(function(Servers, world)
				world.during_get = build
				probe(Servers, world)
				helpers.assert_eq(Servers.result("alpha").status, "unavailable", "case " .. index)
				helpers.assert_eq(world.logged("error", "retained an uncertain HTTP owner"), 1)
				helpers.assert_eq(world.logged("error", ""), 1, "one fault, one line")
				helpers.assert_eq(Servers.cancel(), false, "case " .. index)
				world.during_get = nil
				probe(Servers, world)
				helpers.assert_eq(#world.calls, 1, "no second request beside an uncertain one")
			end)
		end
	end)

	helpers.it("an unobservable or refused transport is unavailable, cancelled or simply closed", function()
		for index, observe in ipairs({ function() error("observer") end, function() return false end }) do
			run(function(Servers, world)
				world.during_get = function(call) call.operation.on_settled = observe; return call.operation end
				local call = probe(Servers, world)
				helpers.assert_eq(Servers.result("alpha").status, "unavailable", "case " .. index)
				helpers.assert_eq(call.operation.cancels, 1)
				helpers.assert_eq(world.logged("error", "could not observe"), 1)
				helpers.assert_eq(Servers.cancel(), false)
				call.operation.settled = true
				helpers.assert_eq(Servers.cancel(), true)
			end)
		end
		run(function(Servers, world)
			world.during_get = function(call)
				call.operation.started, call.operation.settled = false, true
				call.callback(models("never sent"))
				return call.operation
			end
			local call = probe(Servers, world)
			helpers.assert_eq(Servers.result("alpha").status, "unavailable")
			helpers.assert_eq(world.logged("error", "dispatch was refused"), 1)
			world.during_get = nil
			probe(Servers, world)
			helpers.assert_eq(#world.calls, 2)
			helpers.assert_eq(call.operation.cancels, 0, "a closed refusal holds nothing to cancel")
		end)
	end)
end)

helpers.describe("Local server probe ownership (4)", function()
	helpers.it("an answer given before the transport is returned is replayed once it is owned", function()
		run(function(Servers, world)
			local before = {}
			world.during_get = function(call)
				call.callback(models("early"))
				before[1] = Servers.result("alpha") or "none"
				return call.operation
			end
			local call = probe(Servers, world)
			helpers.assert_eq(before, { "none" }, "not before the owner is known")
			helpers.assert_eq(world.logged("error", ""), 0)
			helpers.assert_eq(Servers.result("alpha").models, { "early" })
			helpers.assert_eq(Servers.cancel(), false, "its close is still awaited")
			call.operation.settled = true
			call.operation.observer()
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			local before = {}
			world.during_get = function(call)
				call.operation.on_settled = function(self, fn)
					call.callback(models("observing"))
					before[1] = Servers.result("alpha") or "none"
					self.observer = fn
					fn()
					return true
				end
				call.operation.settled = true
				return call.operation
			end
			probe(Servers, world)
			helpers.assert_eq(before, { "none" })
			helpers.assert_eq(Servers.result("alpha").models, { "observing" })
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a new sweep waits for the old transport's close, then probes once", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.scanned({ beta = { running = false } })
			world.pump()
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq(first.operation.cancels, 1)
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 2)
			first.operation.observer()
			helpers.assert_eq(#world.calls, 2, "the old close is spent")
			world.calls[2].finish(models("fresh"))
			helpers.assert_eq(done, { true })
			helpers.assert_eq(Servers.result("alpha").models, { "fresh" })
			helpers.assert_eq(Servers.cancel(), true)
		end)
		run(function(Servers, world)
			local first = probe(Servers, world)
			first.operation.settled = true
			probe(Servers, world)
			helpers.assert_eq(#world.calls, 2, "a transport already closed is replaced at once")
		end)
	end)
end)

helpers.describe("Local server probe ownership (5)", function()
	helpers.it("a changed view cancels the probes of the old one and drops their successors", function()
		run(function(Servers, world)
			local first = probe(Servers, world)
			Servers.rescan(yes)
			world.scanned({ beta = { running = false } })
			world.pump()
			world.source = {}
			Servers.order()
			helpers.assert_eq(first.operation.cancels, 2)
			first.operation.settled = true
			first.operation.observer()
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a consent lost while the request was being built cancels it", function()
		run(function(Servers, world)
			world.during_get = function(call) world.refused = true; return call.operation end
			local call = probe(Servers, world, function() return not world.refused end)
			helpers.assert_eq(call.operation.cancels, 1)
		end)
		run(function(Servers, world)
			local call = probe(Servers, world)
			helpers.assert_eq(call.operation.cancels, 0)
		end)
	end)

	helpers.it("a transport that raises or answers no boolean about its close stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Servers, world)
				world.during_get = function(call) call.operation.is_settled = observe; return call.operation end
				probe(Servers, world).callback(models("m"))
				helpers.assert_eq(Servers.result("alpha").status, "up")
				helpers.assert_eq(Servers.cancel(), false)
			end)
		end
	end)

	helpers.it("an observation that replaces itself while it answers proves no close", function()
		run(function(Servers, world)
			local call = probe(Servers, world)
			local observe = call.operation.is_settled
			call.operation.is_settled = nil
			helpers.assert_eq(Servers.cancel(), false)
			call.operation.is_settled = observe
			helpers.assert_eq(Servers.cancel(), false)
		end)
		run(function(Servers, world)
			world.during_get = function(call)
				call.operation.is_settled = function(self) self.is_settled = yes; return true end
				return call.operation
			end
			probe(Servers, world)
			helpers.assert_eq(Servers.cancel(), false)
		end)
	end)

	helpers.it("cancel cannot be acknowledged from inside the answer it interrupts", function()
		run(function(Servers, world)
			local during
			local call = probe(Servers, world, yes, function() during = Servers.cancel() end)
			call.operation.settled = true
			call.callback(models("m"))
			helpers.assert_eq(during, false)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)
end)
