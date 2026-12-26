--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_selection_replacement.lua

--- ==============================================================================
--- MODULE: Transform Selection Replacement
--- DESCRIPTION:
--- What a case transform does to the user's selection: copy, paste the result,
--- reselect its composed characters, give the clipboard back. A transform that
--- pastes nothing restores the clipboard and reports why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

--- Repeats a key name, as the reselection batch sends it.
local function reselected(f)
	local tx
	for _, candidate in ipairs(f.transactions) do
		if candidate.strokes[1] == "left" then tx = candidate end
	end
	local left, right = 0, 0
	for _, stroke in ipairs(tx.strokes) do
		if stroke == "left" then
			helpers.assert_eq(right, 0, "every left precedes the shifted rights")
			left = left + 1
		else
			helpers.assert_eq(stroke, "shift+right")
			right = right + 1
		end
	end
	helpers.assert_eq(left, right)
	return left
end

helpers.describe("text transform: the whole replacement", function()
	helpers.it("copies, pastes, reselects and restores in that order", function()
		Fixture.run(function(f)
			helpers.assert_eq(f.text.toggle_uppercase(), true)
			helpers.assert_eq(f.events, { "clear", "cmd+c" })
			f.advance("restore", "ab")
			helpers.assert_eq(f.events,
				{ "clear", "cmd+c", "write:AB", "cmd+v", "reselect:4", "restore" })
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
			helpers.assert_eq(#f.live(), 0)
			helpers.assert_eq(f.logged("trace: Text transformation started"), 1)
			helpers.assert_eq(f.logged("done: Text transformation completed."), 1)
			helpers.assert_eq(f.logged("error:"), 0)
		end)
	end)

	helpers.it("accepts a second transform once the first one is done", function()
		Fixture.run(function(f)
			for run = 1, 2 do
				f.step = 0
				helpers.assert_eq(f.text.toggle_uppercase(), true, "run " .. run)
				f.advance("restore", "ab")
			end
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("reselects the composed characters of the result up to the cap", function()
		local cases = {
			{ result = "a", steps = 1 },
			{ result = "abc", steps = 3 },
			{ result = "e\204\129", steps = 1 },
			-- Not decodable text: every byte is one step.
			{ result = "\255\254", steps = 2 },
			{ result = string.rep("x", 5000), steps = 5000 },
			{ result = string.rep("x", 5001), steps = 5000 },
		}
		for _, case in ipairs(cases) do
			Fixture.run(function(f)
				f.transform = function() return case.result end
				f.text.toggle_uppercase()
				f.advance("reselect", "s")
				helpers.assert_eq(reselected(f), case.steps, "length " .. #case.result)
			end)
		end
	end)

	helpers.it("reselects nothing after an empty result", function()
		Fixture.run(function(f)
			f.transform = function() return "" end
			f.text.toggle_uppercase()
			f.advance("paste", "s")
			f.fire(f.RESELECT)
			for _, tx in ipairs(f.transactions) do
				helpers.assert_true(tx.strokes[1] ~= "left")
			end
			for _, event in ipairs(f.events) do
				helpers.assert_nil(event:find("reselect:", 1, true), "no empty batch is dispatched")
			end
			f.complete()
			f.fire(f.RESTORE)
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.logged("error:"), 0)
		end)
	end)
end)

--- Runs a copy-only public action to the read of the selection.
local function read(f, selection, on_empty)
	local seen = { selections = {}, empties = 0 }
	seen.started = f.text.read_copied_selection(nil,
		function(text) seen.selections[#seen.selections + 1] = text end,
		on_empty or function() seen.empties = seen.empties + 1 end)
	f.advance("read", selection)
	return seen
end

helpers.describe("text transform: pasting nothing", function()
	helpers.it("restores and runs on_empty once when nothing is selected", function()
		for _, selection in ipairs({ false, "" }) do
			Fixture.run(function(f)
				local seen = read(f, selection or nil)
				helpers.assert_eq(seen.empties, 1)
				helpers.assert_eq(seen.selections, {})
				helpers.assert_eq(f.restored(), true)
				helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" })
				helpers.assert_eq(f.text.has_pending_text_action(), false)
				helpers.assert_eq(f.logged("info: Text transform skipped: nothing is selected."), 1)
				helpers.assert_eq(f.logged("error:"), 0)
			end)
		end
	end)

	helpers.it("treats a selection without on_empty as silent", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("read", "")
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.logged("error:"), 0)
		end)
	end)

	helpers.it("hands a declined selection over after the restore", function()
		Fixture.run(function(f)
			local restored_at_callback
			f.text.read_copied_selection(nil, function() restored_at_callback = f.restored() end)
			f.advance("read", "word")
			helpers.assert_eq(restored_at_callback, true)
			helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" })
			helpers.assert_eq(f.logged("info: Text transform declined by its action: nothing pasted."), 1)
			helpers.assert_eq(f.logged("error:"), 0)
		end)
	end)

	helpers.it("reports a raising empty or decline callback", function()
		local function boom() error("caller exploded") end
		Fixture.run(function(f)
			read(f, "", boom)
			helpers.assert_eq(f.logged("error: Text transform empty-selection callback failed:"), 1)
			helpers.assert_eq(f.restored(), true)
		end)
		Fixture.run(function(f)
			f.text.read_copied_selection(nil, boom)
			f.advance("read", "word")
			helpers.assert_eq(f.logged("error: Text transform decline callback failed:"), 1)
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("aborts on a callback that raises or returns no string", function()
		local cases = {
			raise = function() error("transform exploded") end,
			number = function() return 7 end,
			none = function() return nil end,
			truth = function() return true end,
		}
		for name, transform in pairs(cases) do
			Fixture.run(function(f)
				f.transform = transform
				f.text.toggle_uppercase()
				f.advance("read", "word")
				helpers.assert_eq(f.restored(), true, name)
				helpers.assert_eq(f.events, { "clear", "cmd+c", "restore" }, name)
				helpers.assert_eq(#f.live(), 0, name)
				helpers.assert_eq(f.logged("error: Text transform aborted at transform callback:"), 1, name)
			end)
		end
	end)
end)

helpers.describe("text transform: pasting nothing, part 2", function()
	helpers.it("aborts on an unreadable selection", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.read_result = 12
			f.advance("read", "word")
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.logged("error: Text transform aborted at selection copy:"), 1)
		end)
	end)
end)
