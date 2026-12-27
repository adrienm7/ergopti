--- tests/unit/gestures/engine/actions/typing/test_search_ownership.lua

--- ==============================================================================
--- MODULE: Web Search Clipboard Ownership
--- DESCRIPTION:
--- After reading the selection, a search writes the old clipboard back only over
--- its own copy: a later copy of the user is kept, and a clipboard whose state
--- cannot be read is left alone until it can.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

local UNAVAILABLE = "native clipboard change count is unavailable"
local function unavailable() return "unavailable" end

-- The readings of the clipboard generation once the settling timer has fired.
local BEFORE_READING, AFTER_READING, BEFORE_WRITING, AT_WRITING, AFTER_WRITING = 1, 2, 3, 4, 5

helpers.describe("a copy the user makes while the search gives the clipboard back", function()
	for _, moment in ipairs({ AFTER_READING, BEFORE_WRITING, AT_WRITING }) do
		it("is kept, at reading " .. moment, function(w)
			w.copied()
			w.at_count(moment, function() w.copy("NEWER") end)
			w.fire()
			helpers.assert_eq({ w.text(), w.writes, #w.urls, #w.armed() }, { "NEWER", 0, 0, 0 })
			w.expect_log("info", "clipboard ownership changed; revoking old snapshot")
			for _, line in ipairs(w.log) do
				helpers.assert_true(line.module ~= "gestures.actions" or line.level ~= "error", line.text)
			end
			w.original = w.board
			w.expect_healthy()
		end)
	end

	it("is kept by a pause whose timer cannot be stopped", function(w)
		w.copied()
		w.refuse_writes("false")
		w.fire()
		w.refuse_writes(nil)
		w.copy("NEWER")
		w.stop_mode = "false"
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "clipboard owner retained: search timer cleanup pending")
		w.stop_mode = nil
		helpers.assert_true(w.pause())
		helpers.assert_eq({ w.text(), w.writes }, { "NEWER", 1 })
	end)

	it("is kept when reporting it raises", function(w)
		w.copied()
		w.refuse_writes("false")
		w.fire()
		w.copy("NEWER")
		w.when_logged("ownership changed", function() error("LOG_RAISED") end)
		helpers.assert_eq(w.pause(), false)
		w.expect_log("error", "LOG_RAISED")
		helpers.assert_true(w.pause())
		helpers.assert_eq({ w.text(), w.writes }, { "NEWER", 1 })
	end)
end)

helpers.describe("a clipboard whose state cannot be read", function()
	it("is given back later when only the reading was in doubt", function(w)
		w.copied()
		w.at_count(AFTER_READING, unavailable)
		w.fire()
		helpers.assert_eq({ #w.urls, w.writes }, { 0, 0 })
		w.expect_log("error", "result ownership observation refused; clipboard owner retained: " .. UNAVAILABLE)
		w.fire()
		w.expect_restored()
		w.expect_healthy()
	end)

	for _, moment in ipairs({ BEFORE_WRITING, AT_WRITING }) do
		it("is not written, then given back, at reading " .. moment, function(w)
			w.copied()
			w.at_count(moment, unavailable)
			w.fire()
			helpers.assert_eq({ #w.urls, w.writes }, { 1, 0 })
			w.expect_log("error", "restore refused; ownership retained: " .. UNAVAILABLE)
			w.fire()
			w.expect_restored()
			w.expect_healthy()
		end)
	end

	it("is given back later when the refused write was in doubt", function(w)
		w.copied()
		w.refuse_writes("false")
		w.at_count(AFTER_WRITING, unavailable)
		w.fire()
		w.expect_log("error", "restore refused; ownership retained: " .. UNAVAILABLE)
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
	end)

	it("is given back later when the refused write emptied it", function(w)
		w.copied()
		w.refuse_writes("cleared")
		w.fire()
		helpers.assert_nil(w.text())
		w.refuse_writes(nil)
		w.fire()
		w.expect_restored()
	end)

	it("is never written when nothing says whose copy it is", function(w)
		w.copied()
		w.at_count(BEFORE_READING, unavailable)
		w.fire()
		w.expect_log("error", "result ownership observation refused; clipboard owner retained: " .. UNAVAILABLE)
		w.fire()
		w.expect_log("error", "restore retry refused: search result ownership count is unavailable")
		helpers.assert_eq({ w.pause(), w.writes, #w.urls }, { false, 0, 0 })
	end)
end)

helpers.describe("a search started while another one is being reported", function()
	--- Starts a second search from the line that reports the first one's failure.
	local function succeed_from_report(w, binding)
		w.when_logged("copy transaction failed", function()
			helpers.assert_eq(w.search(binding), true)
		end)
	end

	for _, binding in ipairs({ World.BINDING, World.SHORTCUT }) do
		it("keeps the clipboard it saved, for " .. binding, function(w)
			w.refuse_timer("nil")
			succeed_from_report(w, binding)
			helpers.assert_nil(w.search())
			helpers.assert_eq(w.writes, 1)
			helpers.assert_nil(w.search(binding))
			w.expect_log("debug", "ignored while another capture owns the clipboard")
			w.deliver()
			w.fire()
			helpers.assert_eq(#w.urls, 1)
			w.expect_restored()
		end)

		it("is not taken for the one that ended, for " .. binding, function(w)
			w.on.seal = function() w.complete("failed") end
			succeed_from_report(w, binding)
			helpers.assert_eq(w.search(), false)
			w.expect_log("error", "clipboard owner retained", 0)
			helpers.assert_true(w.pause())
			helpers.assert_true(w.pause(World.SHORTCUTS))
			w.expect_restored()
		end)
	end
end)
