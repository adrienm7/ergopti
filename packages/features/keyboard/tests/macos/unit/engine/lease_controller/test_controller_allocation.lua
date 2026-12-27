--- tests/unit/keyboard/engine/lease_controller/test_controller_allocation.lua

--- ==============================================================================
--- MODULE: Lease Controller Token Allocation
--- DESCRIPTION:
--- When a fresh lease token may be allocated, how each refusal is reported, and
--- which generation the public status names while older ones are being fenced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")
local A, B, C, D = Rig.TOKENS.A, Rig.TOKENS.B, Rig.TOKENS.C, Rig.TOKENS.D
local CONTROLLER = "keyboard.adapters.karabiner.lease_controller"





helpers.describe("lease controller token allocation", function()
	helpers.it("refuses to allocate without the host's UUID function", function()
		for _, host in ipairs({ "host", {}, { uuid = A } }) do
			Rig.run(function(rig)
				rig.host = host
				rig:load().init()
				rig:forget()
				rig:call("token")
				rig:status()
				rig:expect("a host without uuid() allocates nothing", {
					"error | Cannot allocate lease token — host UUID",
					"token = nil",
					"status failed phase=failed",
				})
			end)
		end
	end)

	helpers.it("refuses to allocate outside Hammerspoon", function()
		Rig.run(function(rig)
			_G.hs, package.loaded[CONTROLLER] = nil, nil
			rig.controller = require(CONTROLLER)
			rig.controller.init()
			rig:forget()
			rig:call("token")
			rig:expect("no hs global, no token", {
				"error | Cannot allocate lease token — host UUID",
				"token = nil",
			})
		end)
	end)

	helpers.it("gives up after eight unusable identifiers and reports the last reason", function()
		for _, case in ipairs({
			{ "raise", "attempts — port raised" },
			{ "not a uuid", "got not a uuid" },
			{ 42, "got 42" },
			{ "nothing", "got nil" },
			{ B, "repeated an already published token" },
		}) do
			Rig.run(function(rig, controller)
				rig.store[Rig.LEDGER_KEY] = { B }
				local asked = 0
				rig.host.uuid = function()
					asked = asked + 1
					if case[1] == "raise" then error("port raised", 0) end
					if case[1] == "nothing" then return nil end
					return case[1]
				end
				controller.init(rig:client("phase"))
				rig:forget()
				rig:call("token")
				rig:expect("eight unusable identifiers", { "error | 8 | " .. case[2], "token = nil" })
				helpers.assert_eq(asked, 8)
				rig:status()
				rig:expect("the failed allocation is the public phase", { "status failed phase=failed" })
			end)
		end
	end)

	helpers.it("uses the first usable identifier among the refused ones", function()
		Rig.run(function(rig, controller)
			rig.store[Rig.LEDGER_KEY] = { B }
			rig.uuids = { "raise", "short", B, B, B, B, B, "00112233-4455-6677-8899-AABBCCDDEEFF" }
			controller.init()
			rig:forget()
			rig:call("token")
			rig:expect("the eighth identifier is normalized and used", {
				"evidence | fresh | first-generation | 0 | 2",
				"debug | A",
				"token = A",
			})
			helpers.assert_true(helpers.deep_equal(rig.store[Rig.LEDGER_KEY], { B, A }))
		end)
	end)
end)





helpers.describe("lease controller token persistence", function()
	helpers.it("publishes no token it could not prove persisted", function()
		local function stored(value)
			return function(rig)
				rig.write_answers = { function() rig.store[Rig.LEDGER_KEY] = value; return "written" end }
			end
		end
		for _, case in ipairs({
			{ "the write is refused", function(rig) rig.write_answers = { false } end },
			{ "the write answers another value", stored({ A }) },
			{ "the read back is refused", function(rig) rig.read_answers = { false } end },
			{ "the read back is no table", function(rig)
				rig.write_answers = { function() return true end }
				local reads = package.loaded["core.fs.adapters.storage"]
				reads.read_exact = function() return true, A end
			end },
			{ "the read back lacks the token", function()
				package.loaded["core.fs.adapters.storage"].read_exact = function() return true, { B, C } end
			end },
		}) do
			Rig.run_ready(function(rig, controller)
				case[2](rig)
				rig:call("start", rig:client("started"))
				rig:expect(case[1], {
					"error | A", "lease.start -> started false token-allocation-failed", "start = false",
				})
				helpers.assert_eq(controller.status(), "failed", case[1])
			end)
		end
	end)

	helpers.it("spends a refused token's identifier only when it was persisted", function()
		Rig.run_ready(function(rig, controller)
			rig.uuids = { A, A }
			rig.write_answers = { false }
			helpers.assert_nil(controller.token())
			helpers.assert_eq(controller.token(), A, "a token never stored was never published")
			helpers.assert_true(helpers.deep_equal(rig.store[Rig.LEDGER_KEY], { A }))
		end)
	end)

	helpers.it("records why each new generation needs a new token", function()
		Rig.run_ready(function(rig, controller)
			rig:call("token")
			rig:call("stop", "replaced")
			rig:call("token")
			rig:expect("a stopped generation leaves its tombstone", {
				"evidence | fresh | first-generation | 0 | 1",
				"lease.phase -> phase prepared A",
				"debug | A",
				"token = A",
				"lease.phase -> phase stopping A",
				"info | A | replaced",
				"lease.phase -> phase idle nil",
				"stop = true",
				"evidence | fresh | tombstone-monotone | 0 | 2",
				"lease.phase -> phase prepared B",
				"debug | B",
				"token = B",
			})
			controller.start()
			controller.stop("replaced again")
			rig:forget()
			rig:call("token")
			rig:expect("a generation still stopping is an unaccounted writer", {
				"evidence | fresh | writers-unaccounted | 1 | 3",
				"lease.phase -> phase prepared C",
				"debug | C",
				"token = C",
			})
		end)
	end)
end)





helpers.describe("lease controller public status", function()
	helpers.it("answers every field of an idle controller", function()
		Rig.run_ready(function(_, controller)
			local phase, snapshot = controller.status()
			helpers.assert_eq(phase, "idle")
			helpers.assert_true(helpers.deep_equal(snapshot,
				{ phase = "idle", fallback_exhausted = false, activation_blocked = false }))
			controller.token()
			phase, snapshot = controller.status()
			helpers.assert_eq(phase, "prepared")
			helpers.assert_true(helpers.deep_equal(snapshot, {
				phase = "prepared", token = A, mode = "ergopti_mode_" .. A, revoked = "ergopti_revoked_" .. A,
				fallback_exhausted = false, activation_blocked = false,
			}))
		end)
	end)

	helpers.it("names the lowest retiring token whatever the order of the stops", function()
		for _, order in ipairs({ { A, B, C, D }, { D, C, B, A }, { B, D, A, C }, { C, A, D, B } }) do
			Rig.run_ready(function(rig, controller)
				rig.uuids = { order[1], order[2], order[3], order[4] }
				for _ = 1, 4 do
					controller.start()
					controller.stop()
				end
				local expected = { [A] = C, [C] = D, [D] = B }
				local token = A
				while token do
					local phase, snapshot = controller.status()
					helpers.assert_eq(phase, "stopping")
					helpers.assert_eq(snapshot.token, token)
					for index = 1, 4 do
						if order[index] == token then rig.tasks[index].out("STOPPED\n") end
					end
					token = expected[token]
				end
				helpers.assert_eq(controller.status(), "idle")
			end)
		end
	end)

	helpers.it("reports fencing while any retiring generation failed", function()
		for _, failed in ipairs({ 1, 2, 3 }) do
			Rig.run_ready(function(rig, controller)
				for index = 1, 3 do
					controller.start()
					if index == failed then rig.input_answers = { false } end
					controller.stop()
				end
				helpers.assert_eq(controller.status(), "fencing", "failed stop " .. failed)
				rig:forget()
				rig:call("token")
				rig:expect("a replacement waits for the failed one's fence", {
					"error | Cannot allocate a replacement lease while failed",
					"token = nil",
				})
			end)
		end
	end)
end)
