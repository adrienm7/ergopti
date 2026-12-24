--- tests/unit/ai/engine/prediction/test_engine_a_answers.lua

--- ==============================================================================
--- MODULE: Screen Answers On Offer
--- DESCRIPTION:
--- From the vision model's transcription to the answers the tooltip offers: they
--- are asked in vision.json's order, each checked before it leaves, and a pause,
--- a newer action or a missing model ends the flow without typing anything. Also
--- the wait for a provider's access token.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")
local Writer = require("core.text.engine.toml_codec.writer")

local PATH = "/nonexistent/screen.png"
local READ_FAILED = "llm.vision.read_failed"
local SCREEN = "SCREEN: On se voit à 14h ?"
local MISSING = { reason = "model_missing", model = "m", base_url = World.ORIGIN }

--- Presses an action and finishes its capture; returns the vision request.
local function capture(w, action)
	local read = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path == PATH then return "pixels", "ok" end
		return read(path, ...)
	end
	local ok, started = pcall(w.engine.read_screen, action or "llm_screen_region", "local")
	Writer.read_classified = read
	helpers.assert_eq({ ok, started }, { true, true })
	return w.vision_sends[#w.vision_sends]
end

--- Runs one case with a capture surface that answers at once.
local function it(name, opts, body)
	World.it(name, opts, function(w)
		w.ports.capture_screen = function(_, _, on_done)
			on_done({ status = "ok", scaled = true })
			return { path = PATH, cancel = function() end, discard = function() return true end }
		end
		w.engine.init(w.ports)
		w.logs = {}
		body(w)
	end)
end

--- Runs an action up to its first answer request.
local function ask(w, action)
	capture(w, action).done(SCREEN)
	return w.last()
end

--- The answers vision.json lists.
local function listed(name) return require("ai.engine.prediction.vision_request").config()[name] end





-- ====================================
-- ====================================
-- ======= 1/ The Transcription =======
-- ====================================
-- ====================================

for name, answer in pairs({ ["fails"] = { nil, "HTTP 500" }, ["holds no screen block"] = { "désolé" }, ["is empty"] = {} }) do
	it("tells the user when the transcription " .. name, {}, function(w)
		capture(w).done(answer[1], answer[2])
		helpers.assert_eq(w.notices, { w.text(READ_FAILED) })
		helpers.assert_eq(#w.chats, 0)
		helpers.assert_eq(w.visible, false)
		if answer[2] then w.assert_logged("warn", "Vision request failed: ")
		else w.assert_logged("warn", "Vision answer dropped: no SCREEN: block (" .. #(answer[1] or "") .. " chars).") end
		w.engine.drop_vision("test")
		helpers.assert_eq(w.vision_cancels, 0, "the request is over")
	end)
end

it("drops the transcription once Ergoptia is paused", {}, function(w)
	local sent = capture(w)
	w.paused = true
	sent.done(SCREEN)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.notices, {})
	w.assert_logged("info", "Screen transcription dropped: the AI was paused or switched off while it ran.")
end)

it("ignores the transcription of a dropped action", {}, function(w)
	local sent = capture(w)
	w.engine.drop_vision("typing")
	sent.done(SCREEN)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("info", "Screen transcription ignored: a newer action or an edit superseded it.")
end)

for name, change in pairs({ closed = function(w) w.close() end, reconfigured = function(w) w.take_scope() end }) do
	it("ignores in silence what arrives once the engine is " .. name, {}, function(w)
		local sent = capture(w)
		change(w)
		w.logs = {}
		sent.done(SCREEN)
		helpers.assert_eq(#w.chats, 0)
		helpers.assert_eq(w.logs, {})
	end)
	it("ignores in silence an answer that arrives once the engine is " .. name, {}, function(w)
		local chat = ask(w)
		change(w)
		w.logs = {}
		chat.done("ANSWER: Oui")
		helpers.assert_eq({ #w.chats, #w.rows(), #w.logs }, { 1, 0, 0 })
	end)
end

it("offers the vision model's download instead of a notice", {}, function(w)
	w.on.model_offer = function() return true end
	capture(w).done(nil, MISSING)
	helpers.assert_eq(#w.offers, 1)
	helpers.assert_true(rawequal(w.offers[1].failure, MISSING))
	helpers.assert_eq(w.notices, {})
	w.on.model_offer = function() return false end
	capture(w).done(nil, MISSING)
	helpers.assert_eq(w.notices, { w.text(READ_FAILED) }, "an offer that was not handled is told")
	local sent = capture(w)
	w.paused = true
	sent.done(nil, MISSING)
	helpers.assert_eq(#w.offers, 2, "nothing is offered over a pause")
end)

it("needs a text backend for the answers", {}, function(w)
	local sent = capture(w)
	w.model = nil
	sent.done(SCREEN)
	helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.backend_not_ready") })
	helpers.assert_eq(w.visible, false)
end)





-- ================================
-- ================================
-- ======== 2/ The Answers ========
-- ================================
-- ================================

for action, list in pairs({ llm_screen_region = "answers", llm_screen_error = "error_answers" }) do
	it("asks for each of " .. action .. "'s answers in order", { preferences = { ["llm.generation.temperature"] = 0.6 } }, function(w)
		local answers, texts = listed(list), {}
		capture(w, action).done("<think>hum</think>" .. SCREEN)
		w.assert_logged("info", "Requesting " .. #answers .. " screen answer(s) (backend=ollama, model=local-model).")
		for index, answer in ipairs(answers) do
			helpers.assert_eq(#w.chats, index)
			local chat = w.last()
			helpers.assert_eq({ chat.target, chat.model }, { World.ORIGIN, "local-model" })
			helpers.assert_eq(chat.messages, {
				{ role = "system", content = (answer.prompt:gsub("{language}", "fr")) },
				{ role = "user", content = "SCREEN:\nOn se voit à 14h ?" },
			})
			helpers.assert_eq({ chat.opts.stream, chat.opts.verify_local_model, chat.opts.temperature, chat.opts.line_mode, chat.opts.max_tokens },
				{ false, true, 0.6, false, 600 })
			helpers.assert_true(type(chat.opts.runtime_response) == "table")
			texts[index] = "réponse " .. index
			chat.done("<think>hum</think>ANSWER: " .. texts[index])
			helpers.assert_eq(w.shows[#w.shows].rows, texts)
			helpers.assert_eq(w.shows[#w.shows].loading, index < #answers)
		end
		helpers.assert_eq(#w.chats, #answers)
		helpers.assert_eq(w.rows(), texts)
		helpers.assert_eq(w.engine.get_suggestions()[1].deletes, 0)
		local context = w.offered[1].context
		helpers.assert_eq({ context.profile, context.model, context.input_chars, context.focus }, { action, "local-model", 0, World.FOCUS })
		w.assert_logged("info", "Screen answers on offer: " .. #answers .. " of " .. #answers .. ".")
		w.engine.dismiss()
		helpers.assert_eq(w.cancels, {}, "nothing is left in flight")
	end)
end

it("goes on after an answer that failed or was unusable", {}, function(w)
	local shows
	ask(w).done(nil, "HTTP 500")
	shows = #w.shows
	helpers.assert_eq(#w.chats, 2)
	w.last().done("Oui")
	helpers.assert_eq(#w.shows, shows, "nothing to draw yet")
	w.last().done("ANSWER: Oui")
	helpers.assert_eq(w.rows(), { "Oui" })
	w.assert_logged("warn", "Screen answer 'reply' failed: ")
	w.assert_logged("warn", "Screen answer 'translate' dropped: no ANSWER: block (3 chars).")
	w.assert_logged("info", "Screen answers on offer: 1 of 3.")
end)

it("tells the user when no answer was usable", {}, function(w)
	ask(w)
	for _ = 1, 3 do w.last().done(nil) end
	helpers.assert_eq(w.notices, { w.text(READ_FAILED) })
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.assert_logged("warn", "dropped: no ANSWER: block (0 chars).", 3)
	w.assert_logged("warn", "Screen reading produced no answer.")
end)

it("ignores an answer once the user typed", {}, function(w)
	local chat = ask(w)
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, { "ollama" })
	chat.done("ANSWER: Oui")
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.rows(), {})
	w.assert_logged("info", "Screen answer 'reply' ignored: a newer action or an edit superseded it.")
end)

it("replaces its own answers still running, and says so", {}, function(w)
	ask(w)
	w.engine.predict("x")
	local sent = capture(w)
	helpers.assert_eq(w.cancels, { "ollama" })
	w.engine.predict(w.buffer)
	sent.done(SCREEN)
	helpers.assert_eq(w.cancels, { "ollama", "ollama" })
	w.assert_logged("info", "Shortcut 'llm_screen_region' pressed again: the request in flight is superseded.")
	helpers.assert_eq(w.last().messages[2].content, "SCREEN:\nOn se voit à 14h ?")
end)

it("replaces an offer and a pending timer", {}, function(w)
	local sent = capture(w)
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	local offered = #w.dismissed
	sent.done(SCREEN)
	helpers.assert_eq(#w.dismissed, offered + 1)
end)





-- ======================================
-- ======================================
-- ======= 3/ Before Each Request =======
-- ======================================
-- ======================================

--- Puts a privacy guard in place, answering w.private.
local function guard(w)
	w.ports.privacy_guard = function()
		local hook = w.on.guard
		if hook then hook() end
		return w.private == true
	end
	w.engine.init(w.ports)
	w.logs = {}
end

it("asks for nothing more once the field became private", {}, function(w)
	guard(w)
	local chat = ask(w)
	w.private = true
	chat.done("ANSWER: Oui")
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.rows(), {})
	w.assert_logged("info", "Screen answers dropped: global text privacy no longer admits the request.")
end)

for name, change in pairs({ ["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end, ["the user typed"] = function(w) w.engine.dismiss() end }) do
	it("asks for nothing more when " .. name .. " during the privacy check", {}, function(w)
		guard(w)
		local chat = ask(w)
		w.on.guard = function() w.on.guard = nil; w.private = true; change(w); w.hides = 0 end
		chat.done("ANSWER: Oui")
		helpers.assert_eq(#w.chats, 1)
		helpers.assert_eq(w.hides, 0, "the older offer hides nothing")
		w.assert_logged("info", "Screen answers dropped", 0)
	end)
	it("checks nothing more when " .. name .. " as an answer was drawn", {}, function(w)
		guard(w)
		local chat = ask(w)
		local checks = 0
		w.on.show = function() w.on.show = nil; change(w); w.on.guard = function() checks = checks + 1 end end
		chat.done("ANSWER: Oui")
		helpers.assert_eq({ #w.chats, checks }, { 1, 0 })
	end)
end

it("counts for the minimum interval of the next automatic prediction", {
	preferences = { ["llm.trigger.min_request_interval_ms"] = 500 },
}, function(w)
	ask(w)
	w.engine.predict(w.buffer)
	w.engine.dismiss()
	local chats = #w.chats
	w.engine.predict(w.buffer)
	helpers.assert_eq(#w.chats, chats)
	helpers.assert_eq(w.scheduler.activeCount(), 1)
end)





-- ======================================
-- ======================================
-- ======= 4/ Waiting For A Token =======
-- ======================================
-- ======================================

--- Presses an action whose provider still fetches its access token.
local function wait_for_token(w)
	w.defer_target = true
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	w.assert_logged("info", "Screen reading waits for the access token of 'local'.")
	helpers.assert_eq(#w.vision_sends, 0)
	return w.targets[#w.targets].settle
end

it("captures once the token arrived, withdrawing the prediction at once", {}, function(w)
	w.engine.on_char(" ", w.buffer, { app_id = "kate" })
	wait_for_token(w)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.engine.drop_vision("test")
	w.engine.predict(w.buffer)
	w.logs = {}
	local settle = wait_for_token(w)
	helpers.assert_eq(w.cancels, { "ollama" })
	settle(w.vision_target)
	helpers.assert_eq(#w.vision_sends, 0, "its image is the case's unreadable file")
	w.assert_logged("info", "Screen reading requested")
end)

it("replaces the offer while it waits", {}, function(w)
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	wait_for_token(w)
	helpers.assert_eq(w.rows(), {})
end)

it("tells the user when the token is refused, and forgets the action", {}, function(w)
	wait_for_token(w)(nil, "HTTP 400")
	helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.backend_not_ready") })
	w.assert_logged("warn", "Screen reading refused: HTTP 400.")
	w.engine.drop_vision("test")
	w.assert_logged("info", "Screen reading dropped", 0)
end)

for name, change in pairs({ ["was dropped"] = function(w) w.engine.drop_vision("typing") end,
	["outlived the engine"] = function(w) w.close() end, ["met a settings transaction"] = function(w) w.take_scope() end }) do
	it("captures nothing for a token whose action " .. name, {}, function(w)
		local settle = wait_for_token(w)
		change(w)
		w.logs = {}
		settle(w.vision_target)
		helpers.assert_eq(w.logged("info", "Screen reading requested"), 0)
		w.assert_logged("info", "Screen reading's access token arrived after the action was dropped.")
		w.engine.drop_vision("test")
		w.assert_logged("info", "Screen reading dropped", 0)
	end)
end
