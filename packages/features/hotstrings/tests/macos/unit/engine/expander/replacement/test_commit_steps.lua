--- tests/unit/hotstrings/engine/expander/replacement/test_commit_steps.lua

--- ==============================================================================
--- MODULE: One Replacement, Step by Step
--- DESCRIPTION:
--- What a replacement tells each collaborator: the tooltip, the preview, the
--- output transaction and the end character, and what a refused step leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local replace, count, first_error = Ledger.replace, Ledger.count, Ledger.first_error
local eq = helpers.assert_eq

--- The completion callback the replacement registered for its preview.
local function completion(w)
	return w.asked.on_complete[1][2]
end

helpers.describe("preview around a replacement", function()
	helpers.it("hides the tooltip at once, and leaves it alone in an ignored window", function()
		Ledger.with(function(w)
			eq(replace(w), true)
			eq(count(w, "hide"), 1)
			eq(w.asked.hide[1][1].forced, true)
		end)
		Ledger.with(function(w)
			eq(replace(w, { ignored = true }), true)
			eq(count(w, "hide"), 0)
			eq(count(w, "on_complete"), 0)
		end)
	end)

	helpers.it("refreshes only for its own output that completed", function()
		Ledger.with(function(w)
			replace(w)
			w.state.buffer = "after"
			completion(w)(nil, "cancelled")
			eq(count(w, "preview"), 0)
			completion(w)(nil, "complete")
			eq(w.asked.preview[1][1], "after")
			eq(#w.errors, 0)
			w.state.lifecycle_generation = (w.state.lifecycle_generation or 0) + 1
			completion(w)(nil, "complete")
			eq(count(w, "preview"), 1)
		end)
	end)

	helpers.it("says when the refresh fails", function()
		Ledger.with(function(w)
			replace(w)
			w.boom.preview = true
			completion(w)(nil, "complete")
			helpers.assert_contains(first_error(w), "preview refresh failed")
		end)
	end)

	helpers.it("types nothing when the refresh cannot be registered", function()
		Ledger.with(function(w)
			w.boom.on_complete = true
			local accepted, transaction = replace(w)
			eq(accepted, false)
			helpers.assert_not_nil(transaction)
			eq(count(w, "cancel"), 1)
			eq(count(w, "erase"), 0)
			helpers.assert_contains(first_error(w), "completion could not be registered")
		end)
	end)
end)

helpers.describe("output transaction", function()
	helpers.it("is named after the variant, the source, or a plain replacement", function()
		for label, options in pairs({ undo = { source = "hotstring", variant = "undo" },
			llm = { source = "llm" }, replacement = {} }) do
			Ledger.with(function(w)
				replace(w, options)
				eq(w.asked.begin[1][1], label)
				eq(w.asked.begin[1][2], "replacement")
			end)
		end
	end)

	helpers.it("measures the injection and says how many events it built", function()
		Ledger.with(function(w)
			replace(w, { emit = function() return 3, "abc", "abc", 0 end })
			eq(w.asked.perf_start[1][1], "hotstring.expand")
			eq(w.asked.perf_done[1][1], "hotstring.expand")
			eq(w.asked.perf_done[1][3], "3 event(s)")
			helpers.assert_contains(table.concat(w.lines, "\n"), "(1 deletion(s))")
			helpers.assert_contains(table.concat(w.lines, "\n"), "done Replacement complete.")
		end)
	end)

	helpers.it("cancels and names a deletion that cannot be built", function()
		Ledger.with(function(w)
			w.fail.erase = true
			eq(replace(w), false)
			eq(count(w, "cancel"), 1)
			eq(w.asked.perf_done[1][3], "failed")
			helpers.assert_contains(first_error(w), "replacement deletion could not be constructed")
		end)
	end)

	helpers.it("cancels and says so when the output cannot be sealed", function()
		Ledger.with(function(w)
			w.fail.seal = true
			eq(replace(w), false)
			eq(count(w, "cancel"), 1)
			helpers.assert_contains(first_error(w), "could not be sealed")
		end)
	end)

	helpers.it("cancels when no rescan deadline can be read", function()
		Ledger.with(function(w)
			w.state.prepare_suppress_rescan = function() return "soon" end
			eq(replace(w, { final = true }), false)
			eq(count(w, "cancel"), 1)
			helpers.assert_contains(first_error(w), "rescan deadline preparation failed")
		end)
	end)
end)

helpers.describe("end character replayed after a replacement", function()
	helpers.it("waits for the paste delay and the terminal budget, or for nothing", function()
		for _, case in ipairs({ { 0.2, {}, 0.2, 7 }, { 0, nil, 0, 0 }, { "soon", nil, 0, 0 } }) do
			Ledger.with(function(w)
				w.terminal = case[2]
				local spec = {}
				replace(w, { terminator = spec, emit = function() return 1, "x", "x", case[1] end })
				eq(spec.min_delay, case[3])
				eq(spec.dispatch_budget, case[4])
				eq(spec.target_app, case[2])
			end)
		end
	end)

	helpers.it("cancels the output when it cannot be prepared", function()
		for _, way in ipairs({ "boom", "fail" }) do
			Ledger.with(function(w)
				w[way].prepare_replay = true
				local accepted, transaction = replace(w, { terminator = {} })
				eq(accepted, false, way)
				helpers.assert_not_nil(transaction)
				eq(count(w, "cancel"), 1)
				helpers.assert_contains(first_error(w), "replay preparation failed")
			end)
		end
	end)

	helpers.it("cancels both when it is not authorized", function()
		Ledger.with(function(w)
			w.fail.authorize_replay = true
			eq(replace(w, { terminator = {} }), false)
			eq(count(w, "cancel"), 1)
			eq(count(w, "cancel_replay"), 1)
			helpers.assert_contains(first_error(w), "replay authorization failed")
		end)
	end)
end)
