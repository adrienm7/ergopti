--- tests/unit/keyboard/engine/regeneration/test_no_lease_after_stop.lua

--- ==============================================================================
--- MODULE: No Lease After A Stop
--- DESCRIPTION:
--- Once a quit, an explicit stop or a disable was accepted,
--- what was still waiting must start nothing, bind nothing, prepare nothing and
--- leave no caller unanswered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

--- Runs a regeneration that waits for the processes of Ergopti's own runtime.
--- @param body function Receives (remap, peers_ready, starts, calls).
local function with_waiting_peers(body)
	Fixture.with_remap(nil, function(remap, calls, ports)
		local waiting, starts = nil, { count = 0 }
		remap._owned.paths = { RUNTIME_OWNED = "shared" }
		remap._owned.owner = {
			admitted = function() return true end,
			ensure_peers = function(on_ready) waiting = on_ready; return true end,
		}
		ports.generator.deploy_owned_config = function() return true, "ok" end
		-- The controller prepares a fresh generation when none is left.
		ports.lease.start_paused = function() starts.count = starts.count + 1; return true end
		ports.lease.unregister_guardian = function(on_done) on_done(true, "unregistered"); return true end
		helpers.assert_eq(remap.regenerate(), true)
		body(remap, function() waiting(true, "ready") end, starts, calls)
	end)
end

helpers.describe("a runtime that becomes ready too late", function()
	for _, case in ipairs({
		{ "a quit", function(remap) return remap.revoke("quit") end },
		{ "an explicit stop", function(remap) return remap.stop_lease() end },
		{ "a disable", function(remap) return remap.set_enabled(false) end },
	}) do
		helpers.it("starts no lease after " .. case[1], function()
			with_waiting_peers(function(remap, peers_ready, starts, calls)
				helpers.assert_eq(case[2](remap), true)
				helpers.assert_eq(calls.phase, "idle")
				peers_ready()
				helpers.assert_eq(starts.count, 0)
				helpers.assert_eq(calls.log_count("error", "lease preparation failed"), 0, "a stop is no failure")
			end)
		end)
	end
end)

helpers.describe("a regeneration that a quit reached", function()
	--- Quits inside the read of the virtual keyboard choice.
	local function quit_during_resolution(remap, finish)
		remap.set_virtual_keyboard_source(function()
			helpers.assert_eq(finish(), true)
			return "auto"
		end)
		helpers.assert_eq(remap.regenerate(), false)
	end

	helpers.it("prepares no generation the teardown then refuses", function()
		Fixture.with_remap(nil, function(remap, calls)
			quit_during_resolution(remap, function() return remap.revoke("quit") end)
			helpers.assert_eq(calls.phase, "idle")
			helpers.assert_eq(remap.teardown_local(), true)
		end)
	end)

	helpers.it("binds no key that relays actions", function()
		Fixture.with_remap(nil, function(remap)
			local name, syncs = "keyboard.engine.runtime.relayed_actions", 0
			package.loaded[name] = {
				provide = function() end, wanted = function() return true end,
				sync = function() syncs = syncs + 1; return true end,
				stop = function() return true end,
			}
			quit_during_resolution(remap, function() return remap.shutdown("quit") end)
			helpers.assert_eq(syncs, 0)
		end)
	end)

	helpers.it("builds nothing once a later input quits", function()
		Fixture.with_remap(nil, function(remap, calls)
			remap.set_script_chords_source(function()
				helpers.assert_eq(remap.shutdown("quit"), true)
				return { normal = {}, paused = {} }
			end)
			local on_done, answers = Fixture.recorder()
			helpers.assert_eq(remap.regenerate(on_done), false)
			helpers.assert_eq(#calls.builds, 0)
			Fixture.assert_answered(answers, false, "shutdown-in-progress")
		end)
	end)

	helpers.it("deploys nothing that was built during the quit", function()
		Fixture.with_remap(nil, function(remap, calls, ports)
			local build = ports.generator.build_karabiner_json
			ports.generator.build_karabiner_json = function(...)
				helpers.assert_eq(remap.shutdown("quit"), true)
				return build(...)
			end
			local on_done, answers = Fixture.recorder()
			helpers.assert_eq(remap.regenerate(on_done), false)
			helpers.assert_eq(#calls.deploy_tokens, 0)
			Fixture.assert_answered(answers, false, "shutdown-in-progress")
		end)
	end)

	helpers.it("answers its caller when the status query quits", function()
		Fixture.with_remap({ guardian_status = "ready" }, function(remap, _, ports)
			local healthy, on_done, answers = ports.lease.status, Fixture.recorder()
			ports.lease.status = function(...)
				ports.lease.status = healthy
				remap.shutdown("quit")
				return healthy(...)
			end
			helpers.assert_eq(remap.regenerate(on_done), false)
			Fixture.assert_answered(answers, false, "guardian-readiness-cancelled")
		end)
	end)
end)
