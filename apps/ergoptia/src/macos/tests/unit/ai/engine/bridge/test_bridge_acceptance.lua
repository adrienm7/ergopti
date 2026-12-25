--- tests/unit/ai/engine/bridge/test_bridge_acceptance.lua

--- ==============================================================================
--- MODULE: Bridge Prediction Acceptance Tests
--- DESCRIPTION:
--- What accepting a prediction does to the document and to the driver's picture
--- of it: the exact deletions and text handed to the injection choke point, the
--- two contexts kept in step, the record of what was replaced, and the chained
--- request, armed only after the text really settled. Every failure must either
--- type nothing at all or type the whole text once.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local INJECT = "expander.perform_text_replacement"

--- Runs one acceptance of a single prediction.
local function with_prediction(prediction, callback, options)
	with_world(function(world)
		world.predictions = { prediction }
		callback(world)
	end, options)
end

helpers.describe("AI bridge: accepting a prediction", function()
	helpers.it("replaces the tail through the choke point as one final AI output", function()
		with_prediction({ deletes = 2, to_type = "fé!", rewrite = true }, function(world)
			local emitted = nil
			world.on["utils.emit_text"] = function() return 3, "echo", "fé!", 0.5 end
			world.on[INJECT] = function(_, emit_action, buffer_action)
				emitted = table.pack(emit_action())
				helpers.assert_eq(world.state.buffer, "café", "the buffer follows the text, never precedes it")
				buffer_action()
				return true, world.transaction
			end
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			local calls = world.calls_of(INJECT)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq({ calls[1][1], calls[1][4], calls[1][5], calls[1][6] }, { 2, true, true, "llm" })
			helpers.assert_eq(world.calls_of("utils.emit_text")[1][1], "fé!")
			helpers.assert_eq({ emitted[1], emitted[2], emitted[3], emitted[4] }, { 3, "echo", "fé!", 0.5 },
				"the choke point needs the emitter's whole answer")
			helpers.assert_eq(world.state.buffer, "café!")
			helpers.assert_eq(world.state.llm_buffer, "un café!", "the AI context changes by the same edit")
		end, { buffer = "café", context = "un café" })
	end)

	helpers.it("ends the prediction before typing and chains after it", function()
		with_prediction({ deletes = 0, to_type = "more" }, function(world)
			world.bridge.apply_prediction(1)
			helpers.assert_eq(
				world.order("engine.consume", "engine.reset", INJECT, "metrics.log_llm_accepted", "synthetic.on_complete"),
				{ "engine.consume", "engine.reset", INJECT, "metrics.log_llm_accepted", "synthetic.on_complete" })
			helpers.assert_eq(world.calls_of("engine.consume")[1][1], 1)
		end)
	end)

	helpers.it("records the text, the whole offer, the choice and what it erased", function()
		with_world(function(world)
			world.predictions = { { deletes = 0, to_type = "a" }, { deletes = 2, to_type = "fé!", rewrite = true } }
			helpers.assert_eq(world.bridge.apply_prediction(2), true)
			local row = world.calls_of("metrics.log_llm_accepted")[1]
			helpers.assert_eq({ row.n, row[1], row[2], row[4], row[5], row[6] }, { 6, "fé!", nil, 2, 2, "fé" })
			helpers.assert_true(row[3] == world.predictions)
			helpers.assert_eq(world.logged("start"), { "Applying prediction #2: 'fé!' (2 deletion(s))." })
			helpers.assert_eq(world.logged("success"), { "Prediction #2 applied — buffer updated." })
		end, { buffer = "café", context = "un café" })
	end)

	helpers.it("a prediction that erases nothing records nothing erased", function()
		with_prediction({ to_type = "more" }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(world.calls_of(INJECT)[1][1], 0, "a missing count erases nothing")
			helpers.assert_eq(world.calls_of("metrics.log_llm_accepted")[1][6], "")
			helpers.assert_eq(world.state.buffer, "text more")
		end)
	end)

	helpers.it("a prediction of deletions alone types an empty text", function()
		with_prediction({ deletes = 1, rewrite = true }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(world.calls_of("utils.emit_text")[1][1], "")
			helpers.assert_eq(world.state.buffer, "text")
		end)
	end)

	helpers.it("the only character known is recorded when it is the one erased", function()
		with_prediction({ deletes = 1, to_type = "b", rewrite = true }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(world.calls_of("metrics.log_llm_accepted")[1][6], "a")
			helpers.assert_eq(world.state.buffer, "b")
		end, { buffer = "a", context = "a" })
	end)
end)

helpers.describe("AI bridge: joining a prediction to the typed text", function()
	helpers.it("a continuation does not repeat the word already begun", function()
		with_prediction({ deletes = 0, to_type = "texte" }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(world.state.buffer, "texte")
			helpers.assert_eq(world.state.llm_buffer, "texte")
		end, { buffer = "tex", context = "tex" })
	end)

	helpers.it("a continuation does not double the space already typed", function()
		with_prediction({ deletes = 0, to_type = " café" }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(world.calls_of("utils.emit_text")[1][1], "café")
			helpers.assert_eq(world.state.buffer, "un café")
		end, { buffer = "un ", context = "un " })
	end)

	for _, kind in ipairs({ "rewrite", "verbatim" }) do
		helpers.it("a " .. kind .. " is applied exactly, even when it repeats the buffer's tail", function()
			with_prediction({ deletes = 0, to_type = "texte", [kind] = true }, function(world)
				helpers.assert_eq(world.bridge.apply_prediction(1), true)
				helpers.assert_eq(world.calls_of("utils.emit_text")[1][1], "texte")
				helpers.assert_eq(world.calls_of(INJECT)[1][1], 0)
				helpers.assert_eq(world.state.buffer, "textexte")
				helpers.assert_eq(world.count("utils.resolve_prediction_overlap"), 0)
			end, { buffer = "tex", context = "tex" })
		end)
	end

	helpers.it("the tooltip accepts the row it names and learns the outcome", function()
		with_world(function(world)
			world.predictions = { { to_type = "a" }, { to_type = "b" } }
			helpers.assert_eq(world.accept_from_tooltip(2), true)
			helpers.assert_eq(world.calls_of("engine.consume")[1][1], 2)
			helpers.assert_eq(world.accept_from_tooltip(3), false)
		end)
	end)
end)

helpers.describe("AI bridge: an acceptance refused before any output", function()
	helpers.it("needs an initialised bridge", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			world.assert_logged("error", "'apply_prediction' called before M.init()")
			helpers.assert_eq(world.count("engine.consume"), 0)
		end, { init = false })
	end)

	helpers.it("takes nothing from the engine while an action is in flight", function()
		with_prediction({ to_type = "more" }, function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			helpers.assert_eq(world.count("engine.consume"), 0)
		end)
	end)

	helpers.it("does nothing for a row that does not exist", function()
		with_prediction({ to_type = "more" }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(2), false)
			helpers.assert_eq(world.count("engine.reset"), 0)
			helpers.assert_eq(world.count(INJECT), 0)
		end)
	end)

	local overlap_failures = {
		{ name = "raises", overlap = function() error("overlap broke") end, reason = "overlap broke" },
		{ name = "gives no deletion count", overlap = function() return nil, "text" end, reason = "invalid nil result" },
		{ name = "gives no text", overlap = function() return 0, nil end, reason = "invalid nil result" },
	}
	for _, case in ipairs(overlap_failures) do
		helpers.it("an overlap rule that " .. case.name .. " types nothing and closes the tooltip", function()
			with_prediction({ to_type = "more" }, function(world)
				world.on["utils.resolve_prediction_overlap"] = case.overlap
				helpers.assert_eq(world.bridge.apply_prediction(1), false)
				world.assert_logged("error", "Prediction overlap resolution failed; output rejected before injection: ")
				world.assert_logged("error", case.reason)
				helpers.assert_eq(world.count(INJECT), 0)
				helpers.assert_eq(world.count("engine.reset"), 1)
				helpers.assert_eq(world.state.buffer, "text ")
			end)
		end)
	end
end)

helpers.describe("AI bridge: an acceptance refused on a wrong picture of the field", function()
	helpers.it("a deletion count larger than the known text types nothing and forgets the context", function()
		with_prediction({ deletes = 99, to_type = "more", rewrite = true }, function(world)
			world.bridge.set_llm_reset_on_nav(false)
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			helpers.assert_eq(world.logged("error"), { "Prediction cursor context is invalid; output rejected"
				.. " before injection: delete count exceeds buffer codepoint length." })
			helpers.assert_eq(world.count(INJECT), 0)
			helpers.assert_eq(world.count("engine.reset"), 1)
			helpers.assert_eq({ world.state.buffer, world.state.llm_buffer, world.state.start_is_word_boundary },
				{ "", "", false }, "a picture of the field proven wrong is worth nothing")
		end)
	end)

	-- Both refusals clean the tooltip up, and a cleanup that fails is a second,
	-- separate problem of its own.
	local cleanups = {
		{ name = "overlap", reason = "Prediction overlap failure cleanup did not commit (result: ",
			arrange = function(world) world.on["utils.resolve_prediction_overlap"] = function() return nil, nil end end },
		{ name = "context", reason = "Invalid prediction context cleanup did not commit (result: ",
			arrange = function(world) world.predictions[1].deletes = 99; world.predictions[1].rewrite = true end },
	}
	for _, case in ipairs(cleanups) do
		helpers.it("a failed cleanup after a refused " .. case.name .. " is reported too", function()
			for detail, reset in pairs({ ["false"] = function() return false end,
				["reset broke"] = function() error("reset broke") end }) do
				with_prediction({ to_type = "more" }, function(world)
					case.arrange(world)
					world.bridge.reset_predictions = reset
					helpers.assert_eq(world.bridge.apply_prediction(1), false)
					local errors = world.logged("error")
					helpers.assert_eq(#errors, 2)
					helpers.assert_true(errors[2]:find(case.reason, 1, true) == 1, errors[2])
					helpers.assert_true(errors[2]:find(detail, 1, true) ~= nil, errors[2])
				end)
			end
		end)
	end
end)

helpers.describe("AI bridge: an acceptance another module fails", function()
	helpers.it("a reset that raises types nothing", function()
		with_prediction({ to_type = "more" }, function(world)
			world.bridge.reset_predictions = function() error("reset broke") end
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			world.assert_logged("error", "Prediction acceptance reset raised before output: ")
			world.assert_logged("error", "reset broke")
			helpers.assert_eq(world.count(INJECT), 0)
		end)
	end)

	helpers.it("an injection refused by the choke point is no acceptance", function()
		with_prediction({ to_type = "more" }, function(world)
			world.on[INJECT] = function() return false end
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			helpers.assert_eq(world.logged("error"),
				{ "Prediction #1 could not be injected; action was not accepted." })
			helpers.assert_eq(world.count("metrics.log_llm_accepted"), 0)
			helpers.assert_eq(world.count("synthetic.on_complete"), 0)
			helpers.assert_eq(world.logged("success"), {})
			helpers.assert_eq(world.state.buffer, "text ")
		end)
	end)

	helpers.it("a statistic that cannot be written does not undo the typed text", function()
		with_prediction({ to_type = "more" }, function(world)
			world.on["metrics.log_llm_accepted"] = function() error("disk full") end
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			world.assert_logged("error", "Prediction acceptance telemetry raised after text commit: ")
			world.assert_logged("error", "disk full")
			helpers.assert_eq(world.count("synthetic.on_complete"), 1)
		end)
	end)
end)

helpers.describe("AI bridge: an acceptance whose cleanup did not commit", function()
	--- Accepts one prediction while the first reset answers false, recording how
	--- the later resets were asked.
	local function accept_with_failed_cleanup(callback, before)
		with_prediction({ to_type = "more" }, function(world)
			local asked = {}
			world.later_reset = function() return true end
			world.bridge.reset_predictions = function(...)
				asked[#asked + 1] = table.pack(...)
				if #asked == 1 then return false end
				return world.later_reset()
			end
			if before then before(world) end
			helpers.assert_eq(world.bridge.apply_prediction(1), true, "the user's text is typed all the same")
			callback(world, asked)
		end)
	end

	local INCOMPLETE = "Prediction acceptance cleanup remains incomplete; text will apply without chaining."

	helpers.it("types the text, chains nothing and retries the cleanup a tick later", function()
		accept_with_failed_cleanup(function(world, asked)
			helpers.assert_eq(world.state.buffer, "text more")
			helpers.assert_eq(world.count("synthetic.on_complete"), 0)
			helpers.assert_eq(world.logged("error"), { INCOMPLETE })
			helpers.assert_eq(#asked, 1, "the retry waits for the callback to return")
			world.turn()
			helpers.assert_eq(#asked, 2)
			helpers.assert_eq(asked[2][1], true, "the retry is no dismissal of the user")
			helpers.assert_eq(world.logged("error"), { INCOMPLETE })
		end)
	end)

	helpers.it("the retry is named when it will not stop", function()
		accept_with_failed_cleanup(function(world)
			world.clear()
			world.refuse_timer_stops()
			helpers.assert_eq(world.bridge.reset_for_teardown(), false)
			helpers.assert_eq(world.logged("error"),
				{ "Deferred prediction timer 'post-accept cleanup retry' remains owned: false" })
		end)
	end)

	for detail, reset in pairs({ ["false"] = function() return false end,
		["still broken"] = function() error("still broken") end }) do
		helpers.it("reports a retry that fails with " .. detail, function()
			accept_with_failed_cleanup(function(world)
				world.later_reset = reset
				world.clear()
				world.turn()
				world.assert_logged("error", "Deferred post-accept cleanup did not commit (result: ")
				world.assert_logged("error", detail)
			end)
		end)
	end

	helpers.it("reports a retry that cannot be scheduled", function()
		for detail, refuse in pairs({
			["table"] = function(world) world.refuse_timers() end,
			["scheduler broke"] = function(world)
				world.scheduler.after = function() error("scheduler broke") end
			end,
		}) do
			accept_with_failed_cleanup(function(world)
				local errors = world.logged("error")
				helpers.assert_eq(#errors, 2)
				helpers.assert_true(errors[2]:find("Post-accept cleanup retry could not be scheduled (result: ", 1, true) == 1,
					errors[2])
				helpers.assert_true(errors[2]:find(detail, 1, true) ~= nil, errors[2])
				helpers.assert_eq(world.count("synthetic.on_complete"), 0)
			end, refuse)
		end
	end)
end)

helpers.describe("AI bridge: the request chained to an acceptance", function()
	--- Accepts one prediction and leaves its replacement about to settle.
	local function with_accepted(callback)
		with_prediction({ to_type = "more" }, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(#world.calls_of("synthetic.on_complete"), 1)
			helpers.assert_true(world.calls_of("synthetic.on_complete")[1][1] == world.transaction,
				"the chain waits for this very replacement")
			helpers.assert_eq(world.count("engine.arm_chain"), 0, "nothing chains before the text settled")
			world.clear()
			callback(world)
		end)
	end

	helpers.it("is armed, then signalled by F16, once the text settled", function()
		with_accepted(function(world)
			world.complete(world.transaction, "complete")
			helpers.assert_eq(world.order("engine.arm_chain", "synthetic.emit_loopback_key_stroke"),
				{ "engine.arm_chain", "synthetic.emit_loopback_key_stroke" })
			local signal = world.calls_of("synthetic.emit_loopback_key_stroke")[1]
			helpers.assert_eq({ signal[1], signal[2], signal[3] }, { {}, "f16", 0 })
			helpers.assert_eq(world.logged("debug"), { "F16 signal sent after replacement completion — LLM chain pending." })
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	for name, arrange in pairs({
		["a replacement that did not complete"] = function() return "cancelled" end,
		["a keymap restarted meanwhile"] = function(world)
			world.state.lifecycle_generation = world.state.lifecycle_generation + 1
			return "complete"
		end,
		["a newer action in flight"] = function(world) world.quarantine(); return "complete" end,
	}) do
		helpers.it("is not armed after " .. name, function()
			with_accepted(function(world)
				world.complete(world.transaction, arrange(world))
				helpers.assert_eq(world.count("engine.arm_chain"), 0)
				helpers.assert_eq(world.count("synthetic.emit_loopback_key_stroke"), 0)
			end)
		end)
	end

	helpers.it("sends no signal when the engine did not take the chain", function()
		for detail, answer in pairs({ ["false"] = function() return false end,
			["chain broke"] = function() error("chain broke") end }) do
			with_accepted(function(world)
				world.on["engine.arm_chain"] = answer
				world.complete(world.transaction, "complete")
				world.assert_logged("error", "Prediction applied, but LLM chain ownership did not commit (result: ")
				world.assert_logged("error", detail)
				helpers.assert_eq(world.count("synthetic.emit_loopback_key_stroke"), 0)
			end)
		end
	end)

	helpers.it("reports a signal that could not be sent", function()
		for detail, answer in pairs({ ["false"] = function() return false end,
			["event tap broke"] = function() error("event tap broke") end }) do
			with_accepted(function(world)
				world.on["synthetic.emit_loopback_key_stroke"] = answer
				world.complete(world.transaction, "complete")
				world.assert_logged("error",
					"Prediction applied; F16 signal failed, so the owned fallback remains active (result: ")
				world.assert_logged("error", detail)
				helpers.assert_eq(world.logged("debug"), {}, "no line may claim the signal left")
			end)
		end
	end)

	helpers.it("a completion that cannot be watched is reported and keeps the acceptance", function()
		with_prediction({ to_type = "more" }, function(world)
			world.on["synthetic.on_complete"] = function() error("already completed") end
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			world.assert_logged("error", "Prediction applied, but completion-gated F16 registration failed: ")
			world.assert_logged("error", "already completed")
		end)
	end)
end)

helpers.describe("AI bridge: a candidate its owner applies", function()
	--- @param accept function|any The candidate's on_accept.
	local function with_owned(accept, callback)
		with_prediction({ deletes = 3, to_type = "déjà", on_accept = accept }, callback)
	end

	helpers.it("hands the text over after the tooltip closed, and types nothing itself", function()
		local received = {}
		local closed_first = nil
		local seen_world = nil
		with_owned(function(...)
			received[#received + 1] = table.pack(...)
			closed_first = seen_world.count("engine.reset") == 1
			return true
		end, function(world)
			seen_world = world
			helpers.assert_eq(world.bridge.apply_prediction(1), true)
			helpers.assert_eq(#received, 1)
			helpers.assert_eq({ received[1].n, received[1][1] }, { 1, "déjà" })
			helpers.assert_eq(closed_first, true)
			helpers.assert_eq(world.count(INJECT), 0)
			helpers.assert_eq(world.state.buffer, "text ")
			helpers.assert_eq(world.logged("start"), { "Handing candidate #1 to its owner (6 byte(s))." })
			helpers.assert_eq(world.logged("success"), { "Candidate #1 handed to its owner." })
		end)
	end)

	helpers.it("a cleanup that fails is reported and the text still reaches its owner", function()
		for detail, reset in pairs({ ["false"] = function() return false end,
			["reset broke"] = function() error("reset broke") end }) do
			local received = nil
			with_owned(function(text) received = text; return true end, function(world)
				world.bridge.reset_predictions = reset
				helpers.assert_eq(world.bridge.apply_prediction(1), true)
				world.assert_logged("error", "Candidate #1 acceptance cleanup did not commit (result: ")
				world.assert_logged("error", detail)
				helpers.assert_eq(received, "déjà")
			end)
		end
	end)

	helpers.it("an owner that raises did not apply it", function()
		with_owned(function() error("selection lost") end, function(world)
			helpers.assert_eq(world.bridge.apply_prediction(1), false)
			world.assert_logged("error", "Candidate #1 owner raised: ")
			world.assert_logged("error", "selection lost")
			helpers.assert_eq(world.logged("warn"), {})
			helpers.assert_eq(world.logged("success"), {})
		end)
	end)

	helpers.it("only an exact true means the owner applied it", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_owned(function() return answer end, function(world)
				helpers.assert_eq(world.bridge.apply_prediction(1), false)
				helpers.assert_eq(world.logged("warn"), { "Candidate #1 was refused by its owner." })
				helpers.assert_eq(world.logged("success"), {})
			end)
		end
	end)

	helpers.it("a malformed candidate is a caller's bug, raised before anything changes", function()
		for _, malformed in ipairs({
			{ on_accept = "apply", to_type = "text" },
			{ on_accept = function() return true end, to_type = 12 },
			{ on_accept = false, to_type = "text" },
		}) do
			with_prediction(malformed, function(world)
				local ok, message = pcall(world.bridge.apply_prediction, 1)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(message, "a candidate's on_accept must be a function with a text to apply")
				helpers.assert_eq(world.count("engine.reset"), 0)
				helpers.assert_eq(world.count(INJECT), 0)
			end)
		end
	end)
end)
