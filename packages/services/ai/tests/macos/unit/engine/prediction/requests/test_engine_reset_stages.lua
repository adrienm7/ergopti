--- tests/unit/ai/engine/prediction/requests/test_engine_reset_stages.lua

--- ==============================================================================
--- MODULE: Reset, Acceptance And Inline Typing
--- DESCRIPTION:
--- A reset runs every cleanup stage even when one refuses, answers whether all
--- of them settled, and tells who learns from a dismissal exactly once. An
--- acceptance takes the shown pool and leaves nothing of it. The inline mode
--- types the first finished prediction only while it is still the shown one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

--- Shows answers and forgets the calls that did.
--- @param world table
--- @param on_dismiss function|nil
--- @return table shown The visible pool.
local function show(world, on_dismiss)
	local session = world.engine.open_answer_surface("Answers")
	eq(world.engine.show_answers(session, { "one", "two" }, 2, nil, on_dismiss), true)
	world.calls, world.logs = {}, {}
	return world.engine.get_predictions()
end

--- Asserts every later cleanup stage ran.
--- @param world table
local function assert_all_stages_ran(world)
	eq(world.count("tooltip.mark_chain_complete"), 1, "the chain timing is closed")
	eq(world.failure_resets, 1, "the failure counter restarts")
	eq(world.count("tooltip.hide_forced_silent"), 1, "the surface is hidden")
	eq(world.count("core.cancel_streaming"), 1, "the backend stream is cancelled")
end

helpers.describe("reset", function()
	World.it("commits, retires the request and clears the pool", {}, function(world)
		show(world)
		local revision = world.engine.current_request_revision()
		eq(world.engine.reset(), true)
		eq(world.engine.current_request_revision(), revision + 1)
		eq(world.engine.is_visible(), false)
		eq(world.engine.get_predictions(), {})
		eq(world.engine.has_pending_work(), false)
		eq(world.engine.ai_activity(), nil)
		assert_all_stages_ran(world)
		eq(world.count("tooltip.hide_forced"), 0, "one committed hide is enough")
		eq(world.count("tooltip.hide"), 0)
		eq(world.count("core.pause_deferred_profile_warmup"), 0, "only a pause parks the warmup")
		eq(world.level_count("error"), 0)
	end)

	World.it("logs the request it retires, once", {}, function(world)
		world.engine.perform_check(true)
		world.engine.reset()
		world.engine.reset()
		eq(world.logged("info", "reason=reset"), 1)
	end)

	World.it("lets the same text be asked again", {}, function(world)
		world.engine.perform_check(false)
		world.engine.perform_check(false)
		eq(world.count("core.fetch_llm_prediction"), 1, "unchanged text is asked once")
		world.engine.reset()
		world.engine.perform_check(false)
		eq(world.count("core.fetch_llm_prediction"), 2)
	end)

	World.it("forgets the profile name a deferred request was waiting with", {}, function(world)
		world.engine.set_llm_min_request_interval(3600)
		world.engine.perform_check(true)
		world.state.buffer = "hello again world"
		world.engine.perform_check(false, "Mapped profile")
		eq(#world.armed(), 1, "the request floor deferred it")
		world.engine.reset()
		local names = {}
		world.engine.perform_check = function(_, name) names[#names + 1] = name or "none" end
		world.engine.start_timer(1)
		world.fire()
		eq(names, { "none" })
	end)

	World.it("disarms the typing pause", {}, function(world)
		world.engine.start_timer(3)
		eq(world.engine.has_pending_work(), true)
		eq(world.engine.reset(), true)
		eq(#world.armed(), 0)
		eq(world.engine.has_pending_work(), false)
	end)

	World.it("disarms the chain and its deferred check", {}, function(world)
		eq(world.engine.arm_chain(), true)
		eq(world.engine.reset(), true)
		eq(world.engine.is_chain_pending(), false)
		eq(#world.armed(), 0)
		world.engine.arm_chain()
		world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN)
		eq(#world.armed(), 1, "the deferred check waits for the run loop")
		eq(world.engine.reset(), true)
		eq(#world.armed(), 0)
	end)

	World.it("honours no result of the stages without a commit contract", {}, function(world)
		world.tooltip.mark_chain_complete = function() return false end
		world.handler.reset_failure_count = function() return false end
		eq(world.engine.reset(), true)
	end)
end)

helpers.describe("reset with a refusing stage", function()
	local REFUSALS = {
		["chain timing"] = function(world)
			world.tooltip.mark_chain_complete = function() error("no canvas") end
		end,
		["failure counter reset"] = function(world)
			world.handler.reset_failure_count = function() error("no counter") end
		end,
		["backend stream cancel"] = function(world)
			world.core.cancel_streaming = function() return false end
		end,
		["inactivity timer stop"] = function(world)
			world.engine.start_timer(3)
			world.scheduler.cancel = function() return false end
		end,
		["chain fallback timer stop"] = function(world)
			world.engine.arm_chain()
			world.scheduler.cancel = function() return false end
		end,
		["chain dispatch timer stop"] = function(world)
			world.engine.arm_chain()
			world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN)
			world.scheduler.cancel = function() return false end
		end,
	}
	for stage, refuse in pairs(REFUSALS) do
		World.it("reports the " .. stage .. " and still runs the others", {}, function(world)
			show(world)
			refuse(world)
			world.calls = {}
			eq(world.engine.reset(), false)
			eq(world.logged("error", "stage '" .. stage .. "' did not commit"), 1)
			eq(world.engine.is_visible(), false)
			local ran = 0
			for _, name in ipairs({ "tooltip.mark_chain_complete", "tooltip.hide_forced_silent", "core.cancel_streaming" }) do
				ran = ran + world.count(name)
			end
			eq(ran, (stage == "chain timing" or stage == "backend stream cancel") and 2 or 3)
			eq(world.failure_resets, stage == "failure counter reset" and 0 or 1)
			local chain = stage:match("^(chain %a+) timer stop$")
			if chain then eq(world.logged("error", chain .. " timer remains owned"), 1) end
		end)
	end

	World.it("tries each stronger hide until one commits", {}, function(world)
		world.tooltip.hide_forced_silent = function() return false end
		world.tooltip.hide_forced = function() error("canvas lost") end
		eq(world.engine.reset(), true)
		eq(world.count("tooltip.hide"), 1)
		eq(world.logged("error", "hide attempt did not commit"), 2)
	end)

	World.it("reports pixels that no hide could revoke", {}, function(world)
		local asked = 0
		local function refuse() asked = asked + 1; return false end
		world.tooltip.hide_forced_silent = refuse
		world.tooltip.hide_forced = refuse
		world.tooltip.hide = refuse
		eq(world.engine.reset(), false)
		eq(asked, 1, "the same function is not asked twice")
		eq(world.count("core.cancel_streaming"), 1, "the later stages still run")
	end)

	World.it("hides with what the tooltip offers", {}, function(world)
		world.tooltip.hide_forced_silent = nil
		world.tooltip.hide_forced = nil
		eq(world.engine.reset(), true)
		eq(world.count("tooltip.hide"), 1)
	end)

	World.it("skips an entry of the tooltip that cannot be called", {}, function(world)
		world.tooltip.hide_forced_silent = "unavailable"
		eq(world.engine.reset(), true)
		eq(world.count("tooltip.hide_forced"), 1)
		eq(world.level_count("error"), 0)
	end)
end)

helpers.describe("reset overtaken by a newer one", function()
	World.it("blames no stage for what a newer reset interrupted", {}, function(world)
		world.tooltip.mark_chain_complete = function()
			world.tooltip.mark_chain_complete = function() return true end
			world.engine.reset()
			error("superseded")
		end
		eq(world.engine.reset(), false)
		eq(world.level_count("error"), 0)
	end)

	World.it("stops at the stage a newer reset interrupted", {}, function(world)
		local inner
		world.tooltip.mark_chain_complete = function()
			world.tooltip.mark_chain_complete = function() return true end
			inner = world.engine.reset()
			return true
		end
		eq(world.engine.reset(), false, "the outer reset no longer owns the cleanup")
		eq(inner, true)
		eq(world.count("tooltip.hide_forced_silent"), 1, "only the newer reset hides")
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.level_count("error"), 0, "a superseded stage is no failure")
	end)

	World.it("stops hiding when a newer reset came during a hide", {}, function(world)
		local hide = world.tooltip.hide_forced_silent
		world.tooltip.hide_forced_silent = function()
			world.tooltip.hide_forced_silent = hide
			world.engine.reset()
			return false
		end
		eq(world.engine.reset(), false)
		eq(world.count("tooltip.hide_forced"), 0)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.level_count("error"), 0)
	end)
end)

helpers.describe("reset dismissal", function()
	World.it("logs the dismissed pool after the event tap returned", {}, function(world)
		local shown = show(world)
		eq(world.engine.reset(), true)
		eq(#world.dismissed, 0, "no file is written inside the reset")
		world.fire()
		eq(#world.dismissed, 1)
		eq(world.dismissed[1].app, nil)
		helpers.assert_true(rawequal(world.dismissed[1].predictions, shown))
		eq(world.logged("debug", "Predictions cleared (were visible)."), 1)
	end)

	World.it("logs the dismissal of a single answer", {}, function(world)
		eq(world.engine.show_answers(world.engine.open_answer_surface("Answers"), { "one" }, 1), true)
		world.engine.reset()
		world.fire()
		eq(#world.dismissed, 1)
	end)

	World.it("logs no dismissal when nothing was shown", {}, function(world)
		world.engine.reset()
		eq(#world.armed(), 0)
	end)

	World.it("logs no AI dismissal for a local suggestion", {}, function(world)
		world.engine.show_local_suggestion("mot", function() return true end)
		eq(world.engine.reset(), true)
		eq(#world.armed(), 0)
	end)

	for label, after in pairs({
		["raises"] = function() error("no timers") end,
		["refuses"] = function() return { timer = nil }, false end,
	}) do
		World.it("reports a dismissal the scheduler " .. label, {}, function(world)
			show(world)
			world.scheduler.after = after
			eq(world.engine.reset(), false)
			eq(world.logged("error", "dismissal telemetry could not be scheduled"), 1)
			eq(#world.dismissed, 0)
		end)
	end

	World.it("tells the answers' owner once, after their surface is gone", {}, function(world)
		local seen = {}
		show(world, function() seen[#seen + 1] = { world.engine.is_visible(), world.count("tooltip.hide_forced_silent") } end)
		eq(world.engine.reset(), true)
		eq(seen, { { false, 1 } })
		world.engine.reset()
		eq(#seen, 1)
		eq(world.level_count("error"), 0)
	end)

	World.it("commits although the owner's callback raises", {}, function(world)
		show(world, function() error("owner lost") end)
		eq(world.engine.reset(), true)
		eq(world.logged("error", "Answer dismissal callback raised"), 1)
	end)

	World.it("reports the cleanup it lost to a request made by the owner's callback", {}, function(world)
		show(world, function() world.engine.open_answer_surface("Next") end)
		eq(world.engine.reset(), false)
	end)
end)

helpers.describe("reset at a global pause", function()
	local PAUSE = { suppress_telemetry = true }

	World.it("parks the profile warmup and schedules nothing", {}, function(world)
		show(world)
		eq(world.engine.reset(PAUSE), true)
		eq(world.count("core.pause_deferred_profile_warmup"), 1)
		eq(#world.armed(), 0)
		eq(#world.dismissed, 0)
	end)

	World.it("withdraws the telemetry an earlier reset deferred", {}, function(world)
		show(world)
		world.engine.reset()
		eq(#world.armed(), 1)
		eq(world.engine.reset(PAUSE), true)
		eq(#world.armed(), 0)
		eq(#world.dismissed, 0)
	end)

	World.it("reports telemetry or a warmup it could not stop", {}, function(world)
		world.core.pause_deferred_profile_warmup = function() return false end
		eq(world.engine.reset(PAUSE), false)
		eq(world.logged("error", "stage 'deferred profile warmup stop' did not commit"), 1)
		world.core.pause_deferred_profile_warmup = function() return true end
		show(world)
		world.engine.reset()
		world.scheduler.cancel = function() return false end
		eq(world.engine.reset(PAUSE), false)
		eq(world.logged("error", "stage 'deferred telemetry stop' did not commit"), 1)
	end)

	World.it("is asked for by an exact true only", {}, function(world)
		for _, options in ipairs({ { suppress_telemetry = "yes" }, "pause", {} }) do
			eq(world.engine.reset(options), true)
		end
		eq(world.count("core.pause_deferred_profile_warmup"), 0)
	end)
end)

helpers.describe("prediction acceptance", function()
	World.it("takes the chosen entry and the whole pool, once", {}, function(world)
		local shown = show(world)
		local revision = world.engine.current_request_revision()
		local taken, pool = world.engine.consume(2)
		helpers.assert_true(rawequal(taken, shown[2]) and rawequal(pool, shown))
		eq(world.engine.is_visible(), false)
		eq(world.engine.get_predictions(), {})
		eq(world.engine.current_request_revision(), revision + 1, "a late stream no longer paints")
		eq(#world.calls, 0, "the bridge owns the native cleanup")
		taken, pool = world.engine.consume(2)
		eq(taken, nil)
		eq(pool, nil)
		eq(world.logged("warn", "consume(2): invalid index (pool of 0 prediction(s))."), 1)
	end)

	World.it("dismisses nothing afterwards", {}, function(world)
		show(world, function() error("an acceptance is no dismissal") end)
		world.engine.consume(1)
		world.engine.reset()
		eq(#world.armed(), 0)
		eq(world.level_count("error"), 0)
	end)

	World.it("retires the request in flight and its text", {}, function(world)
		world.engine.perform_check(false)
		world.engine.open_answer_surface("Answers")
		world.engine.perform_check(false)
		local session = world.engine.current_request_revision()
		eq(world.engine.show_answers(session, { "one" }, 1), true)
		world.engine.consume(1)
		eq(world.logged("info", "reason=consume"), 1)
		world.engine.perform_check(false)
		eq(world.count("core.fetch_llm_prediction"), 3, "the accepted text may be continued")
	end)

	World.it("takes nothing while the driver is suspended", {}, function(world)
		show(world)
		world.engine.set_runtime_guard(function() return false end)
		local taken, pool = world.engine.consume(1)
		eq(taken, nil)
		eq(pool, nil)
		world.engine.set_runtime_guard(nil)
		eq(world.engine.is_visible(), true, "the pool waits for the resume")
	end)
end)

--- Loads a bridge double that records the accepted index.
--- @param world table
--- @param answer function|nil
local function load_bridge(world, answer)
	package.loaded["ai.engine.bridge"] = { apply_prediction = function(index)
		world.applied[#world.applied + 1] = index
		if answer then return answer() end
		return true
	end }
end

helpers.describe("inline typing", function()
	World.it("types the first shown prediction on the next run-loop turn", {}, function(world)
		load_bridge(world)
		local shown = show(world)
		eq(world.engine._inline_accept(shown, world.engine.current_request_revision()), true)
		eq(#world.applied, 0)
		eq(world.armed()[1].delay, 0)
		world.fire()
		eq(world.applied, { 1 })
		eq(world.logged("info", "typing the finished prediction (3 byte(s))"), 1)
		eq(world.level_count("warn"), 0)
		eq(world.level_count("error"), 0)
	end)

	World.it("types nothing once the prediction is no longer the shown one", {}, function(world)
		load_bridge(world)
		local changes = {
			function() world.engine.reset() end,
			function() world.engine.consume(1) end,
			function() world.engine.set_runtime_guard(function() return false end) end,
			function() world.engine.show_local_suggestion("mot", function() return true end) end,
		}
		for _, change in ipairs(changes) do
			world.engine.set_runtime_guard(nil)
			local shown = show(world)
			world.engine._inline_accept(shown, world.engine.current_request_revision())
			change()
			world.fire()
			eq(world.logged("debug", "superseded before typing"), 1)
		end
		eq(#world.applied, 0)
	end)

	World.it("types nothing for another request, another pool or a hidden one", {}, function(world)
		load_bridge(world)
		local shown = show(world)
		local current = world.engine.current_request_revision()
		world.engine._inline_accept(shown, current - 1)
		world.engine._inline_accept({ { to_type = "one", deletes = 0 } }, current)
		world.fire()
		eq(#world.applied, 0)
	end)

	World.it("leaves a prediction that erases text to the tooltip", {}, function(world)
		load_bridge(world)
		eq(world.engine._inline_accept({ { to_type = "one", deletes = 1 } }, 1), false)
		eq(world.engine._inline_accept({ { to_type = "one", deletes = "2" } }, 1), false)
		eq(#world.armed(), 0)
		eq(world.logged("info", "leaves an erasing prediction"), 2)
	end)

	World.it("schedules a prediction without a count of deletions", {}, function(world)
		eq(world.engine._inline_accept({ { to_type = "one" } }, 1), true)
	end)

	World.it("schedules nothing without a text to type", {}, function(world)
		for _, pool in ipairs({ false, {}, { "one" }, { { deletes = 0 } } }) do
			eq(world.engine._inline_accept(pool, 1), false)
		end
		eq(#world.armed(), 0)
		eq(world.level_count("info"), 0)
	end)
end)

helpers.describe("inline typing failures", function()
	World.it("reports a bridge that is not loaded or cannot type", {}, function(world)
		local shown = show(world)
		for index, bridge in ipairs({ false, {} }) do
			package.loaded["ai.engine.bridge"] = bridge or nil
			world.engine._inline_accept(shown, world.engine.current_request_revision())
			world.fire()
			eq(world.logged("error", "the keymap bridge is not loaded"), index)
			eq(world.level_count("error"), index, "that is the only failure")
		end
	end)

	World.it("warns when the bridge refused or raised", {}, function(world)
		local shown = show(world)
		for index, answer in ipairs({ function() return false end, function() error("no focus") end }) do
			load_bridge(world, answer)
			world.engine._inline_accept(shown, world.engine.current_request_revision())
			world.fire()
			eq(world.logged("warn", "Inline prediction was not typed"), index)
		end
	end)

	World.it("reports typing that could not be scheduled", {}, function(world)
		local label
		local result = world.engine._inline_accept({ { to_type = "one", deletes = 0 } }, 1, {
			after = function(_, _, name) label = name; return false end,
		})
		eq(result, false)
		eq(label, "llm.inline_autotype", "the scheduler's own report names the inline mode")
		eq(world.logged("error", "could not be scheduled"), 1)
	end)
end)
