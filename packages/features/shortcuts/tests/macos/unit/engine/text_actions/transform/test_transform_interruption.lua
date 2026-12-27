--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_interruption.lua

--- ==============================================================================
--- MODULE: Transform Interruption
--- DESCRIPTION:
--- A revoked continuation, a focus change or a pause stops the next stage for
--- good: no later write or key stroke, and the clipboard comes back, at once
--- before the paste and after its delay once the paste was handed off.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

local STOPPED = "info: Text transform stopped: its continuation is no longer current."

--- Runs the pipeline as far as the live owner allows.
local function drain(f)
	for _ = 1, 20 do
		local open = false
		for _, tx in ipairs(f.transactions) do
			if not tx.done then open = true end
		end
		if open then
			f.complete()
		elseif f.live(f.COPY)[1] then
			f.app_copies("ab")
			f.fire(f.COPY)
		elseif f.live(f.PASTE)[1] then
			f.fire(f.PASTE)
		elseif f.live(f.RESELECT)[1] then
			f.fire(f.RESELECT)
		elseif f.live(f.RESTORE)[1] then
			f.fire(f.RESTORE)
		else
			return
		end
	end
	error("the transform never ended")
end

helpers.describe("text transform: a revoked continuation", function()
	helpers.it("never revives, whichever check refuses", function()
		local checks_of_a_whole_run = 0
		local refuse_at = 1
		repeat
			Fixture.run(function(f)
				local checks, events_at_refusal, transforms = 0, nil, 0
				f.transform = function(text) transforms = transforms + 1; return text:upper() end
				local started = f.text.replace_copied_selection("ab", "CD", nil,
					function() transforms = transforms + 1 end,
					function()
						checks = checks + 1
						if checks < refuse_at then return true end
						events_at_refusal = events_at_refusal or #f.events
						return false
					end)
				drain(f)
				checks_of_a_whole_run = checks
				if not events_at_refusal then return end
				local label = "refused at check " .. refuse_at
				for index = events_at_refusal + 1, #f.events do
					helpers.assert_eq(f.events[index], "restore", label)
				end
				helpers.assert_eq(f.restored(), true, label)
				helpers.assert_eq(f.text.has_pending_text_action(), false, label)
				helpers.assert_eq(f.logged("error:"), 0, label .. "\n" .. table.concat(f.logs, "\n"))
				helpers.assert_true(f.logged(STOPPED) <= 1, label .. " stops once")
				local copied = false
				for index = 1, events_at_refusal do copied = copied or f.events[index] == "cmd+c" end
				if not copied then helpers.assert_eq(started, false, label) end
			end)
			refuse_at = refuse_at + 1
		until refuse_at > checks_of_a_whole_run + 1
		helpers.assert_true(refuse_at > 10, "the sweep must reach every stage")
	end)

	helpers.it("starts nothing for a receipt refused at admission", function()
		Fixture.run(function(f)
			helpers.assert_eq(f.text.wrap_copied_selection("(", ")"), true)
			drain(f)
			local traces, timers = f.logged("Text transformation started"), #f.timers
			helpers.assert_eq(f.text.read_copied_selection(nil, function() end, nil,
				function() return false end), false)
			helpers.assert_eq(f.logged("Text transformation started"), traces)
			helpers.assert_eq(#f.timers, timers)
		end)
	end)

	helpers.it("restores at once when the refusal meets a completion or a timer", function()
		for _, stage in ipairs({ "completion", "restore timer" }) do
			Fixture.run(function(f)
				local current = true
				f.text.replace_copied_selection("ab", "CD", nil, function() end,
					function() return current end)
				if stage == "completion" then
					current = false
					f.complete()
				else
					f.advance("reselect", "ab")
					current = false
					f.fire(f.RESTORE)
				end
				helpers.assert_eq(f.restored(), true, stage)
				helpers.assert_eq(#f.live(), 0, stage)
				helpers.assert_eq(f.logged(STOPPED), 1, stage)
				helpers.assert_eq(f.logged("done:"), 0, stage)
			end)
		end
	end)
end)

helpers.describe("text transform: a revoked continuation, part 2", function()
	helpers.it("retries the restore a revocation could not finish", function()
		Fixture.run(function(f)
			local current = true
			f.text.replace_copied_selection("ab", "CD", nil, function() end, function() return current end)
			current, f.restore_mode = false, "false"
			f.complete()
			helpers.assert_eq(f.text.has_pending_text_action(), true)
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			f.restore_mode = nil
			f.fire(f.RESTORE)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("treats a revocation during the selection read as final", function()
		Fixture.run(function(f)
			local current, asked = true, 0
			f.text.read_copied_selection(nil, function() end, nil, function() return current end,
				function() asked = asked + 1; return true end)
			f.on_read = function() current = false end
			f.advance("read", "ab")
			helpers.assert_eq(asked, 0)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.logged(STOPPED), 1)
		end)
	end)

	helpers.it("runs no empty-selection callback once revoked", function()
		Fixture.run(function(f)
			local current, empties = true, 0
			f.text.read_copied_selection(nil, function() end, function() empties = empties + 1 end,
				function() return current end)
			f.on_read = function() current = false end
			f.advance("read", "")
			helpers.assert_eq(empties, 0)
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("writes nothing when the refusal lands between two stages", function()
		Fixture.run(function(f)
			local current = true
			f.text.replace_copied_selection("ab", "CD", nil, function() end, function() return current end)
			f.on_timer_start = function(timer)
				if timer.delay == f.PASTE then current = false end
			end
			f.advance("read", "ab")
			helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" })
		end)
	end)

	helpers.it("checks the whole destination again after the copy was sent", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			-- Same window and element, but the tracker no longer owns it.
			f.destination.owns_text_destination = function() return false end
			drain(f)
			helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" })
		end)
	end)
end)

helpers.describe("text transform: a revoked continuation, part 3", function()
	helpers.it("guards every synthetic stage with the owner and the receipt", function()
		for _, revoke in ipairs({ "continuation", "pause" }) do
			Fixture.run(function(f)
				local current = true
				f.text.replace_copied_selection("ab", "CD", nil, function() end, {
					current = function() return current end,
					cached = function() return current end,
				})
				local publication = f.transactions[1].publication
				helpers.assert_eq(publication.current(), true)
				helpers.assert_eq(publication.cached(), true)
				if revoke == "pause" then
					f.cancel_mode = "hold"
					f.text.pause_text_actions()
				else
					current = false
				end
				helpers.assert_eq(publication.cached(), false, revoke)
				helpers.assert_eq(publication.current(), false, revoke)
			end)
		end
	end)
end)

helpers.describe("text transform: a pause inside a stage", function()
	helpers.it("settles the stage it interrupted, without a second pause call", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.on_begin = function() f.on_begin = nil; f.text.pause_text_actions() end
			f.fire(f.PASTE)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
			helpers.assert_eq(f.logged("error: Text transform aborted"), 0, "a pause is not a failure")
		end)
	end)

	helpers.it("reports no failure for a stroke refused after the pause released it", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.on_begin = function() f.on_begin = nil; f.text.pause_text_actions() end
			f.emit_mode = "false"
			f.fire(f.PASTE)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
			helpers.assert_eq(f.logged("error: Text transform aborted"), 0)
		end)
	end)

	helpers.it("builds no reselection stroke once paused", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("paste", "ab")
			local strokes = 0
			f.on_batch_stroke = function() strokes = strokes + 1 end
			f.cancel_mode = "hold"
			f.on_begin = function() f.text.pause_text_actions() end
			f.fire(f.RESELECT)
			helpers.assert_eq(strokes, 0)
			helpers.assert_eq(f.logged("text native payload admission was refused"), 1,
				"the unbuilt payload is refused, never sealed as built")
		end)
	end)

	helpers.it("dispatches no reselection when paused while building it", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("paste", "ab")
			f.cancel_mode = "hold"
			f.on_batch_stroke = function() f.text.pause_text_actions() end
			f.fire(f.RESELECT)
			for _, event in ipairs(f.events) do
				helpers.assert_nil(event:find("reselect:", 1, true))
			end
			helpers.assert_eq(f.logged("text admission was revoked during reselection build"), 1)
		end)
	end)
end)
