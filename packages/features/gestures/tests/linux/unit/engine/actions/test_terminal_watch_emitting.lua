--- tests/unit/gestures/engine/actions/test_terminal_watch_emitting.lua

--- ==============================================================================
--- MODULE: Who Tells the Focused Terminal
--- DESCRIPTION:
--- Before the daemon names the focused application, a copy keeps its ordinary
--- chord; a wrong watcher is refused at the call that passes it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "gestures.engine.terminal_chords"

--- Runs a body on a freshly loaded module, then restores the previous one.
local function with_chords(body)
	local saved = package.loaded[MODULE]
	local ok, err = pcall(function() body(helpers.load_module(MODULE)) end)
	package.loaded[MODULE] = saved
	if not ok then error(err, 0) end
end

helpers.describe("terminal chords: the focus watcher (terminal-watch)", function()
	helpers.it("keeps the ordinary chord while nothing watches the focus", function()
		with_chords(function(chords)
			helpers.assert_eq(chords.for_focus("copy", "ctrl+c"), "ctrl+c")
			helpers.assert_eq(chords.for_focus("paste", "ctrl+v"), "ctrl+v")
		end)
	end)

	helpers.it("asks the watcher for the application once one is set", function()
		with_chords(function(chords)
			chords.watch(function() return nil end, function() return true end)
			helpers.assert_eq(chords.for_focus("copy", "ctrl+c"), "ctrl+Insert")
		end)
	end)

	helpers.it("refuses a watcher that cannot be called, naming the caller", function()
		local noop = function() end
		local cases = {
			{ nil, noop, "the focused application must be a function" },
			{ noop, "yes", "the terminal test must be a function" },
		}
		for _, case in ipairs(cases) do
			with_chords(function(chords)
				local ok, err = pcall(function() chords.watch(case[1], case[2]) end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find(case[3], 1, true) ~= nil, tostring(err))
				helpers.assert_true(tostring(err):find("test_terminal_watch_emitting", 1, true) ~= nil,
					"the error must point at the caller: " .. tostring(err))
				helpers.assert_eq(chords.for_focus("copy", "ctrl+c"), "ctrl+c", "nothing was stored")
			end)
		end
	end)
end)
