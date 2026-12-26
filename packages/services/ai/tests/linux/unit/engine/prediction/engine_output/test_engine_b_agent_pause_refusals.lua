--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_pause_refusals.lua

--- ==============================================================================
--- MODULE: Engine Agent, Why A Pause Led To Nothing
--- DESCRIPTION:
--- The automatic agent offers nothing on its own account, so each way a pause
--- ends without an offer is explained in the log, and an answer delivered a
--- second time is ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local with_engine, SENTENCE, TRIAGE, MAIL = World.with_engine, World.SENTENCE, World.TRIAGE, World.MAIL

local AUTO = { mode = "auto" }

--- Types the shared sentence and lets the agent's pause elapse.
local function pause_after_sentence(world)
	world.type(SENTENCE)
	world.pause()
end





-- ====================================
-- ====================================
-- ======= 1/ Nothing Was Asked =======
-- ====================================
-- ====================================

helpers.describe("engine agent: a pause that asks nothing says why", function()
	helpers.it("names an excluded application", function()
		with_engine(AUTO, function(world)
			world.excluded.mailer = true
			pause_after_sentence(world)
			helpers.assert_eq(#world.system1.chats, 0)
			helpers.assert_true(world.logged("debug: Agent triage skipped: the application is excluded."))
		end)
	end)

	helpers.it("names a secure field", function()
		with_engine(AUTO, function(world)
			world.type(SENTENCE)
			world.private = true
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0)
			helpers.assert_true(world.logged("debug: Agent triage suppressed: secure field or excluded context."))
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Nothing To Offer =======
-- ===================================
-- ===================================

helpers.describe("engine agent: a triage that offers nothing says why", function()
	helpers.it("gives the probability and the threshold it stayed under", function()
		with_engine(AUTO, function(world)
			world.threshold = 0.9
			pause_after_sentence(world)
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_true(world.logged("info: Agent triage: mail at 0.80, below 0.90."))
		end)
	end)

	helpers.it("says that typing superseded it", function()
		with_engine(AUTO, function(world)
			pause_after_sentence(world)
			world.type(SENTENCE .. " soir")
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_true(world.logged("info: Agent triage ignored: typing superseded it."))
		end)
	end)

	helpers.it("says that typing superseded System 2's answer", function()
		with_engine(AUTO, function(world)
			World.reach_system2(world)
			world.type(SENTENCE .. " soir")
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_true(world.logged("info: Agent answer ignored: typing superseded it."))
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
		end)
	end)

	helpers.it("says that the answer holds no action", function()
		with_engine(AUTO, function(world)
			World.reach_system2(world)
			world.system2.chats[1].on_done("ACTIONS: []")
			helpers.assert_true(world.logged("info: Agent answer holds no action."))
		end)
	end)
end)





-- ================================================
-- ================================================
-- ======= 3/ An Answer Delivered Once More =======
-- ================================================
-- ================================================

helpers.describe("engine agent: an answer delivered a second time is ignored", function()
	helpers.it("asks System 2 once for one triage", function()
		with_engine(AUTO, function(world)
			pause_after_sentence(world)
			world.system1.chats[1].on_done(TRIAGE)
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 1)
			helpers.assert_eq(#world.thresholds, 1)
		end)
	end)

	helpers.it("does not offer the actions again", function()
		with_engine(AUTO, function(world)
			World.reach_system2(world)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
			world.engine.dismiss()
			world.shown = nil
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_nil(world.shown)
		end)
	end)
end)
