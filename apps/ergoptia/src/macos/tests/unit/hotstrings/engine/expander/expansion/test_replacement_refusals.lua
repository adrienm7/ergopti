--- tests/unit/hotstrings/engine/expander/expansion/test_replacement_refusals.lua

--- ==============================================================================
--- MODULE: Refused Replacements
--- DESCRIPTION:
--- What a replacement that cannot be typed leaves behind: each refusal of the
--- terminal serializer and of the end-character replay, what the statistics are
--- not told and what an expansion answers when its output failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

--- One replacement outside the keyboard, with an end character and a terminal.
local function replace(w, options)
	options = options or {}
	return w.expander.perform_text_replacement(options.deletes or 1,
		function() return 1, "x", options.logical or "x", 0 end,
		function() end, options.final == true, false, "hotstring", nil, false, options.terminator, options.terminal)
end

local function refused(w, ...)
	local accepted, transaction = replace(w, ...)
	helpers.assert_eq(accepted, false)
	helpers.assert_not_nil(transaction, "the refused transaction is answered")
	return table.concat(w.calls, ",")
end

helpers.describe("refused replacements", function()
	helpers.it("reports a terminal target of the wrong type", function()
		World.with(nil, function(w)
			helpers.assert_eq(replace(w, { terminal = 5 }), false)
			helpers.assert_contains(w.errors[1], "invalid type 'number'")
		end)
	end)

	helpers.it("cancels when the serializer gives no settlement budget", function()
		World.with(nil, function(w)
			w.fail.budget = true
			helpers.assert_contains(refused(w, { terminal = {} }), "cancel")
			helpers.assert_contains(w.errors[1], "settlement budget failed")
		end)
	end)

	helpers.it("cancels the prepared end character when no rescan deadline can be read", function()
		World.with(nil, function(w)
			w.state.prepare_suppress_rescan = function() return "soon" end
			helpers.assert_contains(refused(w, { final = true, terminator = {} }), "cancel replay")
		end)
	end)

	helpers.it("cancels the prepared end character when the output cannot be sealed", function()
		World.with(nil, function(w)
			w.fail.seal = true
			helpers.assert_contains(refused(w, { terminator = {} }), "cancel replay")
		end)
	end)

	helpers.it("cancels the prepared end character when the serializer is not authorized", function()
		World.with(nil, function(w)
			w.fail.authorize_paced = true
			helpers.assert_contains(refused(w, { terminal = {}, terminator = {} }), "cancel replay")
		end)
	end)

	helpers.it("answers the transaction when the end character is not authorized", function()
		World.with(nil, function(w)
			w.fail.authorize_replay = true
			helpers.assert_contains(refused(w, { terminator = {} }), "cancel replay")
		end)
	end)

	helpers.it("tells the statistics nothing about an empty replacement", function()
		World.with(nil, function(w)
			helpers.assert_eq(replace(w, { deletes = 0, logical = "" }), true)
			helpers.assert_eq(#w.metrics, 0)
		end)
	end)

	helpers.it("answers not fired when the output of a hotstring failed", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { auto_expand = true })
			w.add("cd", "xyz", {})
			w.fail.emit = true
			w.state.buffer = "ab"
			helpers.assert_eq(w.expander.try_auto_expand(w.state.mappings_by_tail_char.b[1], 1, false), false)
			w.state.buffer = "cd "
			helpers.assert_eq(w.expander.try_terminator_expand(w.state.mappings_by_tail_char.d[1], " ", 1, false), false)
			helpers.assert_eq(#w.metrics, 0)
		end)
	end)

	helpers.it("fires on an end character without any statistics", function()
		World.with({ no_metrics = true }, function(w)
			w.add("cd", "xyz", {})
			helpers.assert_eq(w.type("cd "), true)
			helpers.assert_eq(w.typed[#w.typed], "xyz")
		end)
	end)
end)

helpers.describe("expander wiring", function()
	helpers.it("refuses a missing AI bridge", function()
		World.with(nil, function(w)
			helpers.assert_eq(w.expander.init(w.state, w.registry, nil), false)
			helpers.assert_contains(w.errors[1], "llm_mod must be a table")
		end)
	end)

	helpers.it("answers not fired before it was wired", function()
		World.with(nil, function()
			package.loaded["hotstrings.engine.expander.expander"] = nil
			local bare = require("hotstrings.engine.expander.expander")
			helpers.assert_eq(bare.expand_typed("a", 1, false), false)
			helpers.assert_eq(bare.try_dictionary_correction({}, " ", 1), false)
		end)
	end)

	helpers.it("names the entry asked before it was wired", function()
		World.with(nil, function(w)
			package.loaded["hotstrings.engine.expander.expander"] = nil
			local bare = require("hotstrings.engine.expander.expander")
			bare.try_dictionary_correction({}, " ", 1)
			helpers.assert_contains(w.errors[1], "'try_dictionary_correction' called before M.init()")
		end)
	end)
end)
