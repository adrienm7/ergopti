--- tests/unit/hotstrings/engine/expander/engine_life/test_user_rule_receipt.lua

--- ==============================================================================
--- MODULE: Receipt Of A Published Programmable Output
--- DESCRIPTION:
--- The receipt of a guarded publication settles once its keys and clipboard
--- have, tells each observer once, cancels what is still pending, and says when
--- it could not watch for the end.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local RULE = { suffix = ";x" }

--- Publishes a guarded result over a scripted transaction; `body(w, transaction, publish)`.
local function with_publication(body)
	World.with(function(w)
		assert(w.keymap.start() == true)
		local transaction = { completed = false, batches = {} }
		w.cancelled, w.clipboard_cancelled, w.clipboard_done = {}, {}, true
		w.synthetic.on_complete = function(_, fn) w.complete = fn return true end
		w.synthetic.cancel = function(tx) w.cancelled[#w.cancelled + 1] = tx return true end
		w.utils.publication_clipboard_settled = function() return w.clipboard_done end
		w.utils.observe_publication_clipboard = function(_, fn) w.clipboard_observer = fn return true end
		w.utils.cancel_publication_clipboard = function(tx) w.clipboard_cancelled[#w.clipboard_cancelled + 1] = tx end
		w.keymap.inject_dynamic = function() return true, transaction end
		body(w, transaction, function()
			return w.keymap.commit_user_hotstring("done", { magic = "m", destination = {},
				input = w.input }, RULE, function() return true end, {})
		end)
	end)
end

--- Completes the transaction with a status.
local function complete(w, transaction, status)
	transaction.completed, transaction.completion_status = true, status
	w.complete()
end

helpers.describe("publication settlement", function()
	it("waits for the keys, the clipboard and every paced batch", function()
		with_publication(function(w, transaction, publish)
			local _, receipt = publish()
			helpers.assert_eq(receipt.is_settled(), false)
			transaction.completed, w.clipboard_done = true, false
			helpers.assert_eq(receipt.is_settled(), false)
			w.clipboard_done = true
			helpers.assert_eq(receipt.is_settled(), true)
			transaction.batches = { {}, { paced_owner = {} } }
			helpers.assert_eq(receipt.is_settled(), true)
			transaction.batches = { { paced_owner = { timer = {} } } }
			helpers.assert_eq(receipt.is_settled(), false)
		end)
	end)

	it("tells each observer the final status exactly once", function()
		with_publication(function(w, transaction, publish)
			local _, receipt = publish()
			local heard = {}
			local function observer(status) heard[#heard + 1] = status end
			helpers.assert_eq(receipt.on_settled("not a function"), false)
			helpers.assert_eq(receipt.on_settled(observer), true)
			helpers.assert_eq(heard, {})
			complete(w, transaction, "complete")
			w.clipboard_observer()
			helpers.assert_eq(heard, { "complete" })
			helpers.assert_eq(receipt.on_settled(observer), true)
			helpers.assert_eq(heard, { "complete", "complete" })
		end)
	end)

	it("tells an observer registered before anything signaled the end", function()
		with_publication(function(_, transaction, publish)
			local _, receipt = publish()
			transaction.completed, transaction.completion_status = true, "complete"
			local heard
			receipt.on_settled(function(status) heard = status end)
			helpers.assert_eq(heard, "complete")
		end)
	end)

	it("forgets all it believed about the text when the output failed", function()
		with_publication(function(w, transaction)
			w.utils.capture_text_destination = function()
				return { generation = 1, pid = 2, window_id = 3, element = "f", app = "E" }
			end
			w.utils.owns_text_destination = function() return true end
			w.type("hello;x")
			local capture = w.keymap.capture_user_hotstring(RULE)
			local _, receipt = w.keymap.commit_user_hotstring("done", capture, RULE,
				function() return true end, {})
			w.state.llm_private_mark = ";x"
			w.state.start_is_word_boundary, w.state.start_is_line_start = true, true
			w.state.typed_word_withheld = true
			complete(w, transaction, "cancelled")
			helpers.assert_eq(receipt.is_settled(), true)
			helpers.assert_eq({ w.state.buffer, w.state.llm_private_mark, w.state.llm_buffer }, { "", "", "" })
			helpers.assert_eq({ w.state.start_is_word_boundary, w.state.start_is_line_start }, { false, false })
			helpers.assert_eq(w.keymap.last_typed_word(), nil)
			w.state.buffer = "next "
			helpers.assert_eq(w.keymap.last_typed_word(), "next", "the next word is offered again")
		end)
	end)
end)

helpers.describe("publication cancellation", function()
	it("cancels pending keys, then the clipboard once the keys are done", function()
		with_publication(function(w, transaction, publish)
			local _, receipt = publish()
			helpers.assert_eq(receipt.cancel(), false)
			helpers.assert_eq({ #w.cancelled, #w.clipboard_cancelled }, { 1, 0 })
			transaction.completed, transaction.completion_status = true, "cancelled"
			local heard
			receipt.on_settled(function(status) heard = status end)
			helpers.assert_eq(receipt.cancel(), true)
			helpers.assert_eq({ #w.cancelled, #w.clipboard_cancelled, heard }, { 1, 1, "cancelled" })
		end)
	end)

	it("cancels and reports in one call when the cancellation settles it", function()
		with_publication(function(w, transaction, publish)
			local _, receipt = publish()
			local heard
			receipt.on_settled(function(status) heard = status end)
			w.synthetic.cancel = function()
				transaction.completed, transaction.completion_status = true, "cancelled"
				return true
			end
			helpers.assert_eq(receipt.cancel(), true)
			helpers.assert_eq({ #w.clipboard_cancelled, heard }, { 1, "cancelled" })
		end)
	end)
end)

--- Whether the commit answers that the publication is watched.
local function watched(arrange)
	local answer
	with_publication(function(w, transaction, publish)
		arrange(w, transaction)
		answer = publish()
	end)
	return answer
end

helpers.describe("publication observers", function()
	it("refuses a publication whose end it cannot watch", function()
		local Scheduler = function() return require("core.events.timer_scheduler") end
		local function paced(register)
			return function(_, transaction)
				transaction.batches = { { paced_owner = { timer = {} } } }
				Scheduler().onSettled = register
			end
		end
		helpers.assert_eq(watched(function() end), true)
		helpers.assert_eq(watched(paced(function() return true end)), true)
		helpers.assert_eq(watched(paced(function() return false end)), false)
		helpers.assert_eq(watched(paced(function() error("no timer") end)), false)
		helpers.assert_eq(watched(function(w) w.synthetic.on_complete = function() error("closed") end end), false)
		for _, observe in ipairs({ function() return false end, function() error("no clipboard") end }) do
			helpers.assert_eq(watched(function(w) w.utils.observe_publication_clipboard = observe end), false)
		end
	end)

	it("watches batches that hold no timer, and vouches while the clipboard is pending", function()
		with_publication(function(w, transaction, publish)
			transaction.batches = { {}, { paced_owner = {} } }
			local committed, receipt = publish()
			helpers.assert_eq(committed, true)
			w.clipboard_done = false
			complete(w, transaction, "complete")
			helpers.assert_eq(receipt.on_settled(function() end), true)
		end)
	end)

	it("stops vouching for the receipt when watching fails at completion", function()
		for _, observe in ipairs({ function() return false end, function() error("no clipboard") end }) do
			with_publication(function(w, transaction, publish)
				local committed, receipt = publish()
				helpers.assert_eq(committed, true)
				w.utils.observe_publication_clipboard = observe
				w.clipboard_done = false
				complete(w, transaction, "complete")
				helpers.assert_eq(receipt.on_settled(function() end), false)
			end)
		end
	end)
end)
