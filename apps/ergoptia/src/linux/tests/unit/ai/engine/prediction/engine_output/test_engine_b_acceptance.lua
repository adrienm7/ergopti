--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_acceptance.lua

--- ==============================================================================
--- MODULE: Engine Offers, Acceptance
--- DESCRIPTION:
--- What accepting a prediction or a translation commits, reports and forgets,
--- and every loss of authority that must leave the text alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, WORDS, accept = World.with_engine, World.WORDS, World.accept
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine offers: accepting a prediction", function()
	helpers.it("types the chosen candidate, reports it and starts the next text after it", function()
		with_engine(nil, function(world)
			world.offer(3)
			local hides = world.hides
			helpers.assert_eq(accept(world, "2"), true)
			helpers.assert_eq(#world.applied, 1)
			local applied = world.applied[1]
			helpers.assert_eq(applied.candidate.to_type, WORDS[2])
			helpers.assert_eq(applied.context.app_id, "editor")
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(#world.outputs, 1)
			helpers.assert_eq(world.outputs[1].text, WORDS[2])
			local acceptance = world.outputs[1].acceptance
			helpers.assert_eq(acceptance.chosen_index, 2)
			helpers.assert_eq(table.concat(acceptance.all_predictions, "|"), table.concat(WORDS, "|"))
			helpers.assert_eq(acceptance.deletes, 2, "the typed trigger")
			helpers.assert_eq(world.replaced[1][1], 2)
			helpers.assert_eq(world.replaced[1][2], WORDS[2])
			helpers.assert_eq(world.text_resets[1][1], 2)
			helpers.assert_eq(world.text_resets[1][2], WORDS[2])
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(#world.dismissed, 0, "a taken offer is no dismissal")
			helpers.assert_eq(applied.current(), false, "its authority ended with it")
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.completed[1][1], false)
		end)
	end)

	helpers.it("an index that numbers no candidate accepts nothing", function()
		with_engine(nil, function(world)
			world.offer(1)
			for _, index in ipairs({ 0, 2, "x" }) do
				helpers.assert_eq(accept(world, index), false)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
			end
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(world.engine.accept(9), false, "without a completion callback")
			helpers.assert_eq(world.offered(), WORDS[1])
		end)
	end)

	helpers.it("a refused insertion keeps the offer and says why", function()
		local cases = {
			{ function() return false end, log = "error: Prediction acceptance failed: commit refused" },
			{ function() return nil end, log = "error: Prediction acceptance failed: commit refused" },
			{ function() error("no device") end, log = "no device" },
			{ function() return false, "dry_run" end, log = "debug: Prediction not inserted: dry-run mode.", quiet = true },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.offer(1)
				world.on_apply = case[1]
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_true(world.logged(case.log), "case " .. index)
				helpers.assert_eq(world.logged("Prediction acceptance failed"), not case.quiet)
				helpers.assert_eq(world.offered(), WORDS[1])
				helpers.assert_eq(#world.outputs + #world.replaced, 0)
			end)
		end
		with_engine({ init = { apply_prediction = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.offered(), WORDS[1])
			helpers.assert_eq(world.logged("acceptance failed"), false)
		end)
	end)
end)

helpers.describe("engine offers: accepting a prediction, part 2", function()
	helpers.it("a pause or an unreadable pause state refuses before any check", function()
		for index, change in ipairs({
			function(world) world.paused = true end, function(world) world.paused = nil end,
			function(world) world.on_pause_check = function() error("unreadable") end end,
		}) do
			with_engine(nil, function(world)
				world.offer(1)
				change(world)
				local checks = 0
				world.on_guard = function() checks = checks + 1 end
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(checks + #world.applied, 0)
				helpers.assert_eq(world.offered(), WORDS[1])
			end)
		end
	end)

	helpers.it("a private or changed field withdraws the offer instead of typing it", function()
		for index, change in ipairs({ function(world) world.private = true end, function(world) world.focus = "win-2" end,
			function(world) world.focus = "" end }) do
			with_engine(nil, function(world)
				world.offer(1)
				change(world)
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.applied, 0)
				helpers.assert_eq(world.engine.has_suggestions(), false)
				helpers.assert_eq(world.dismissed[1], WORDS[1])
				helpers.assert_eq(#world.outputs, 0)
			end)
		end
	end)

	helpers.it("authority lost during a check types nothing and leaves the successor alone", function()
		local losses = {
			function(world) world.paused = true end,
			function(world) world.engine.dismiss() end,
			CLOSINGS[1], CLOSINGS[2],
		}
		for _, port in ipairs({ "on_guard", "on_focus", "on_pause_check" }) do
			for index, lose in ipairs(losses) do
				with_engine(nil, function(world)
					world.offer(1)
					world[port] = function()
						world[port] = nil
						lose(world)
						-- What a check reads after the loss must not matter
						world.private = port == "on_guard"
						if port == "on_focus" then world.focus = "win-2" end
					end
					helpers.assert_eq(accept(world, 1), false, port .. index)
					helpers.assert_eq(#world.applied + #world.outputs, 0, port .. index)
					helpers.assert_eq(world.completed[1][1], false)
					helpers.assert_eq(#world.dismissed, index == 2 and 1 or 0, port .. index)
				end)
			end
		end
	end)
end)

helpers.describe("engine offers: accepting a prediction, part 3", function()
	helpers.it("the insertion is handed the offer's own authority", function()
		with_engine(nil, function(world)
			world.offer(1)
			local seen = {}
			world.on_apply = function()
				local current = world.applied[1].current
				seen[1] = current()
				world.paused = true
				seen[2] = current()
				world.paused = false
				seen[3] = current()
				world.engine.dismiss()
				seen[4] = current()
				return false
			end
			accept(world, 1)
			world.offer(1)
			world.on_apply = function()
				world.engine.acquire_configuration(settled_owner())
				seen[5] = world.applied[2].current()
				return false
			end
			accept(world, 1)
			helpers.assert_eq(seen[5], false, "a configuration change ends it, the offer still shown")
			helpers.assert_eq(seen[1], true)
			helpers.assert_eq(seen[2], false)
			helpers.assert_eq(seen[3], true)
			helpers.assert_eq(seen[4], false)
		end)
	end)

	helpers.it("authority lost after the insertion still reports the commit, once", function()
		for index, lose in ipairs({ function(world) world.engine.dismiss() end, function(world) world.paused = true end,
			CLOSINGS[1], CLOSINGS[2] }) do
			with_engine(nil, function(world)
				world.offer(1)
				world.on_output = function() lose(world) end
				helpers.assert_eq(accept(world, 1), true, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], true)
				helpers.assert_eq(#world.replaced + #world.text_resets, 0, "the text is no longer its own")
			end)
		end
	end)

	helpers.it("a failing observer or a missing one does not undo the insertion", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.on_output = function() error("HTTP 500: private") end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_true(world.logged("warn: Prediction output observer failed"))
			helpers.assert_eq(world.logged("private"), false)
			helpers.assert_eq(#world.replaced, 1)
		end)
		with_engine({ init = { on_output = false, context = false, engine = {} } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.logged("observer failed"), false)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ init = { engine = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.replaced, 1)
		end)
	end)
end)

helpers.describe("engine offers: accepting a prediction, part 4", function()
	helpers.it("accepting while the next variant is still coming cancels it", function()
		for _, mode in ipairs({ "accepted", "refused", "raised" }) do
			with_engine({ prefs = { ["llm.generation.sequential_mode"] = true } }, function(world)
				world.engine.predict("Bonjour //", { input_chars = 2 }, { num_predictions = 2 })
				world.chats[1].on_done(" " .. WORDS[1])
				helpers.assert_eq(world.offered(), WORDS[1])
				helpers.assert_eq(world.engine.is_predicting(), true)
				world.cancel_result = mode ~= "refused"
				if mode == "raised" then world.on_cancel = function() error("broken pipe") end end
				helpers.assert_eq(accept(world, 1), true)
				helpers.assert_eq(world.cancels, 1)
				helpers.assert_eq(world.engine.is_predicting(), false)
				helpers.assert_eq(world.logged("Accepted prediction transport cancellation failed"), mode ~= "accepted")
				if mode == "refused" then helpers.assert_true(world.logged("termination refused")) end
				if mode == "raised" then helpers.assert_true(world.logged("broken pipe")) end
				world.chats[2].on_done(" " .. WORDS[2])
				helpers.assert_eq(world.engine.has_suggestions(), false)
			end)
		end
		with_engine(nil, function(world)
			world.offer(1)
			accept(world, 1)
			helpers.assert_eq(world.cancels, 0, "a finished request is not cancelled")
		end)
	end)

	helpers.it("a request started by that cancellation keeps its tooltip and its text", function()
		with_engine({ prefs = { ["llm.generation.sequential_mode"] = true } }, function(world)
			world.engine.predict("Bonjour //", { input_chars = 2 }, { num_predictions = 2 })
			world.chats[1].on_done(" " .. WORDS[1])
			world.on_cancel = function()
				world.on_cancel = nil
				world.engine.translate_selection("fr")
			end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(#world.replaced + #world.text_resets, 0)
		end)
	end)

	helpers.it("accepting withdraws the trigger armed meanwhile", function()
		with_engine(nil, function(world)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			world.offer(1)
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
	end)

	helpers.it("the accepted text's field is forgotten", function()
		with_engine(nil, function(world)
			world.engine.on_char("x", "x", { focus = "win-1" })
			world.offer_translation()
			accept(world, 1)
			world.focus = "win-2"
			world.offer(1)
			helpers.assert_eq(world.offered(), WORDS[1], "after a translation too")
		end)
		with_engine(nil, function(world)
			world.engine.on_char("x", "x", { focus = "win-1" })
			world.offer(1)
			accept(world, 1)
			world.focus = "win-2"
			world.offer(1)
			helpers.assert_eq(world.offered(), WORDS[1], "the next text starts in its own field")
		end)
	end)
end)

helpers.describe("engine offers: accepting a prediction, part 5", function()
	helpers.it("a closed engine is refused before privacy is even asked", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.offer_translation()
				close(world)
				local checks = 0
				world.on_guard = function() checks = checks + 1 end
				helpers.assert_eq(accept(world, 1), false, "closing " .. index)
				helpers.assert_eq(checks, 0)
			end)
		end
	end)

	helpers.it("nothing is accepted or selected once closed", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.overlay.select = function() return true end
				world.offer(1)
				helpers.assert_eq(world.engine.select(1), true)
				close(world)
				helpers.assert_eq(accept(world, 1), false, "closing " .. index)
				helpers.assert_eq(world.engine.select(1), false)
				helpers.assert_eq(world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } }), false)
				helpers.assert_eq(#world.applied, 0)
			end)
		end
	end)
end)

helpers.describe("engine offers: accepting a translation", function()
	helpers.it("replaces the selection, reports it and drops the word buffer", function()
		with_engine(nil, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.replaces, 1)
			helpers.assert_eq(world.replaces[1].text, "Übersetzt")
			helpers.assert_eq(world.replaces[1].receipt, "receipt")
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(world.outputs[1].text, "Übersetzt")
			local acceptance = world.outputs[1].acceptance
			helpers.assert_eq(acceptance.chosen_index, 1)
			helpers.assert_eq(acceptance.all_predictions[1], "Übersetzt")
			helpers.assert_eq(acceptance.deletes, 0)
			helpers.assert_eq(#world.resets, 1)
			helpers.assert_eq(world.resets[1][5], "gone")
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(#world.replaced, 0)
			helpers.assert_eq(#world.dismissed, 0)
		end)
		with_engine({ init = { on_output = false, engine = false } }, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ init = { engine = {} } }, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.completed[1][1], true)
		end)
	end)

	helpers.it("waits for the physical commit and accepts it once meanwhile", function()
		with_engine(nil, function(world)
			world.offer_translation()
			world.on_replace = function() return true end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.completed, 0, "not committed yet")
			helpers.assert_eq(world.replaces[1].authorized(), true)
			helpers.assert_eq(world.offered(), "Übersetzt")
			helpers.assert_eq(world.engine.accept(1), false, "one acceptance at a time")
			helpers.assert_eq(#world.replaces, 1)
			world.replaces[1].callback(true)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
	end)

	helpers.it("a refused replacement keeps the offer, which can be accepted again", function()
		for index, refuse in ipairs({
			function(callback) callback(false); return true end, function() return false end,
			function() return nil end, function() error("no selection") end,
			function(callback) callback(nil); return true end,
		}) do
			with_engine(nil, function(world)
				world.offer_translation()
				world.on_replace = refuse
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_eq(world.offered(), "Übersetzt")
				helpers.assert_eq(#world.outputs, 0)
				world.on_replace = nil
				helpers.assert_eq(accept(world, 1), true, "case " .. index)
			end)
		end
	end)
end)

helpers.describe("engine offers: accepting a translation, part 2", function()
	helpers.it("an offer superseded before the commit is not reported as taken", function()
		for index, supersede in ipairs({ function(world) world.engine.dismiss() end, function(world) world.engine.drop_tone() end,
			function(world) world.paused = true end, CLOSINGS[1], CLOSINGS[2] }) do
			with_engine(nil, function(world)
				world.offer_translation()
				world.on_replace = function() return true end
				accept(world, 1)
				supersede(world)
				helpers.assert_eq(world.replaces[1].authorized(), false, "case " .. index)
				world.replaces[1].callback(true)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_eq(#world.outputs, 0)
			end)
		end
	end)

	helpers.it("an observer that opens a new offer keeps it", function()
		with_engine(nil, function(world)
			world.offer_translation()
			world.on_output = function() world.engine.translate_selection("fr") end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(#world.resets, 0)
		end)
	end)

	helpers.it("authority lost during a check replaces nothing", function()
		for _, port in ipairs({ "on_guard", "on_focus" }) do
			for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
				with_engine(nil, function(world)
					world.offer_translation()
					world[port] = function() world[port] = nil; lose(world) end
					helpers.assert_eq(accept(world, 1), false, port .. index)
					helpers.assert_eq(#world.replaces, 0, port .. index)
				end)
			end
		end
	end)

	helpers.it("another window or a lost field inserts nothing", function()
		for index, change in ipairs({ function(world) world.focus = "win-2" end, function(world) world.focus = "" end,
			function(world) world.on_focus = function() world.on_focus = nil; world.engine.dismiss() end end }) do
			with_engine(nil, function(world)
				world.offer_translation()
				change(world)
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.replaces, 0)
				helpers.assert_true(world.logged("Translation not inserted"))
				helpers.assert_eq(world.engine.has_suggestions(), index ~= 3, "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.offer_translation()
			world.private = true
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(#world.replaces, 0)
		end)
	end)
end)
