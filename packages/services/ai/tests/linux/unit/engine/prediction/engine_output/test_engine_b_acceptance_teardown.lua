--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_acceptance_teardown.lua

--- ==============================================================================
--- MODULE: Engine Offers, What An Acceptance Ends
--- DESCRIPTION:
--- Accepting ends every request of the engine, the one its own teardown starts
--- included, and an offer the user accepted is never reported as dismissed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local with_engine, accept = World.with_engine, World.accept

local TEXT = "Bonjour "
local EDITOR = { app_id = "editor" }
local PACED = { prefs = { ["llm.trigger.min_request_interval_ms"] = 5000, ["llm.trigger.after_hotstring"] = true,
	["llm.profiles.num_predictions"] = 1 } }

--- Asks for one prediction the backend answers at once.
local function offer_now(world, text)
	world.on_chat = function(on_done) on_done(text); return true end
	world.engine.predict(TEXT, { app_id = "editor", explicit = true })
	world.on_chat = nil
	helpers.assert_eq(#world.engine.get_suggestions(), 1, "the fixture's offer")
end

helpers.describe("engine offers: what an acceptance ends", function()
	helpers.it("ends the held request that stopping its timer started", function()
		with_engine(PACED, function(world)
			local start_another = nil
			local real = world.scheduler.cancel
			world.scheduler.cancel = function(handle)
				local run = start_another
				start_another = nil
				if run then run() end
				return real(handle)
			end
			offer_now(world, "tout le monde")
			local hide = world.overlay.hide
			world.overlay.hide = function()
				world.overlay.hide = hide
				hide()
				offer_now(world, "à vous tous ici")
				return true
			end
			-- The dismissed offer brings another, and the expiry still arms its own timer
			helpers.assert_eq(world.engine.on_hotstring_expired(TEXT, EDITOR), true)
			local sent = #world.chats
			start_another = function() world.engine.predict(TEXT, EDITOR) end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq({ #world.applied, world.scheduler.activeCount() }, { 1, 0 })
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.chats, sent, "nothing is asked once the user accepted")
			helpers.assert_eq(world.engine.note_user_activity("pointer"), false)
		end)
	end)

	helpers.it("reports no dismissal of what was accepted", function()
		with_engine(nil, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.dismissed, {})
		end)
	end)
end)
