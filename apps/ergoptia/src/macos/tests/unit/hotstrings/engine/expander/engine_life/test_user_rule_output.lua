--- tests/unit/hotstrings/engine/expander/engine_life/test_user_rule_output.lua

--- ==============================================================================
--- MODULE: What A Dynamic Or Programmable Hotstring Types
--- DESCRIPTION:
--- The replacement asked for an injected text, the typed context it leaves, the
--- refusal of an impossible erase, and the external transaction ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local RULE = { suffix = ";x" }

--- Records what the replacement owner is asked, running its buffer update.
local function with_replacement(body)
	World.with(function(w)
		assert(w.keymap.start() == true)
		local Expander = require("hotstrings.engine.expander.expander")
		local original = Expander.perform_text_replacement
		w.asked_for = {}
		Expander.perform_text_replacement = function(deletes, emit, apply, final, ignored, source, variant,
			private, _, target, publication)
			w.asked_for[#w.asked_for + 1] = { deletes = deletes, final = final, ignored = ignored,
				source = source, variant = variant, private = private, target = target,
				publication = publication, emit = emit }
			apply()
			return w.refused ~= true
		end
		w.utils.emit_text = function(text) return "typed " .. text end
		w.utils.capture_text_destination = function()
			return { generation = 1, pid = 2, window_id = 3, element = "field", app = "Editor" }
		end
		w.utils.owns_text_destination = function() return true end
		local ok, err = pcall(body, w)
		Expander.perform_text_replacement = original
		if not ok then error(err, 0) end
	end)
end

local function captured(w)
	w.type(";x")
	return w.keymap.capture_user_hotstring(RULE)
end

helpers.describe("programmable commit", function()
	it("replaces the suffix with the result, once, as private dynamic text", function()
		with_replacement(function(w)
			helpers.assert_eq(w.keymap.commit_user_hotstring("done", captured(w), RULE), true)
			local call = w.asked_for[1]
			helpers.assert_eq({ call.deletes, call.final, call.ignored, call.source, call.variant, call.private },
				{ 2, true, false, "hotstring", "user_dynamic", true })
			helpers.assert_eq(call.emit(), "typed done")
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer }, { "done", "done" })
			helpers.assert_eq({ call.target, call.publication }, {})
		end)
	end)

	it("types the magic key back, without guards, for a canceled rule", function()
		with_replacement(function(w)
			local capture = captured(w)
			helpers.assert_eq(w.keymap.commit_user_hotstring(false, capture, RULE, function() return true end, {}), true)
			local call = w.asked_for[1]
			helpers.assert_eq(call.deletes, 0)
			helpers.assert_eq(call.emit(), "typed " .. capture.magic)
			helpers.assert_eq(w.state.buffer, ";x" .. capture.magic)
			helpers.assert_eq({ call.target, call.publication }, {})
		end)
	end)

	it("types nothing for an acknowledged action", function()
		with_replacement(function(w)
			helpers.assert_eq(w.keymap.commit_user_hotstring(true, captured(w), RULE), true)
			helpers.assert_eq({ #w.asked_for, w.state.buffer }, { 0, ";x" })
		end)
	end)

	it("lets the given guard decide, and otherwise the capture itself", function()
		with_replacement(function(w)
			local capture = captured(w)
			local commit = w.keymap.commit_user_hotstring
			helpers.assert_eq(commit("done", capture, RULE, function() return false end), false)
			w.type("z")
			helpers.assert_eq(commit("done", capture, RULE), false)
			helpers.assert_eq(#w.asked_for, 0)
			helpers.assert_eq(commit(true, capture, RULE, function() return true end), true)
		end)
	end)

	it("guards a published result with the captured application", function()
		with_replacement(function(w)
			local capture, publication = captured(w), {}
			capture.destination.app = "Editor"
			w.keymap.commit_user_hotstring("done", capture, RULE, function() return true end, publication)
			helpers.assert_eq(w.asked_for[1].target, "Editor")
			helpers.assert_eq(w.asked_for[1].publication == publication, true)
		end)
	end)

	it("answers no receipt for an output nothing guards", function()
		with_replacement(function(w)
			local capture = captured(w)
			w.keymap.inject_dynamic = function() return true, { batches = {} } end
			helpers.assert_eq({ w.keymap.commit_user_hotstring("done", capture, RULE) }, { true })
		end)
	end)

	it("reports a refused replacement", function()
		with_replacement(function(w)
			w.refused = true
			helpers.assert_eq(w.keymap.commit_user_hotstring("done", captured(w), RULE), false)
		end)
	end)
end)

helpers.describe("dynamic injection", function()
	it("rejects an erase longer than the typed text and forgets it", function()
		with_replacement(function(w)
			w.type("ab")
			w.state.llm_private_mark = "ab"
			w.answers.reset_predictions = true
			w.clear()
			helpers.assert_eq(w.keymap.inject_dynamic(9, "new", function() end), false)
			helpers.assert_eq(#w.asked_for, 0)
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer, w.state.llm_private_mark }, { "", "", "" })
			helpers.assert_eq(w.logged("error", "cursor context is invalid; output rejected"), 1)
			helpers.assert_eq(w.logged("error", "context cleanup did not commit"), 0)
		end)
	end)

	it("says when the predictions could not be cleared after a rejection", function()
		for _, refusal in ipairs({ false, function() error("no AI") end }) do
			with_replacement(function(w)
				w.answers.reset_predictions = refusal
				w.keymap.inject_dynamic(9, "new", function() end)
				helpers.assert_eq(w.logged("error", "context cleanup did not commit"), 1)
			end)
		end
	end)

	it("suppresses the rescan and forgets the text and word around an external emitter", function()
		with_replacement(function(w)
			w.type("hello")
			w.state.typed_word_withheld = true
			w.keymap.suppress_rescan(3)
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer }, { "", "" })
			helpers.assert_eq(w.state.no_rescan_until, w.now + 3)
			helpers.assert_eq(w.keymap.last_typed_word(), nil)
			w.state.buffer = "next "
			helpers.assert_eq(w.keymap.last_typed_word(), "next", "the next word is offered again")
		end)
	end)
end)

helpers.describe("external synthetic transaction", function()
	it("opens, fills, seals and cancels one replacement transaction", function()
		World.with(function(w)
			local seen = {}
			local Synthetic = w.synthetic
			Synthetic.begin = function(producer, kind) return { producer = producer, kind = kind } end
			Synthetic.with_transaction = function(transaction, fn, ...) return transaction, fn(...) end
			Synthetic.seal = function(transaction) seen.sealed = transaction end
			Synthetic.cancel = function(transaction) seen.cancelled = transaction return true end
			local transaction = w.keymap.arm_synthetic(1, "x")
			helpers.assert_eq(transaction, { producer = "external_replacement", kind = "replacement" })
			helpers.assert_eq({ w.keymap.with_synthetic_transaction(transaction, function(a) return a end, 7) },
				{ transaction, 7 })
			w.keymap.finish_synthetic(transaction)
			helpers.assert_eq(w.keymap.cancel_synthetic(transaction), true)
			helpers.assert_eq({ seen.sealed == transaction, seen.cancelled == transaction }, { true, true })
		end)
	end)
end)
