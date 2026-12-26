--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_reentrant_admission.lua

--- ==============================================================================
--- MODULE: Prediction Admission Across Native Calls
--- DESCRIPTION:
--- Each native call of an admission can deliver another user action before it
--- returns. A request whose authority was revoked there sends nothing, and the
--- entry points refuse while a settings transaction holds the engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.after_hotstring"] = true }

local function native_context()
	return { app_id = "kate", title = "notes", native_identity = "window-1" }
end





-- ===============================================
-- ===============================================
-- ======= 1/ A Privacy Owner That Cancels =======
-- ===============================================
-- ===============================================

for name, port in pairs({ guard = "privacy_guard", context = "privacy_context" }) do
	World.it("sends nothing when the privacy " .. name .. " delivers a cancellation", { preferences = BASE },
		function(w)
			local cancels = 0
			local answers = {
				privacy_guard = function() return false end,
				privacy_context = native_context,
			}
			w.ports[port] = function()
				if cancels == 0 then
					cancels = 1
					w.engine.dismiss()
				end
				return answers[port]()
			end
			w.engine.init(w.ports)
			helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
			helpers.assert_eq(#w.chats, 0)
		end)
end





-- ================================================
-- ================================================
-- ======= 2/ A Focus Probe That Supersedes =======
-- ================================================
-- ================================================

for name, call in pairs({ first = 1, second = 2 }) do
	World.it("abandons the request cancelled by its " .. name .. " focus probe", { preferences = BASE }, function(w)
		w.on.focus = function()
			if w.focus_probes == call then w.engine.dismiss() end
		end
		helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
		helpers.assert_eq(#w.chats, 0)
		helpers.assert_eq(w.focus_probes, call, "an abandoned admission probes no further")
	end)
end





-- ============================================
-- ============================================
-- ======= 3/ A Settings Transaction =========
-- ============================================
-- ============================================

World.it("probes nothing for a request made during a settings transaction", { preferences = BASE }, function(w)
	w.take_scope()
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	helpers.assert_eq(w.secure_probes, 0)
	helpers.assert_eq(w.focus_probes, 0)
end)

World.it("refuses keystrokes and an expired preview during a settings transaction",
	{ preferences = BASE, disabled = true }, function(w)
		w.take_scope()
		w.logs = {}
		helpers.assert_eq(w.engine.on_char(" ", WORD, EDITOR), false)
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
		helpers.assert_eq(w.logs, {}, "a refused entry point does no work and explains none")
		helpers.assert_eq(w.focus_probes, 0)
	end)

World.it("sends nothing from a pause that ends during a settings transaction", { preferences = BASE }, function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scope = { pending = function() return false end }
	w.engine.acquire_configuration(w.scope)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 0)
end)





-- ===================================
-- ===================================
-- ======= 4/ What Typing Ends =======
-- ===================================
-- ===================================

World.it("withdraws a manual request and its offer at a keystroke with the AI off",
	{ preferences = BASE, disabled = true }, function(w)
		w.engine.predict(WORD, EDITOR)
		w.engine.on_char("a", WORD .. "a", EDITOR)
		helpers.assert_eq(w.cancels, { "ollama" })
		w.engine.predict(WORD, EDITOR)
		w.last().done(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER })
		w.engine.on_char("a", WORD .. "a", EDITOR)
		helpers.assert_eq(w.rows(), {})
	end)

World.it("stops the armed pause when the next keystroke shows a hotstring preview", { preferences = BASE },
	function(w)
		w.engine.on_char(" ", WORD, EDITOR)
		helpers.assert_eq(w.scheduler.activeCount(), 1)
		w.engine.on_char(" ", WORD .. " ", { app_id = "kate", hotstring_preview_visible = true })
		helpers.assert_eq(w.scheduler.activeCount(), 0)
		helpers.assert_eq(w.engine.is_predicting(), false)
	end)





-- ================================================
-- ================================================
-- ======= 5/ What A Restart Leaves Behind ========
-- ================================================
-- ================================================

World.it("forgets the pacing timer of the request a restart drops",
	{ preferences = { ["llm.trigger.min_request_interval_ms"] = 5000, ["llm.profiles.num_predictions"] = 2 } },
	function(w)
		w.engine.predict(WORD, EDITOR)
		w.last().done(ANSWER)
		w.engine.dismiss()
		w.engine.predict(WORD, EDITOR)
		helpers.assert_eq(w.scheduler.activeCount(), 1, "the request is held by the pacing timer")
		w.engine.init(w.ports)
		helpers.assert_eq(w.scheduler.activeCount(), 0)
		helpers.assert_eq(w.engine.note_user_activity("pointer"), false, "a restarted engine has nothing to cancel")
	end)

World.it("holds no response receipt its request dropped", {}, function(w)
	local seen = setmetatable({}, { __mode = "k" })
	seen[w.engine.capture_runtime_response()] = true
	collectgarbage("collect")
	collectgarbage("collect")
	helpers.assert_nil((next(seen)))
end)
