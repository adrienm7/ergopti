--- tests/unit/hotstrings/engine/expander/lifecycle/test_keymap_user_publication.lua

--- ==============================================================================
--- MODULE: Keymap Programmable Publication
--- DESCRIPTION:
--- When a programmable hotstring is admitted, whether its field still owns the
--- publication, and what the settlement receipt does when the output fails, is
--- cancelled or cannot be observed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.keymap_reconcile_world")

local RULE = { suffix = "u" }

--- A started keymap whose focused field and synthetic output are scripted.
local function with_publication(body)
	Fixture.with(function(w)
		assert(w.keymap.start() == true)
		w.keymap.register_lua_group("dynamichotstrings", "", {})
		local field = { generation = 1, pid = 2, window_id = 3, element = "e", app = "app" }
		w.utils.capture_text_destination = function() return field end
		w.utils.owns_text_destination = function() return true end
		local Synthetic = package.loaded["platform.input.synthetic_input"]
		local out = { transaction = { batches = {}, completed = false }, cancelled = 0, observed = {} }
		w.utils.publication_clipboard_settled = function() return true end
		w.utils.cancel_publication_clipboard = function() end
		w.utils.observe_publication_clipboard = function()
			local answer = table.remove(out.observed, 1)
			return answer == nil or answer
		end
		Synthetic.cancel = function() out.cancelled = out.cancelled + 1 return true end
		Synthetic.on_complete = function(_, done) out.complete = done; if out.at_once then done() end end
		w.keymap.inject_dynamic = function() return true, out.transaction end
		w.press("u")
		local capture = assert(w.keymap.capture_user_hotstring(RULE), "the field admits the rule")
		function out.commit()
			return w.keymap.commit_user_hotstring("typed", capture, RULE, function() return true end, {})
		end
		body(w, capture, out)
	end)
end

--- Ends the output with a status.
local function finish(out, status)
	out.transaction.completed, out.transaction.completion_status = true, status
	out.complete()
end

helpers.describe("keymap programmable publication", function()
	helpers.it("admits no rule while paused", function()
		with_publication(function(w)
			w.state.processing_paused = true
			helpers.assert_nil(w.keymap.capture_user_hotstring(RULE))
		end)
	end)

	helpers.it("disowns a publication once the input lifecycle moved", function()
		with_publication(function(w, capture)
			helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), true)
			capture.lifecycle = {}
			helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), false)
		end)
	end)

	helpers.it("keeps the typed text after a complete output and drops it after a failed one", function()
		for status, kept in pairs({ complete = true, failed = false }) do
			with_publication(function(w, _, out)
				local _, receipt = out.commit()
				local before = w.state.buffer
				finish(out, status)
				helpers.assert_eq(receipt.is_settled(), true)
				helpers.assert_eq(w.state.buffer, kept and before or "", status)
			end)
		end
	end)

	helpers.it("takes only a function as a settlement observer", function()
		with_publication(function(_, _, out)
			local _, receipt = out.commit()
			helpers.assert_eq(receipt.on_settled(nil), false)
			helpers.assert_eq(receipt.on_settled("later"), false)
			local seen
			helpers.assert_eq(receipt.on_settled(function(status) seen = status end), true)
			finish(out, "complete")
			helpers.assert_eq(seen, "complete")
		end)
	end)

	helpers.it("cancels an unfinished output", function()
		with_publication(function(_, _, out)
			local _, receipt = out.commit()
			receipt.cancel()
			helpers.assert_eq(out.cancelled, 1)
		end)
	end)

	helpers.it("answers not committed when the finished output cannot be observed", function()
		with_publication(function(_, _, out)
			out.at_once, out.observed = true, { false }
			out.transaction.completed, out.transaction.completion_status = true, "complete"
			local committed = out.commit()
			helpers.assert_eq(committed, false)
		end)
	end)
end)
