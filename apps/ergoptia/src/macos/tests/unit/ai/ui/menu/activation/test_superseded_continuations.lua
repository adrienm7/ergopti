--- tests/unit/ai/ui/menu/activation/test_superseded_continuations.lua

--- ==============================================================================
--- MODULE: LLM Activation Superseded Continuations
--- DESCRIPTION:
--- What an activation does with a refused second click, a missing task join and a requirement check that has to be run again.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_activation = require("tests.support.ai.activation_fixture")

local GOOD = { ok = true, status = 200, body = '{"version":"0.17.1"}' }

--- The requirement manager of the loaded menu.
--- @return table models
local function models() return require("ai.ui.menu.models.manager").new() end





-- ===========================================
-- ===========================================
-- ======= 1/ Superseded Continuations =======
-- ===========================================
-- ===========================================

helpers.describe("LLM activation superseded continuations", function()
	helpers.it("revokes the pending admission even when its request cannot be cancelled", function()
		local options = { version_deferred = true }
		with_activation("ollama", { true }, options, function(action, state, calls)
			helpers.assert_eq(action(), true)
			options.version_cancel_mode = "false"
			helpers.assert_eq(action(), false, "the request still owns the probe")
			calls.version_callback(GOOD)
			helpers.assert_eq(state.llm_enabled, false, "the older click was superseded")
			helpers.assert_eq(calls.saves, 0)
			helpers.assert_eq(calls.requirements, 0)
		end)
	end)

	helpers.it("replays nothing for an activation a refused switch off superseded", function()
		local options = {}
		with_activation("ollama", { true }, options, function(action, _, calls)
			helpers.assert_eq(action(), true)
			options.version_cancel_mode = "false"
			helpers.assert_eq(action(), false, "the switch off could not join the probe")
			options.version_cancel_mode = "true"
			models().pause_requirements = function() return true, true end
			local owner = calls.pause_owners.llm_activation
			helpers.assert_eq(owner.pause(), true)
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 1)
		end)
	end)

	helpers.it("keeps the pause refused while the requirement tasks cannot be joined", function()
		with_activation("ollama", { true }, nil, function(action, _, calls)
			helpers.assert_eq(action(), true)
			local owner, manager = calls.pause_owners.llm_activation, models()
			local join = manager.pause_requirements
			manager.pause_requirements = nil
			helpers.assert_eq(owner.pause(), false)
			helpers.assert_eq(owner.resume(), false, "an unjoined task blocks the resume")
			manager.pause_requirements = join
			helpers.assert_eq(owner.pause(), true)
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 1, "a join that never ran revoked no task")
		end)
	end)

	helpers.it("runs a stale requirement check once more, then leaves it alone", function()
		with_activation("ollama", { true }, nil, function(action, _, calls)
			helpers.assert_eq(action(), true)
			local owner = calls.pause_owners.llm_activation
			helpers.assert_eq(calls.requirements_fail("stale"), true)
			helpers.assert_eq(owner.pause(), true)
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 2)
			helpers.assert_eq(owner.pause(), true)
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 2, "the stale result was consumed")
		end)
	end)

	helpers.it("replays a check refused under a pause exactly once", function()
		with_activation("ollama", { true }, nil, function(action, _, calls)
			local manager = models()
			local check = manager.check_requirements
			manager.check_requirements = function()
				calls.set_paused(true)
				return false
			end
			helpers.assert_eq(action(), true)
			manager.check_requirements = check
			calls.set_paused(false)
			local owner = calls.pause_owners.llm_activation
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 1)
			helpers.assert_eq(owner.resume(), true)
			helpers.assert_eq(calls.requirements, 1, "the replay is no longer owed")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Health Indicator =======
-- ===================================
-- ===================================

local with_root = require("tests.support.ai.ui.menu.root_world")

helpers.describe("AI menu health display after a switch", function()
	helpers.it("forgets the local server's answer once the backend changes", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			world.build()
			world.last("http.get")[3](200)
			helpers.assert_eq(world.build().label, "menu.llm.title 🟡")
			world.menu.reset_llm_health_status()
			world.state.llm_backend = "api"
			helpers.assert_eq(world.build().label, "menu.llm.title 🔴")
		end)
	end)
end)
