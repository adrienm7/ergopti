--- tests/unit/hotstrings/engine/expander/keymap/test_programmable_publication.lua

--- ==============================================================================
--- MODULE: Keymap Programmable Publication
--- DESCRIPTION:
--- A user's programmable hotstring answers later: its output is admitted only
--- for the field, keymap life and cursor it was captured from, and its receipt
--- says when the output and the clipboard have settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local RULE = { suffix = ";x" }

--- A destination as the native probe reads it.
local function destination()
	return { generation = 1, pid = 2, window_id = 3, element = "field", app = "Editor" }
end

--- A started keymap whose focused field holds the typed suffix.
local function with_capture(body)
	World.with(function(w)
		assert(w.keymap.start() == true)
		w.field = destination()
		w.utils.capture_text_destination = function() return w.field end
		w.utils.owns_text_destination = function() return true end
		w.keymap.is_group_enabled = function() return w.group_off ~= true end
		w.type(RULE.suffix)
		body(w, w.keymap.capture_user_hotstring(RULE))
	end)
end

helpers.describe("programmable capture", function()
	it("captures only while running, unpaused and admitted", function()
		with_capture(function(w, capture)
			helpers.assert_eq(capture.buffer, RULE.suffix)
			w.state.processing_paused = true
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE), nil)
			w.state.processing_paused = false
			w.admission = false
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE), nil)
			w.admission = true
			w.keymap.stop()
			w.state.buffer = RULE.suffix
			helpers.assert_eq(w.keymap.capture_user_hotstring(RULE), nil)
		end)
	end)

	it("keeps publishing only into the captured field of an enabled group", function()
		with_capture(function(w, capture)
			helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), true)
			w.group_off = true
			helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), false)
			w.group_off = false
			for _, field in ipairs({ "generation", "pid", "window_id", "element" }) do
				w.field = destination()
				w.field[field] = "other"
				helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), false, field)
			end
			w.field = nil
			helpers.assert_eq(w.keymap.owns_user_hotstring_publication_cached(capture), false)
		end)
	end)
end)

--- Commits a guarded result whose replacement transaction the case settles.
local function commit(w, capture, transaction)
	w.synthetic.on_complete = function(_, fn) w.complete = fn return true end
	w.synthetic.cancel = function(tx) w.cancelled = tx return true end
	w.utils.publication_clipboard_settled = function() return true end
	w.utils.observe_publication_clipboard = function() return w.observe_refused ~= true end
	w.utils.cancel_publication_clipboard = function() end
	w.keymap.inject_dynamic = function() return true, transaction end
	return w.keymap.commit_user_hotstring("done", capture, RULE, function() return true end, {})
end

helpers.describe("programmable publication receipt", function()
	it("forgets the typed text only when the output failed for the same input", function()
		for _, case in ipairs({ { status = "complete", kept = true },
			{ status = "cancelled", kept = false }, { status = "cancelled", typed = true, kept = true } }) do
			with_capture(function(w, capture)
				local transaction = { completed = false, batches = {} }
				local committed, receipt = commit(w, capture, transaction)
				helpers.assert_eq(committed, true)
				if case.typed then w.type("z") end
				local before = w.state.buffer
				local heard
				helpers.assert_eq(receipt.on_settled(function(status) heard = status end), true)
				transaction.completed, transaction.completion_status = true, case.status
				w.complete()
				helpers.assert_eq(heard, case.status)
				helpers.assert_eq(w.state.buffer, case.kept and before or "", case.status)
			end)
		end
	end)

	it("cancels an unfinished transaction and refuses a listener that cannot be called", function()
		with_capture(function(w, capture)
			local transaction = { completed = false, batches = {} }
			local _, receipt = commit(w, capture, transaction)
			helpers.assert_eq(receipt.on_settled(nil), false)
			helpers.assert_eq(receipt.cancel(), false)
			helpers.assert_eq(w.cancelled, transaction)
			transaction.completed, w.cancelled = true, nil
			helpers.assert_eq(receipt.cancel(), true)
			helpers.assert_eq(w.cancelled, nil)
		end)
	end)

	it("says a listener cannot be trusted when the clipboard is not observed", function()
		with_capture(function(w, capture)
			local transaction = { completed = false, batches = {} }
			local _, receipt = commit(w, capture, transaction)
			w.observe_refused = true
			w.complete()
			helpers.assert_eq(receipt.on_settled(function() end), false)
		end)
	end)
end)
