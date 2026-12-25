--- tests/unit/ai/engine/prediction/requests/test_engine_answer_surface.lua

--- ==============================================================================
--- MODULE: Answer Surface And Local Suggestion
--- DESCRIPTION:
--- The tooltip the screen reading, the translation and the agent draw their
--- answers in, and the dictionary completion drawn as a prediction. Each surface
--- belongs to one session: whatever replaces it (typing, a reset, a newer
--- surface) leaves nothing acceptable behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local eq = helpers.assert_eq

local LABEL = "Screen reading"

local function accept() return true end

--- Raises with a text, and only that.
--- @param text string
--- @param fn function
local function raises(text, fn)
	local ok, err = pcall(fn)
	eq(ok, false, "must raise: " .. text)
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "raised instead: " .. tostring(err))
end

--- Opens a surface and shows two answers on it.
--- @param world table
--- @param on_dismiss function|nil
--- @return number session
local function open_with_answers(world, on_dismiss)
	local session = world.engine.open_answer_surface(LABEL)
	eq(world.engine.show_answers(session, { "one", "two" }, 2, nil, on_dismiss), true)
	return session
end

helpers.describe("answer surface opening", function()
	World.it("shows the loading row for the user's dismiss delay", {}, function(world)
		local before = world.engine.current_request_revision()
		local session = world.engine.open_answer_surface(LABEL)
		eq(session, before + 1)
		eq(world.engine.current_request_revision(), session)
		eq(world.calls_of("tooltip.set_llm_timeout")[1][1], 7)
		local loading = world.calls_of("tooltip.show_loading")
		eq(#loading, 1)
		eq({ table.unpack(loading[1], 1, 3) }, { "llm.generating", true, { tint = "ai_loading" } })
		eq(world.engine.ai_activity(), "explicit")
		eq(world.logged("debug", LABEL .. " surface " .. session .. " opened."), 1)
		eq(world.count("core.cancel_streaming"), 0, "the answers run on this backend")
	end)

	World.it("never dismisses by itself when no delay is configured", {}, function(world)
		world.state.DELAYS = {}
		world.engine.open_answer_surface(LABEL)
		world.state.DELAYS = nil
		world.engine.open_answer_surface(LABEL)
		eq(world.calls_of("tooltip.set_llm_timeout")[1][1], 0)
		eq(world.calls_of("tooltip.set_llm_timeout")[2][1], 0)
	end)

	World.it("follows the preview switch", {}, function(world)
		world.engine.set_preview_ai_enabled(false)
		local session = world.engine.open_answer_surface(LABEL)
		eq(world.calls_of("tooltip.show_loading")[1][2], false)
		world.engine.show_answers(session, { "one" }, 1)
		eq(world.calls_of("tooltip.show_predictions")[1][3], false)
	end)

	World.it("takes the shown predictions away", {}, function(world)
		open_with_answers(world)
		eq(world.engine.is_visible(), true)
		world.engine.open_answer_surface(LABEL)
		eq(world.engine.is_visible(), false)
		eq(world.engine.get_predictions(), {})
	end)

	World.it("disarms the typing pause, whose request would replace the answers", {}, function(world)
		eq(world.engine.start_timer(3), true)
		eq(#world.armed(), 1)
		world.engine.open_answer_surface(LABEL)
		eq(#world.armed(), 0)
	end)
end)

helpers.describe("answer surface superseding", function()
	World.it("supersedes the request in flight and forgets its text", {}, function(world)
		world.engine.perform_check(false)
		eq(world.count("core.fetch_llm_prediction"), 1)
		world.engine.open_answer_surface(LABEL)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.logged("info", "reason=supersede"), 1)
		-- The unchanged text may be asked again: its answer never came
		world.engine.perform_check(false)
		eq(world.count("core.fetch_llm_prediction"), 2)
	end)

	World.it("cancels the answers of a mashed shortcut", {}, function(world)
		world.engine.open_answer_surface(LABEL)
		eq(world.count("core.cancel_streaming"), 0)
		world.engine.open_answer_surface(LABEL)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.logged("info", LABEL .. " requested again"), 1)
	end)

	World.it("cancels nothing for a surface a reset already retired", {}, function(world)
		world.engine.open_answer_surface(LABEL)
		world.engine.reset()
		world.calls = {}
		world.engine.open_answer_surface(LABEL)
		eq(world.count("core.cancel_streaming"), 0)
	end)

	World.it("cancels nothing for an automatic prediction already answered", {}, function(world)
		world.engine.perform_check(false)
		world.calls_of("core.fetch_llm_prediction")[1][7](
			{ { to_type = " next", deletes = 0, chunks = {}, nw = " next" } }, 5, true, false)
		eq(world.engine.is_visible(), true)
		eq(world.engine.ai_activity(), "automatic")
		world.engine.open_answer_surface(LABEL)
		eq(world.count("core.cancel_streaming"), 0)
	end)
end)

helpers.describe("answer surface refusals", function()
	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("answers no session when the loading row " .. label, {}, function(world)
			world.tooltip.show_loading = show
			eq(world.engine.open_answer_surface(LABEL), nil)
			eq(world.logged("error", LABEL .. " loading surface did not commit"), 1)
		end)
	end

	World.it("answers no session when a reset took it while it painted", {}, function(world)
		world.tooltip.show_loading = function() world.engine.reset(); return true end
		eq(world.engine.open_answer_surface(LABEL), nil)
		eq(world.level_count("error"), 0)
	end)

	World.it("refuses while the prediction timer cannot be stopped", {}, function(world)
		world.engine.start_timer(3)
		world.scheduler.cancel = function() return false end
		local revision = world.engine.current_request_revision()
		eq(world.engine.open_answer_surface(LABEL), nil)
		eq(world.logged("error", LABEL .. " surface refused"), 1)
		eq(world.engine.current_request_revision(), revision)
		eq(world.count("tooltip.show_loading"), 0)
	end)

	World.it("opens nothing while suspended or before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.open_answer_surface(LABEL), nil)
		eq(world.logged("error", "'open_answer_surface' called before M.init()"), 1)
		world.engine.init(world.state)
		world.engine.set_runtime_guard(function() return false end)
		eq(world.engine.open_answer_surface(LABEL), nil)
		eq(world.count("tooltip.show_loading"), 0)
	end)
end)

helpers.describe("answers shown", function()
	World.it("paints each answer verbatim, in order, with the usual navigation", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		eq(world.engine.show_answers(session, { "one", "two" }, 2, accept), true)
		local painted = world.calls_of("tooltip.show_predictions")
		eq(#painted, 1)
		local view = painted[1]
		eq(view[1], {
			{ deletes = 0, to_type = "one", nw = "one", chunks = {}, has_corrections = false,
				disable_bold = true, verbatim = true, on_accept = accept },
			{ deletes = 0, to_type = "two", nw = "two", chunks = {}, has_corrections = false,
				disable_bold = true, verbatim = true, on_accept = accept },
		})
		eq(view[2], 1)
		eq(view[3], true)
		eq(view[4], nil, "no info bar")
		eq(view[5], "alt")
		eq(view[6], 2)
		eq(view[7], { "ctrl" })
		eq(view[8], { tint = "ai_prediction" })
		eq(view[9], nil, "no loading row once every answer came")
		eq(view[10], 2)
		eq(view[11], session)
		eq(world.count("tooltip.reset_llm_timer"), 1, "the dismiss countdown starts")
		eq(world.engine.is_visible(), true)
		helpers.assert_true(rawequal(world.engine.get_predictions(), view[1]), "what is painted is what is accepted")
	end)

	World.it("keeps a loading row and its slots for the answers still coming", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.engine.show_answers(session, { "one" }, 3)
		local view = world.calls_of("tooltip.show_predictions")[1]
		eq(view[9], "llm.generating")
		eq(view[10], 3)
		eq(world.engine.get_predictions()[1].on_accept, nil)
	end)

	World.it("gives each answer its own action from a list", {}, function(world)
		local first, second = function() return 1 end, function() return 2 end
		local dismiss = function() end
		local session = world.engine.open_answer_surface(LABEL)
		world.engine.show_answers(session, { "one", "two" }, 2, { first, second }, dismiss)
		local shown = world.engine.get_predictions()
		helpers.assert_true(rawequal(shown[1].on_accept, first) and rawequal(shown[2].on_accept, second))
		helpers.assert_true(rawequal(shown[1].on_dismiss, dismiss) and rawequal(shown[2].on_dismiss, dismiss))
	end)

	World.it("lets the paint commit only while the session is current and the driver runs", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.engine.show_answers(session, { "one" }, 1)
		local guard = world.calls_of("tooltip.show_predictions")[1][12]
		eq(guard(), true)
		world.engine.set_runtime_guard(function() return false end)
		eq(guard(), false)
		world.engine.set_runtime_guard(nil)
		world.engine.reset()
		eq(guard(), false)
	end)
end)

helpers.describe("answers that cannot be shown", function()
	World.it("drops answers whose surface is gone", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.engine.reset()
		eq(world.engine.show_answers(session, { "one" }, 1), false)
		eq(world.count("tooltip.show_predictions"), 0)
		eq(world.logged("info", "their surface is gone"), 1)
	end)

	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("leaves nothing acceptable when the paint " .. label, {}, function(world)
			local session = world.engine.open_answer_surface(LABEL)
			world.tooltip.show_predictions = show
			eq(world.engine.show_answers(session, { "one" }, 1), false)
			eq(world.engine.is_visible(), false)
			eq(world.logged("error", "Answers did not paint"), 1)
		end)
	end

	World.it("leaves nothing acceptable when a reset came during the paint", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.tooltip.show_predictions = function() world.engine.reset(); return true end
		eq(world.engine.show_answers(session, { "one" }, 1), false)
		eq(world.engine.is_visible(), false)
		eq(world.count("tooltip.reset_llm_timer"), 0)
	end)

	World.it("leaves nothing acceptable without a dismiss countdown", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.tooltip.reset_llm_timer = function() return false end
		eq(world.engine.show_answers(session, { "one" }, 1), false)
		eq(world.engine.is_visible(), false)
	end)

	World.it("raises on answers or handlers of the wrong shape", {}, function(world)
		local engine = world.engine
		local session = engine.open_answer_surface(LABEL)
		raises("at least one answer", function() engine.show_answers(session, nil, 1) end)
		raises("at least one answer", function() engine.show_answers(session, {}, 1) end)
		raises("one function per answer", function() engine.show_answers(session, { "a", "b" }, 2, { accept }) end)
		raises("one function per answer", function() engine.show_answers(session, { "a" }, 1, { "x", accept }) end)
		raises("on_accept must be a function", function() engine.show_answers(session, { "a" }, 1, "x") end)
		raises("on_dismiss must be a function", function() engine.show_answers(session, { "a" }, 1, nil, "x") end)
		eq(world.count("tooltip.show_predictions"), 0)
	end)

	World.it("shows nothing while suspended or before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.show_answers(0, { "one" }, 1), false)
		eq(world.logged("error", "'show_answers' called before M.init()"), 1)
		world.engine.init(world.state)
		world.engine.set_runtime_guard(function() return false end)
		eq(world.engine.show_answers(0, { "one" }, 1), false)
		eq(world.count("tooltip.show_predictions"), 0)
	end)
end)

helpers.describe("answer surface closing", function()
	World.it("clears the surface and answers the revision that closed it", {}, function(world)
		local session = open_with_answers(world)
		eq(world.engine.close_answer_surface(session), session + 1)
		eq(world.engine.is_visible(), false)
		eq(world.count("tooltip.hide_forced_silent"), 1)
	end)

	World.it("leaves a newer surface alone", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		open_with_answers(world)
		eq(world.engine.close_answer_surface(session), nil)
		eq(world.engine.is_visible(), true)
	end)

	World.it("answers no revision when the cleanup is refused or raises", {}, function(world)
		local session = world.engine.open_answer_surface(LABEL)
		world.core.cancel_streaming = function() return false end
		eq(world.engine.close_answer_surface(session), nil)
		local reset = world.engine.reset
		world.engine.reset = function() error("reset lost") end
		eq(world.engine.close_answer_surface(session + 1), nil)
		world.engine.reset = reset
		eq(world.logged("error", "Answer surface close did not commit"), 2)
	end)
end)

helpers.describe("local suggestion", function()
	World.it("paints the word as a prediction with the autocorrection tint", {}, function(world)
		local revision = world.engine.current_request_revision()
		eq(world.engine.show_local_suggestion("bonjour", accept), true)
		local view = world.calls_of("tooltip.show_predictions")[1]
		eq(view[1], { { deletes = 0, to_type = "bonjour", nw = "bonjour", chunks = {}, has_corrections = false,
			disable_bold = true, verbatim = true, on_accept = accept, local_suggestion = true } })
		eq(view[2], 1)
		eq(view[3], true)
		eq(view[4], nil)
		eq(view[5], "alt")
		eq(view[6], 2)
		eq(view[7], { "ctrl" })
		eq(view[8], { tint = "hotstring_autocorrect" })
		eq(view[9], nil)
		eq(view[10], 1)
		eq(view[11], revision + 1)
		eq(world.engine.current_request_revision(), revision + 1)
		eq(world.count("tooltip.reset_llm_timer"), 1)
		eq(world.engine.is_visible(), true)
		eq(world.engine.local_suggestion_visible(), true)
	end)

	World.it("shows with the AI previews off and cancels no typing pause", {}, function(world)
		world.engine.set_preview_ai_enabled(false)
		world.engine.start_timer(3)
		eq(world.engine.show_local_suggestion("bonjour", accept), true)
		eq(world.calls_of("tooltip.show_predictions")[1][3], true)
		eq(#world.armed(), 1)
	end)

	World.it("is told apart from an AI prediction and from an empty screen", {}, function(world)
		eq(world.engine.local_suggestion_visible(), false)
		open_with_answers(world)
		eq(world.engine.local_suggestion_visible(), false)
		world.engine.show_local_suggestion("bonjour", accept)
		world.engine.set_runtime_guard(function() return false end)
		eq(world.engine.local_suggestion_visible(), false, "nothing is visible while suspended")
	end)
end)

helpers.describe("local suggestion refusals", function()
	World.it("commits its paint only while it is current and the driver runs", {}, function(world)
		world.engine.show_local_suggestion("bonjour", accept)
		local guard = world.calls_of("tooltip.show_predictions")[1][12]
		eq(guard(), true)
		world.engine.set_runtime_guard(function() return false end)
		eq(guard(), false)
		world.engine.set_runtime_guard(nil)
		world.engine.reset()
		eq(guard(), false)
	end)

	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("offers nothing when its paint " .. label, {}, function(world)
			world.tooltip.show_predictions = show
			eq(world.engine.show_local_suggestion("bonjour", accept), false)
			eq(world.engine.is_visible(), false)
			eq(world.logged("error", "Local suggestion did not paint"), 1)
		end)
	end

	World.it("offers nothing when it was replaced or gets no countdown", {}, function(world)
		local show = world.tooltip.show_predictions
		world.tooltip.show_predictions = function() world.engine.reset(); return true end
		eq(world.engine.show_local_suggestion("bonjour", accept), false)
		eq(world.count("tooltip.reset_llm_timer"), 0)
		world.tooltip.show_predictions = show
		world.tooltip.reset_llm_timer = function() return false end
		eq(world.engine.show_local_suggestion("bonjour", accept), false)
		eq(world.engine.is_visible(), false)
	end)

	World.it("raises, at its caller, without a word or an action", {}, function(world)
		local engine = world.engine
		raises("test_engine_answer_surface", function() engine.show_local_suggestion("", accept) end)
		raises("a text is required", function() engine.show_local_suggestion("", accept) end)
		raises("a text is required", function() engine.show_local_suggestion(nil, accept) end)
		raises("test_engine_answer_surface", function() engine.show_local_suggestion("mot", nil) end)
		raises("on_accept must be a function", function() engine.show_local_suggestion("mot", nil) end)
	end)

	World.it("shows nothing while suspended or before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.show_local_suggestion("mot", accept), false)
		eq(world.logged("error", "'show_local_suggestion' called before M.init()"), 1)
		world.engine.init(world.state)
		world.engine.set_runtime_guard(function() return false end)
		eq(world.engine.show_local_suggestion("mot", accept), false)
		eq(world.count("tooltip.show_predictions"), 0)
	end)
end)
