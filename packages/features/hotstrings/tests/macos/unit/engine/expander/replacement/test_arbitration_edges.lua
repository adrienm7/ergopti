--- tests/unit/hotstrings/engine/expander/replacement/test_arbitration_edges.lua

--- ==============================================================================
--- MODULE: Which Entry Takes the Key
--- DESCRIPTION:
--- The choice between immediate and end-character entries on one key: a mask or
--- an expired winner, an immediate one that declines, spacing before a colon.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count = Ledger.count
local NNBSP, NBSP = "\u{202F}", "\u{00A0}"
local eq = helpers.assert_eq

--- A world holding `entries` ({ trigger, output, flags }).
local function holding(entries, body)
	Ledger.with(function(w)
		Ledger.add_all(w, entries)
		body(w)
	end)
end

local AUTO = { auto_expand = true }

--- Types `chars` as the last key of `before`, with a delay gate.
local function key(w, before, chars, gate)
	w.state.buffer = before .. chars
	return w.expander.expand_typed(chars, 1, false, gate)
end

helpers.describe("end-character winner that stops the key", function()
	helpers.it("is a mask: the immediate entry stays quiet", function()
		holding({ { "b,", "auto", AUTO }, { "xab", "xab" } }, function(w)
			local fired, reason = key(w, "xab", ",")
			eq(fired, false)
			eq(reason, "noop")
			eq(#w.typed, 0)
		end)
	end)

	helpers.it("is expired: the immediate entry stays quiet", function()
		holding({ { "b,", "auto", AUTO }, { "xab", "end" } }, function(w)
			local fired, reason = key(w, "xab", ",", function(m) return m.auto end)
			eq(fired, false)
			eq(reason, "expired")
			eq(#w.typed, 0)
		end)
	end)

	helpers.it("is told when it is only met after the immediate entry failed", function()
		holding({ { "b,", "auto", AUTO }, { "ab", "end" } }, function(w)
			Ledger.refuse_first_seal(w)
			local fired, reason = key(w, "ab", ",", function(m) return m.auto end)
			eq(fired, false)
			eq(reason, "expired")
			eq(count(w, "seal"), 1)
		end)
	end)

	helpers.it("lets a waiting answer be told", function()
		holding({ { "ab", "ab" } }, function(w)
			eq(w.expander.is_mask_reason("waiting"), true)
			eq(w.expander.is_mask_reason("expired"), false)
		end)
	end)
end)

helpers.describe("end-character entry against an immediate one", function()
	helpers.it("ranks against the immediate entry that matches, not the first one", function()
		holding({ { "zzzz,", "no", AUTO }, { "b,", "auto", AUTO }, { "xab", "end" } }, function(w)
			eq(key(w, "xab", ","), true)
			eq(w.typed[#w.typed], "end")
		end)
	end)

	helpers.it("ignores a switched-off immediate entry when ranking", function()
		holding({ { "xxab,", "off", { auto_expand = true, group = "off" } }, { "b,", "auto", AUTO },
			{ "xab", "end" } }, function(w)
			w.state.groups.off = { enabled = false }
			eq(key(w, "xxab", ","), true)
			eq(w.typed[#w.typed], "end")
		end)
	end)

	helpers.it("fires a one-letter trigger", function()
		holding({ { "b", "bee" } }, function(w)
			eq(key(w, "b", " "), true)
		end)
	end)

	helpers.it("is tried when the immediate winner cannot be typed", function()
		holding({ { "b,", "auto", AUTO }, { "ab", "end" } }, function(w)
			Ledger.refuse_first_seal(w)
			eq(key(w, "ab", ","), true)
			eq(w.typed[#w.typed], "end")
		end)
	end)

	helpers.it("answers its mask when the immediate winner cannot be typed", function()
		holding({ { "b,", "auto", AUTO }, { "ab", "ab" } }, function(w)
			Ledger.refuse_first_seal(w)
			local fired, reason = key(w, "ab", ",")
			eq(fired, false)
			eq(reason, "noop")
		end)
	end)

	helpers.it("answers nothing when neither can be typed", function()
		holding({ { "b,", "auto", AUTO }, { "ab", "end" } }, function(w)
			w.fail.seal = true
			local fired, reason = key(w, "ab", ",")
			eq(fired, false)
			helpers.assert_nil(reason)
		end)
	end)

	helpers.it("is not tried twice without an immediate winner", function()
		holding({ { "ab", "end" } }, function(w)
			Ledger.refuse_first_seal(w)
			eq(key(w, "ab", ","), false)
			eq(count(w, "seal"), 1)
		end)
	end)
end)

helpers.describe("spacing typed before an end character", function()
	helpers.it("still finds the trigger before a colon or semicolon", function()
		for _, space in ipairs({ NNBSP, NBSP }) do
			for _, chars in ipairs({ ":", ";" }) do
				for _, trigger in ipairs({ "ab", "b" }) do
					holding({ { trigger, "xyz" } }, function(w)
						eq(w.type(trigger .. space .. chars), true, trigger .. space .. chars)
					end)
				end
			end
		end
	end)

	helpers.it("belongs to a trigger before any other end character", function()
		holding({ { "x" .. NNBSP, "xyz" } }, function(w)
			eq(w.type("x" .. NNBSP .. ","), true)
		end)
	end)

	helpers.it("types nothing when it is all that precedes the colon", function()
		holding({ { "ab", "xyz" } }, function(w)
			eq(key(w, NNBSP, ":"), false)
		end)
	end)
end)

helpers.describe("key typed through the testing entry point", function()
	helpers.it("counts every character of the event", function()
		holding({ { "ab", "xyz", AUTO } }, function(w)
			eq(w.expander.try_expand("xab"), true)
			eq(w.asked.keys[1][1], "x")
			eq(w.asked.erase[1][1], 0)
		end)
	end)
end)

helpers.describe("event that carries no character", function()
	helpers.it("types nothing", function()
		holding({ { "ab", "xyz", AUTO } }, function(w)
			eq(w.expander.try_expand(""), false)
			eq(count(w, "erase"), 0)
		end)
	end)
end)

helpers.describe("expander wiring", function()
	helpers.it("names the argument that is not a table", function()
		Ledger.with(function(w)
			for name, args in pairs({ core_state = { 5, w.registry, w.llm }, registry_mod = { w.state, 5, w.llm },
				llm_mod = { w.state, w.registry, 5 } }) do
				w.errors[1] = nil
				eq(w.expander.init(args[1], args[2], args[3]), false, name)
				helpers.assert_contains(Ledger.first_error(w), name .. " must be a table")
			end
		end)
	end)

	helpers.it("accepts the same dependencies again and refuses any other", function()
		Ledger.with(function(w)
			eq(w.expander.init(w.state, w.registry, w.llm), true)
			helpers.assert_contains(table.concat(w.lines, "\n"), "warn M.init() called more than once")
			for _, args in ipairs({ { {}, w.registry, w.llm }, { w.state, {}, w.llm }, { w.state, w.registry, {} } }) do
				eq(w.expander.init(args[1], args[2], args[3]), false)
			end
		end)
	end)

	helpers.it("brackets its start, and says when the end-character replay refuses it", function()
		for _, accepted in ipairs({ true, false }) do
			Ledger.with(function(w)
				package.loaded["hotstrings.engine.expander.expander"] = nil
				package.loaded["hotstrings.engine.expander.terminator_replay"].init = function() return accepted end
				w.lines = {}
				local fresh = require("hotstrings.engine.expander.expander")
				eq(fresh.init(w.state, w.registry, w.llm), accepted)
				local lines = table.concat(w.lines, "\n")
				helpers.assert_contains(lines, "start Initializing expander")
				if accepted then
					helpers.assert_contains(lines, "success Expander initialized.")
				else
					helpers.assert_contains(Ledger.first_error(w), "replay dependency initialization refused")
				end
			end)
		end
	end)
end)
