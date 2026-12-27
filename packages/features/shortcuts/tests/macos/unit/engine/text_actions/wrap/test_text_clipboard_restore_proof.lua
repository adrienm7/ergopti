--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_clipboard_restore_proof.lua

--- ==============================================================================
--- MODULE: Text Clipboard Restore Proof
--- DESCRIPTION:
--- A restore is finished only once it is proven: an owner that wrote a payload
--- needs the new pasteboard generation, one that only borrowed the clipboard
--- does not. A paste is refused as soon as its transaction is stale.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

--- Replaces one restore port by a success after which the generation is unreadable.
local function unreadable_after(w, data)
	return function()
		w.clipboard = data
		w.plan.count = { "nil" }
		return true
	end
end

--- Fires the next delay and ends the transaction it opened, if any.
local function step(w)
	w.fire()
	local tx = w.transactions[#w.transactions]
	if tx and not tx.done then w.complete("complete") end
end

helpers.describe("text clipboard: proof of a restore", function()
	helpers.it("keeps a written payload owned until the restore is proven", function()
		for _, action in ipairs({ "plain", "wrap" }) do
			for _, failure in ipairs({ "raise", "unreadable" }) do
				World.run({ clipboard = {} }, function(w)
					local started
					if action == "plain" then started = w.text.paste_as_plain_text()
					else started = w.text.wrap_selection("ab", "(", ")") end
					helpers.assert_eq(started, true)
					w.plan.clear = { failure == "raise" and "throw" or unreadable_after(w, {}) }
					step(w)
					step(w)
					helpers.assert_eq(w.calls.clear, 1, action .. " " .. failure)
					helpers.assert_eq(w.text.has_pending_text_action(), true, action .. " " .. failure)
				end)
			end
		end
	end)

	helpers.it("keeps a transform payload owned when clearing it cannot be proven", function()
		World.run({ clipboard = {} }, function(w)
			w.plan.clear = { "ok", unreadable_after(w, {}) }
			w.text.toggle_uppercase()
			w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "ab" }
			w.complete("complete")
			for _ = 1, 8 do
				if w.calls.clear == 2 then break end
				step(w)
			end
			helpers.assert_eq(w.calls.set, 1)
			helpers.assert_eq(w.text.has_pending_text_action(), true)
		end)
	end)

	helpers.it("needs no generation to give back a clipboard it only borrowed", function()
		for _, initial in ipairs({ {}, { [World.PLAIN_UTI] = "ORIGINAL" } }) do
			World.run({ clipboard = initial }, function(w)
				if next(initial) == nil then
					w.plan.clear = { "ok", unreadable_after(w, {}) }
				else
					w.plan.restore = { unreadable_after(w, initial) }
				end
				w.text.toggle_uppercase()
				w.complete("complete")
				step(w)
				helpers.assert_eq(w.clipboard, initial)
				helpers.assert_eq(w.text.has_pending_text_action(), false)
			end)
		end
	end)

	helpers.it("clears an initially empty clipboard after a borrowed copy", function()
		World.run({ clipboard = {} }, function(w)
			w.text.toggle_uppercase()
			w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "" }
			w.complete("complete")
			step(w)
			helpers.assert_eq(w.clipboard, {})
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("says the generation was unavailable when it cannot compare it", function()
		World.run(nil, function(w)
			w.text.paste_as_plain_text()
			step(w)
			w.plan.count = { "nil" }
			w.fire()
			helpers.assert_true(World.logged(w, "error",
				"native clipboard generation unavailable; snapshot retained"))
		end)
	end)
end)

helpers.describe("text clipboard: proof of a restore, part 2", function()
	helpers.it("says a paste grace is pending when an abort cannot restore yet", function()
		World.run(nil, function(w)
			w.text.toggle_uppercase()
			local failsafe = w.armed()[1]
			w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "ab" }
			w.complete("complete")
			w.fire()
			w.fire()
			w.complete("complete")
			w.settle(failsafe.handle)
			failsafe.callback()
			helpers.assert_true(World.logged(w, "error", "(restore=native transform paste grace is pending)"))
		end)
	end)
end)

--- Commits a wrap and hands its paste publication and the destination probe count.
local function committed_publication(w)
	helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
	local probes = { count = 0 }
	local owns = w.destination.owns_text_destination
	w.destination.owns_text_destination = function(receipt)
		probes.count = probes.count + 1
		if probes.during then probes.during() end
		return owns(receipt)
	end
	local publication = w.transactions[1].publication
	helpers.assert_eq(publication.cached(), true)
	helpers.assert_eq(publication.current(), true)
	probes.count = 0
	return publication, probes
end

helpers.describe("text clipboard: a stale paste publication", function()
	helpers.it("is refused once the destination changes", function()
		World.run(nil, function(w)
			local publication = committed_publication(w)
			w.destination.revoke()
			helpers.assert_eq(publication.cached(), false)
			helpers.assert_eq(publication.current(), false)
		end)
	end)

	helpers.it("is refused without probing the destination once its owner is paused", function()
		World.run(nil, function(w)
			local publication, probes = committed_publication(w)
			w.plan.input_cancel = { "false" }
			w.text.pause_text_actions()
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(probes.count, 0)
		end)
	end)

	helpers.it("is refused when the owner is paused during the probe", function()
		World.run(nil, function(w)
			local publication, probes = committed_publication(w)
			local reads = 0
			w.plan.input_cancel = { "false" }
			probes.during = function()
				probes.during = nil
				w.text.pause_text_actions()
				w.plan.count = { function() reads = reads + 1; return w.count end }
			end
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(reads, 0, "no pasteboard read for a revoked paste")
		end)
	end)
end)
