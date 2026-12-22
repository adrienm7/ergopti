--- tests/unit/hotstrings/engine/expander/expansion/test_insertion_policy_output.lua

--- ==============================================================================
--- MODULE: Insertion Policy on the macOS Output
--- DESCRIPTION:
--- Runs whole replacements through the real expander, emitters and serializer:
--- a multi-line expansion in a chat application is one paste and never a bare
--- Return, with or without a clipboard to borrow, and an application that loses
--- fast keys gets them one at a time (insertion-policy).
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap.multi_paste_fifo_fixture")

--- Fires an output in an application and reports what it received.
--- @param options table Fixture options, `bundle` and `borrowed` included.
--- @param output string The hotstring output.
--- @param check function check(keys, world)
local function fire(options, output, check)
	Fixture.with_world(options, function(w)
		local keys, times = {}, {}
		w.on_key = function(event)
			if event.key == "delete" then return end
			local mods = table.concat(event.modifiers or {}, "+")
			keys[#keys + 1] = (mods ~= "" and mods .. "+" or "") .. (event.unicode or event.key)
			times[#times + 1] = w.now
		end
		if options.borrowed then
			require("clipboard.borrowers").register("insertion_policy_test", function() return true end)
		end
		w.start(output)
		w.advance(3)
		w.times = times
		check(table.concat(keys, " "), w)
	end)
end

local WHATSAPP = { bundle = "net.whatsapp.WhatsApp", paced = true, deletes = 3 }

--- WHATSAPP with one more option.
local function whatsapp(extra)
	local options = {}
	for key, value in pairs(WHATSAPP) do options[key] = value end
	for key, value in pairs(extra or {}) do options[key] = value end
	return options
end

helpers.describe("insertion policy on the macOS output (insertion-policy)", function()
	helpers.it("(insertion-policy) pastes a multi-line expansion once in WhatsApp and never presses Return", function()
		fire(whatsapp(), "a{Enter}b", function(keys, w)
			helpers.assert_eq(keys, "cmd+v")
			helpers.assert_eq(w.pastes[1].value, "a\nb")
			helpers.assert_eq(w.restores, 1, "the user's clipboard comes back")
		end)
	end)

	helpers.it("(insertion-policy) types WhatsApp's own line break while the clipboard is borrowed", function()
		fire(whatsapp({ borrowed = true }), "a{Enter}b", function(keys, w)
			helpers.assert_eq(keys, "a alt+return b")
			helpers.assert_eq(#w.writes, 0, "a borrowed clipboard is never written")
		end)
	end)

	helpers.it("(insertion-policy) never sends on an Enter that ends the output in Messages", function()
		fire({ bundle = "com.apple.MobileSMS", paced = true, borrowed = true }, "ok{Enter}", function(keys)
			helpers.assert_eq(keys, "o k shift+return")
		end)
	end)

	helpers.it("(insertion-policy) types a short text one key at a time where fast keys are lost", function()
		fire(whatsapp(), "abc", function(keys, w)
			helpers.assert_eq(keys, "a b c")
			for index = 2, 3 do
				helpers.assert_true(w.times[index] - w.times[index - 1] >= 0.0099, "one key per tick")
			end
		end)
	end)

	helpers.it("(insertion-policy) keeps an ordinary application unpaced and its last Enter pressed", function()
		fire({}, "ok{Enter}", function(keys, w)
			helpers.assert_eq(keys, "o k return")
			helpers.assert_eq(w.times[1], w.times[3], "one burst")
		end)
	end)

	helpers.it("(insertion-policy) runs each line of a terminal output", function()
		fire({ terminal = true }, "a{Enter}b", function(keys) helpers.assert_eq(keys, "a return b") end)
	end)

	helpers.it("(insertion-policy) waits for the field to finish deleting before it pastes", function()
		local deleted
		Fixture.with_world(whatsapp(), function(w)
			w.on_key = function(event)
				if event.key == "delete" then deleted = w.now end
			end
			w.start("a{Enter}b")
			w.advance(3)
			helpers.assert_true(w.pastes[1].at - deleted >= 0.0299, "30 ms after the last erase")
		end)
	end)
end)
