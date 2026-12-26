--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_model_offer.lua

--- ==============================================================================
--- MODULE: Missing Model Offers
--- DESCRIPTION:
--- The download the engine offers when Ollama lacks the model: the consent the
--- dialog reads stays valid only for the action, the switches and the server it
--- was asked under, and the one reset the dialog's own restoration causes does
--- not revoke it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local MISSING = { reason = "model_missing", model = "m", base_url = World.ORIGIN }
local OK = { ok = true }

--- Runs one case at the moment the offer is made, then settles the offer.
--- @param name string The case.
--- @param verdict table What the offer answers: { handled, downloading }, or { raises }.
--- @param body function body(world, options) while the dialog is open.
--- @param after function|nil after(world, options) once the offer returned.
local function it(name, verdict, body, after)
	World.it(name, { world = { vision_config = nil } }, function(w)
		w.ports.capture_screen = function(_, _, on_done)
			w.finish_capture = on_done
			return { path = "/nonexistent/x.png", cancel = function() end, discard = function() return true end }
		end
		w.engine.init(w.ports)
		w.logs = {}
		local options, checked, failure
		w.on.model_offer = function(_, given)
			options = given
			-- Kept for later: the engine catches what an offer raises
			checked, failure = pcall(body, w, given)
			if verdict.raises then error(verdict.raises) end
			return verdict[1], verdict[2]
		end
		local Writer = require("core.text.engine.toml_codec.writer")
		local read = Writer.read_classified
		Writer.read_classified = function(path, ...)
			if path == "/nonexistent/x.png" then return "pixels", "ok" end
			return read(path, ...)
		end
		local ok, err = pcall(function()
			helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
			w.finish_capture({ status = "ok", scaled = true })
			w.vision_sends[1].done(nil, MISSING)
			helpers.assert_eq(#w.offers, 1)
			if not checked then error(failure, 0) end
			if after then after(w, options) end
		end)
		Writer.read_classified = read
		if not ok then error(err, 0) end
	end)
end





-- ================================
-- ================================
-- ======== 1/ The Consent ========
-- ================================
-- ================================

it("holds while nothing changed, and through the download", { true, true }, function(_, options)
	helpers.assert_eq(options.current(), true)
end, function(w, options)
	helpers.assert_eq(options.current(), true)
	helpers.assert_eq(w.notices, {})
	options.on_complete()
	helpers.assert_eq(options.current(), false)
end)

it("ends with the dialog when nothing is downloaded", { true, false }, function() end, function(_, options)
	helpers.assert_eq(options.current(), false)
end)

for name, change in pairs({
	["the user typed"] = function(w) w.engine.dismiss() end,
	["a screen action was dropped"] = function(w) w.engine.drop_vision("typing") end,
	["a tone step was dropped"] = function(w) w.engine.drop_tone("typing") end,
	["the agent was withdrawn"] = function(w) w.engine.drop_agent_triage("typing") end,
	["the daemon was paused"] = function(w) w.paused = true end,
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
}) do
	it("is revoked when " .. name, { true, true }, function(w, options)
		change(w)
		helpers.assert_eq(options.current(), false)
	end)
end

it("is revoked when the server's address changed", { true, true }, function(w, options)
	w.engine.get_base_url = function() return "http://elsewhere" end
	helpers.assert_eq(options.current(), false)
end)

it("is revoked when the AI is switched off", { true, true }, function(w, options)
	helpers.assert_eq(w.engine.disable(), true)
	helpers.assert_eq(options.current(), false)
end)





-- =========================================
-- =========================================
-- ======= 2/ The Dialog's Own Reset =======
-- =========================================
-- =========================================

it("survives the one reset of the dialog's restoration", { true, true }, function(w, options)
	options.modal_observer("before", OK)
	w.engine.cancel()
	helpers.assert_eq(options.current(), true)
	options.modal_observer("after", OK)
	helpers.assert_eq(options.current(), true)
	w.engine.cancel()
	helpers.assert_eq(options.current(), false, "a reset outside the dialog revokes it")
end)

it("is revoked by a second reset during the restoration", { true, true }, function(w, options)
	options.modal_observer("before", OK)
	w.engine.cancel()
	w.engine.cancel()
	helpers.assert_eq(options.current(), false)
end)

for name, receipt in pairs({ ["no receipt"] = "ok", ["a refused receipt"] = { ok = false } }) do
	it("is revoked by a restoration beginning with " .. name, { true, true }, function(_, options)
		options.modal_observer("before", receipt)
		helpers.assert_eq(options.current(), false)
	end)
	it("is revoked by a restoration ending with " .. name, { true, true }, function(_, options)
		options.modal_observer("before", OK)
		options.modal_observer("after", receipt)
		helpers.assert_eq(options.current(), false)
	end)
end

it("is revoked by a restoration that begins after a change", { true, true }, function(w, options)
	w.paused = true
	options.modal_observer("before", OK)
	w.paused = false
	helpers.assert_eq(options.current(), false)
end)

it("is revoked by a restoration that ends after a change", { true, true }, function(w, options)
	options.modal_observer("before", OK)
	w.paused = true
	options.modal_observer("after", OK)
	w.paused = false
	helpers.assert_eq(options.current(), false)
end)

it("is revoked by a refused dialog", { true, true }, function(_, options)
	options.modal_observer("refused")
	helpers.assert_eq(options.current(), false)
end)

it("does not cover a reset once the offer returned", { true, true }, function(_, options)
	options.modal_observer("before", OK)
end, function(w, options)
	w.engine.cancel()
	helpers.assert_eq(options.current(), false)
end)





-- ==================================
-- ==================================
-- ========= 3/ Its Outcome =========
-- ==================================
-- ==================================

it("tells the user when the offer fails, and logs it", { raises = "no dialog host" }, function() end, function(w)
	helpers.assert_eq(w.notices, { w.text("llm.vision.read_failed") })
	w.assert_logged("warn", "Missing-model offer failed: ")
	w.assert_logged("warn", "no dialog host")
end)

it("leaves a newer consent alone when an older one retires", { true, true }, function() end, function(w, options)
	w.on.model_offer = function() return true, true end
	w.engine.read_screen("llm_screen_region", "local")
	w.finish_capture({ status = "ok", scaled = true })
	w.vision_sends[2].done(nil, MISSING)
	local newer = w.offers[2].options
	options.on_retired()
	helpers.assert_eq(newer.current(), true)
	newer.on_retired()
	helpers.assert_eq(newer.current(), false)
end)

it("offers the text model's download for an answer, and leaves nothing running", { true, false }, function() end, function(w)
	w.on.model_offer = function() return true end
	w.engine.read_screen("llm_screen_region", "local")
	w.finish_capture({ status = "ok", scaled = true })
	w.vision_sends[2].done("SCREEN: x")
	w.last().done(nil, MISSING)
	helpers.assert_eq(#w.offers, 2)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.notices, {})
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, {})
end)
