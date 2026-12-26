--- tests/unit/hotstrings/engine/expander/replacement/test_terminal_output.lua

--- ==============================================================================
--- MODULE: Replacements in a Terminal
--- DESCRIPTION:
--- What an expansion does in an application that paces its input: how many
--- Backspaces it sends, when it asks for the serializer, the batch it opens when
--- no key callback collects one, and what each refusal leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local replace, count, first_error = Ledger.replace, Ledger.count, Ledger.first_error
local eq = helpers.assert_eq

helpers.describe("Backspaces of an erase", function()
	helpers.it("adds one for a selected inline completion, never to an empty erase", function()
		for _, case in ipairs({ { 0, 3, 0 }, { 1, 1, 2 }, { 1, 0, 1 }, { 4, 6, 5 } }) do
			Ledger.with(function(w)
				w.selected = case[2]
				eq(w.expander.erase_count_for_field(case[1]), case[3], case[1] .. "/" .. case[2])
			end)
		end
	end)

	helpers.it("says which completion it clears", function()
		Ledger.with(function(w)
			w.selected = 12
			w.expander.erase_count_for_field(1)
			helpers.assert_contains(table.concat(w.lines, "\n"), "completion of 12 character")
		end)
	end)

	helpers.it("counts the extra Backspace once when a terminal batch is opened", function()
		Ledger.with(function(w)
			w.selected, w.terminal, w.collecting = 2, {}, false
			eq(replace(w, { deletes = 3 }), true)
			eq(w.asked.erase[1][1], 4)
			eq(count(w, "erase"), 1)
		end)
		Ledger.with(function(w)
			w.selected = 2
			eq(replace(w, { deletes = 3 }), true)
			eq(w.asked.erase[1][1], 4)
		end)
	end)
end)

helpers.describe("terminal serializer", function()
	helpers.it("paces an erase, not a plain insertion, unless the application asks", function()
		for _, case in ipairs({ { 0, nil, 0 }, { 1, nil, 1 }, { 0, { key_delay_us = 5 }, 1 } }) do
			Ledger.with(function(w)
				w.terminal, w.pace = {}, case[2]
				eq(replace(w, { deletes = case[1] }), true)
				eq(count(w, "prepare_paced"), case[3], "deletes " .. case[1])
			end)
		end
	end)

	helpers.it("accepts a terminal target given as native userdata", function()
		Ledger.with(function(w)
			w.terminal = io.stdout
			eq(replace(w), true)
			eq(count(w, "prepare_paced"), 1)
		end)
	end)

	helpers.it("types nothing when the front application cannot be read", function()
		Ledger.with(function(w)
			w.boom.target = true
			eq(replace(w), false)
			eq(count(w, "erase"), 0)
			helpers.assert_contains(first_error(w), "no front application")
		end)
	end)

	helpers.it("cancels when the serializer raises or prepares nothing", function()
		for _, way in ipairs({ "boom", "fail" }) do
			Ledger.with(function(w)
				w.terminal = {}
				w[way].prepare_paced = true
				eq(replace(w), false, way)
				eq(count(w, "cancel"), 1)
				eq(count(w, "seal"), 0)
				helpers.assert_contains(first_error(w), "serializer preparation failed")
			end)
		end
	end)

	helpers.it("cancels and says why when the serializer is not authorized", function()
		Ledger.with(function(w)
			w.terminal = {}
			w.fail.authorize_paced = true
			eq(replace(w), false)
			eq(count(w, "cancel"), 1)
			helpers.assert_contains(first_error(w), "serializer authorization failed")
		end)
	end)
end)

--- A replacement asked while no key callback collects the output.
local function deferred(w, options)
	w.terminal, w.collecting = {}, false
	return replace(w, options)
end

helpers.describe("terminal batch opened outside a key callback", function()
	helpers.it("closes the batch without an error once the output is committed", function()
		Ledger.with(function(w)
			local accepted, transaction = deferred(w)
			eq(accepted, true)
			helpers.assert_not_nil(transaction)
			eq(count(w, "leave"), 1)
			eq(count(w, "abort"), 0)
			eq(#w.errors, 0)
		end)
	end)

	helpers.it("types nothing when the batch cannot be opened", function()
		for _, way in ipairs({ "boom", "fail" }) do
			Ledger.with(function(w)
				w[way].enter = true
				eq(deferred(w), false, way)
				eq(count(w, "erase"), 0)
				eq(count(w, "enter"), 1)
				helpers.assert_contains(first_error(w), "collector could not be acquired")
			end)
		end
	end)

	helpers.it("drops the batch of a replacement that refused", function()
		Ledger.with(function(w)
			w.fail.seal = true
			local accepted, transaction = deferred(w)
			eq(accepted, false)
			helpers.assert_not_nil(transaction)
			eq(count(w, "abort"), 1)
			eq(count(w, "leave"), 0)
		end)
	end)

	helpers.it("answers false and says why when the replacement raises", function()
		Ledger.with(function(w)
			w.boom.begin = true
			eq(deferred(w), false)
			eq(count(w, "abort"), 1)
			helpers.assert_contains(first_error(w), "Deferred terminal replacement failed")
			helpers.assert_contains(first_error(w), "begin raised")
		end)
	end)

	helpers.it("keeps a committed replacement accepted when the batch will not close", function()
		for _, way in ipairs({ "boom", "fail" }) do
			Ledger.with(function(w)
				w[way].leave = true
				eq(deferred(w), true, way)
				eq(count(w, "abort"), 1)
				helpers.assert_contains(first_error(w), "close failed after commit")
			end)
		end
	end)
end)
