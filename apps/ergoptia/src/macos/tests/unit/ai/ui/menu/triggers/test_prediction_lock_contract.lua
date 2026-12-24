--- tests/unit/ai/ui/menu/triggers/test_prediction_lock_contract.lua

--- ==============================================================================
--- MODULE: Prediction Lock Contract
--- DESCRIPTION:
--- States which runtime gate writes each lease operation performs, under which
--- label a failing port is reported, and which results refuse the operation.
--- The overlapping lease and rollback scenarios live with the pause owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")

local SNAPSHOT = "Prediction-lock runtime snapshot"

--- Runs one scenario over a scripted runtime gate.
--- @param options table `enabled` (preference), `runtime` and `keymap` override.
--- @param body function Receives the registry and its fixture.
local function with_locks(options, body)
	helpers.with_fresh_modules({
		"core.logger.engine.logger", "ai.ui.menu.prediction_lock_registry",
	}, function()
		local logger, _, labels = Ports.recording_logger("menu_llm.prediction_locks")
		package.loaded["core.logger.engine.logger"] = logger
		local fixture = {
			state = {llm_enabled = options.enabled},
			runtime = options.runtime,
			writes = {},
			labels = labels,
		}
		local keymap = options.keymap or {
			get_llm_enabled = function()
				if fixture.runtime == "throw" then error("snapshot exploded", 0) end
				return fixture.runtime
			end,
			set_llm_enabled = function(enabled)
				fixture.writes[#fixture.writes + 1] = enabled
				if fixture.refusal ~= nil then return fixture.refusal end
				fixture.runtime = enabled
				return true
			end,
		}
		body(require("ai.ui.menu.prediction_lock_registry").new({
			state = fixture.state, keymap = keymap,
		}), fixture)
	end)
end

helpers.describe("prediction lock leases", function()
	helpers.it("closes an open gate once and restores it on the last release", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.scope_idle(), true)
			helpers.assert_eq(locks.held("model"), false)
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(locks.held("model"), true)
			helpers.assert_eq(locks.held("startup"), false)
			helpers.assert_eq(locks.scope_idle(), false)
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(locks.held("model"), false)
			helpers.assert_eq(locks.scope_idle(), true)
			helpers.assert_eq(fixture.writes, {false, true})
			helpers.assert_eq(fixture.labels, {
				SNAPSHOT, "Prediction-lock acquisition", "Prediction-lock final restoration",
			})
		end)
	end)

	helpers.it("replays the gate write when the same owner acquires again", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("model"), true)
			fixture.runtime = true
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(fixture.runtime, false)
			helpers.assert_eq(fixture.labels[3], "Prediction-lock reassertion")
			helpers.assert_eq(#fixture.labels, 3, "a reassertion does not read the gate")
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(locks.scope_idle(), true, "the repeated acquire added no second lease")
			helpers.assert_eq(fixture.writes, {false, false, true})
		end)
	end)

	helpers.it("writes nothing when the gate is already closed", function()
		with_locks({enabled = true, runtime = false}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(locks.ensure_locked("model"), true)
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(locks.held("model"), false)
			helpers.assert_eq(fixture.writes, {}, "a gate found closed is not opened by the release")
			helpers.assert_eq(fixture.labels, {SNAPSHOT, SNAPSHOT, SNAPSHOT})
		end)
	end)

	helpers.it("closes a gate opened under a lease that must not restore it", function()
		with_locks({enabled = true, runtime = false}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("model"), true)
			fixture.runtime = true
			fixture.refusal = false
			helpers.assert_eq(locks.release("model"), false)
			helpers.assert_eq(locks.held("model"), true)
			fixture.refusal = nil
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(fixture.runtime, false)
			helpers.assert_eq(fixture.labels[#fixture.labels], "Prediction-lock non-restoring settlement")
		end)
	end)

	helpers.it("remembers the first owner's gate, not the one a later owner finds", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("startup"), true)
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(fixture.writes, {false})
			helpers.assert_eq(locks.release("startup"), true)
			helpers.assert_eq(locks.scope_idle(), false)
			helpers.assert_eq(fixture.writes, {false}, "a closed gate needs no write before the last release")
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(fixture.writes, {false, true})
		end)
	end)
end)

helpers.describe("prediction lock leases, part 2", function()
	helpers.it("forgets the restoration once every lease settled", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("startup"), true)
			helpers.assert_eq(locks.release("startup"), true)
			fixture.runtime = false
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(fixture.runtime, false)
		end)
	end)

	helpers.it("keeps a lease whose gate cannot be proven closed under overlapping owners", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("startup"), true)
			helpers.assert_eq(locks.acquire("model"), true)
			fixture.runtime = "unknown"
			helpers.assert_eq(locks.release("model"), false)
			helpers.assert_eq(locks.held("model"), true)
			fixture.runtime, fixture.refusal = true, false
			helpers.assert_eq(locks.release("model"), false)
			helpers.assert_eq(locks.held("model"), true)
			helpers.assert_eq(fixture.labels[#fixture.labels], "Prediction-lock non-final settlement")
			fixture.refusal = nil
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(locks.held("model"), false)
			helpers.assert_eq(locks.held("startup"), true)
			helpers.assert_eq(fixture.runtime, false)
		end)
	end)

	helpers.it("closes the gate on the last release when the preference is off", function()
		with_locks({enabled = false, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(locks.release("model"), true)
			helpers.assert_eq(fixture.writes, {false, false})
			helpers.assert_eq(fixture.labels[3], "Prediction-lock disabled-preference settlement")
		end)
	end)

	helpers.it("refuses a gate snapshot that raises or is not a boolean", function()
		for _, unreadable in ipairs({"throw", "yes"}) do
			with_locks({enabled = true, runtime = unreadable}, function(locks, fixture)
				helpers.assert_eq(locks.acquire("model"), false)
				helpers.assert_eq(locks.held("model"), false)
				helpers.assert_eq(locks.scope_idle(), true)
				fixture.runtime = false
				helpers.assert_eq(locks.acquire("model"), true)
				fixture.runtime = unreadable
				helpers.assert_eq(locks.ensure_locked("model"), false)
				helpers.assert_eq(locks.release("model"), false)
				helpers.assert_eq(locks.held("model"), true)
				helpers.assert_eq(fixture.writes, {})
			end)
		end
	end)

	helpers.it("locks through ensure_locked with or without a prior lease", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.ensure_locked("model"), true)
			helpers.assert_eq(locks.held("model"), true)
			fixture.runtime = true
			helpers.assert_eq(locks.ensure_locked("model"), true)
			helpers.assert_eq(fixture.runtime, false)
			helpers.assert_eq(fixture.labels, {
				SNAPSHOT, "Prediction-lock acquisition", SNAPSHOT, "Prediction-lock rollback",
			})
			fixture.runtime, fixture.refusal = true, false
			helpers.assert_eq(locks.ensure_locked("model"), false)
		end)
	end)
end)

helpers.describe("prediction lock leases, part 3", function()
	helpers.it("treats a missing owner as nothing to lock and nothing to release", function()
		with_locks({enabled = true, runtime = true}, function(locks, fixture)
			helpers.assert_eq(locks.acquire(nil), false)
			helpers.assert_eq(locks.ensure_locked(nil), false)
			helpers.assert_eq(locks.held(nil), false)
			helpers.assert_eq(locks.release(nil), true)
			helpers.assert_eq(locks.release("stranger"), true)
			helpers.assert_eq(locks.scope_idle(), true)
			helpers.assert_eq(fixture.labels, {})
		end)
	end)
end)

helpers.describe("prediction preference settlement", function()
	helpers.it("writes the preference itself only when no lease is held", function()
		with_locks({enabled = true, runtime = false}, function(locks, fixture)
			helpers.assert_eq(locks.apply_preference(true), true)
			helpers.assert_eq(locks.apply_preference(false), true)
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(locks.apply_preference(true), true)
			helpers.assert_eq(fixture.writes, {true, false, false})
			helpers.assert_eq(fixture.labels, {
				"Prediction preference settlement", "Prediction preference settlement", SNAPSHOT,
				"Prediction-lock preference settlement",
			})
		end)
	end)

	helpers.it("refuses a preference that is not a boolean", function()
		with_locks({enabled = true, runtime = false}, function(locks, fixture)
			helpers.assert_eq(locks.apply_preference("on"), false)
			helpers.assert_eq(locks.apply_preference(nil), false)
			helpers.assert_eq(fixture.writes, {})
		end)
	end)

	helpers.it("accepts only literal true from the gate writer", function()
		with_locks({enabled = true, runtime = false}, function(locks, fixture)
			fixture.refusal = "done"
			helpers.assert_eq(locks.apply_preference(true), false)
		end)
	end)
end)

helpers.describe("prediction locks over missing ports", function()
	helpers.it("reads the preference when the gate reader is absent", function()
		local writes = {}
		with_locks({enabled = true, keymap = {
			set_llm_enabled = function(enabled) writes[#writes + 1] = enabled; return true end,
		}}, function(locks, fixture)
			helpers.assert_eq(locks.acquire("startup"), true)
			helpers.assert_eq(writes, {false})
			fixture.state.llm_enabled = false
			helpers.assert_eq(locks.acquire("model"), true)
			helpers.assert_eq(writes, {false}, "a preference already off needs no write")
		end)
	end)

	helpers.it("settles nothing without a gate writer, whatever the context holds", function()
		with_locks({}, function(_, fixture)
			local module = require("ai.ui.menu.prediction_lock_registry")
			for _, context in ipairs({7, {}, {state = 7, keymap = 7}}) do
				local locks = module.new(context)
				helpers.assert_eq(locks.apply_preference(false), false)
				helpers.assert_eq(locks.acquire("model"), true)
				helpers.assert_eq(locks.release("model"), false)
				helpers.assert_eq(locks.held("model"), true)
				helpers.assert_eq(fixture.labels, {}, "an absent writer is not reported as a raising callback")
			end
		end)
	end)
end)
