--- tests/unit/core/lifecycle/shutdown/test_quit_confirmation.lua

--- ==============================================================================
--- MODULE: Quit Confirmation (Linux)
--- DESCRIPTION:
--- Replays the shared contract, then holds that the tray's Quit row is the one
--- that asks: a cancelled question starts no quit and shows no refusal notice.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_lifecycle.quit_confirmation_contract")(helpers)

helpers.describe("Linux tray Quit row (quit-confirmation)", function()
	helpers.it("asks through the native question and honours its answer", function()
		local names = { "core.lifecycle.engine.shutdown.quit_confirmation", "menu.ui.builder.dialogs",
			"menu.ui.builder.feature_notice", "menu.ui.builder.quit" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local stored, answer, asked, quits, notices = true, false, 0, 0, 0
		package.loaded[names[1]] = { run = function(ports)
			if stored and ports.ask("Quit", "Quit <now>?", "Quit", "Cancel") ~= true then return nil end
			return ports.quit()
		end }
		package.loaded[names[2]] = {
			plain_markup = function(text) return (text:gsub("<", "&lt;")) end,
			ask_yes_no = function(_, text)
				asked = asked + 1
				helpers.assert_eq(text, "Quit &lt;now>?", "the question is plain text, not markup")
				return answer
			end,
		}
		package.loaded[names[3]] = { quit_refused = function() notices = notices + 1 end }
		-- The row binds its dialog at load: a copy another test loaded has its own.
		package.loaded[names[4]] = nil
		local ok, err = pcall(function()
			local row = require("menu.ui.builder.quit").build({ on_quit = function() quits = quits + 1; return true end })
			local click = row.fn or row.action
			helpers.assert_eq(type(click), "function", "the Quit row acts")
			click()
			helpers.assert_eq(quits, 0, "Cancel keeps the daemon running")
			helpers.assert_eq(notices, 0, "Cancel is not a refusal to tell")
			answer = true
			click()
			helpers.assert_eq(quits, 1)
			helpers.assert_eq(asked, 2)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)
end)
