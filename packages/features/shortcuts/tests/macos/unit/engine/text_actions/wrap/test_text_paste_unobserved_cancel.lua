--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_paste_unobserved_cancel.lua

--- ==============================================================================
--- MODULE: Text Paste Without A Completion Observer
--- DESCRIPTION:
--- A paste whose completion observer was refused has no receipt left but its
--- cancellation. When the first cancel is refused and a later one is accepted,
--- the action must end and give the clipboard back instead of staying blocked,
--- whether a pause asks for it or its own restore retry does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

--- Lets one transaction register its observer as usual.
local function observed(tx, callback) tx.on_complete = callback end

local CASES = {
	{ name = "a wrap", observers = { "throw" }, paste = function(w)
		w.text.wrap_selection("ab", "(", ")")
	end },
	{ name = "a plain-text paste", observers = { "throw" }, paste = function(w)
		w.text.paste_as_plain_text()
		w.fire()
	end },
	{ name = "a selection transform", observers = { observed, "throw" }, paste = function(w)
		w.text.toggle_uppercase()
		w.complete("complete")
		w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "word" }
		w.fire()
		w.fire()
	end },
}

helpers.describe("text paste: an unobserved transaction", function()
	for _, case in ipairs(CASES) do
		helpers.it("ends " .. case.name .. " once a later cancel is accepted", function()
			World.run(nil, function(w)
				w.plan.on_complete = { table.unpack(case.observers) }
				w.plan.input_cancel = { "false" }
				case.paste(w)
				helpers.assert_eq(#w.plan.on_complete, 0, "the refused observer was reached")
				helpers.assert_eq(w.text.pause_text_actions(), true)
				helpers.assert_eq(w.text.has_pending_text_action(), false)
				helpers.assert_eq(w.clipboard, w.initial)
				helpers.assert_eq(w.text.resume_text_actions(), true)
				helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
			end)
		end)
	end
end)

helpers.describe("text paste: an unobserved transaction left running", function()
	-- The wrap settles inside its own rollback and arms no retry of its own
	for _, case in ipairs({ CASES[2], CASES[3] }) do
		helpers.it("ends " .. case.name .. " by its own retries, without a pause", function()
			World.run(nil, function(w)
				w.plan.on_complete = { table.unpack(case.observers) }
				w.plan.input_cancel = { "false", "false", "false" }
				case.paste(w)
				for _ = 1, 8 do
					if #w.armed() > 0 then w.fire() end
					w.run_deferred()
				end
				helpers.assert_eq(w.text.has_pending_text_action(), false)
				helpers.assert_eq(w.clipboard, w.initial)
				helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
			end)
		end)
	end
end)
