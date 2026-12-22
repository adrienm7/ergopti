--- _shared/tests/lua/core_lifecycle/quit_confirmation_contract.lua

--- ==============================================================================
--- MODULE: Quit Confirmation Contract
--- DESCRIPTION:
--- Pins core/lifecycle/engine/shutdown/quit_confirmation.lua on both Lua runners:
--- the question is off by default, only a yes quits, one question is open at a
--- time and a dialog that cannot open does not trap the user in the application.
--- The Windows twin is test_quit_confirmation.ahk.
--- ==============================================================================

local QuitConfirmation = require("core.lifecycle.engine.shutdown.quit_confirmation")

--- Runs a callback with a stored choice, then puts the driver's store back.
local function with_stored(value, callback)
	assert(QuitConfirmation._reset(), "the owner must accept the reset")
	local saved = package.loaded["core.fs.adapters.storage"]
	package.loaded["core.fs.adapters.storage"] = { get = function(key, default)
		if key == "script.confirm_quit" and value ~= nil then return value end
		return default
	end }
	local ok, err = pcall(callback)
	package.loaded["core.fs.adapters.storage"] = saved
	if not ok then error(err, 0) end
end

--- Runs the menu row's quit with a scripted answer.
local function run(answer)
	local seen = { asked = 0, quits = 0 }
	seen.result = QuitConfirmation.run({
		ask = function(title, text, quit_label, cancel_label)
			seen.asked = seen.asked + 1
			seen.texts = table.concat({ title, text, quit_label, cancel_label }, "|")
			if type(answer) == "function" then return answer(seen) end
			return answer
		end,
		get = function(key) return key end,
		quit = function() seen.quits = seen.quits + 1; return "quitting" end,
	})
	return seen
end

return function(helpers)
	helpers.describe("shared quit confirmation (quit-confirmation)", function()
		helpers.it("quits at once unless the user turned the question on", function()
			for _, stored in ipairs({ false, "yes" }) do
				with_stored(stored, function()
					local seen = run(false)
					helpers.assert_eq(seen.asked, 0, "nothing is asked by default")
					helpers.assert_eq(seen.result, "quitting", "the quit's own answer reaches the row")
				end)
			end
			with_stored(nil, function() helpers.assert_eq(QuitConfirmation.get(), false) end)
		end)

		helpers.it("quits only on a yes, and keeps running without a refusal notice", function()
			with_stored(true, function()
				local yes = run(true)
				helpers.assert_eq(yes.texts, "dialog.quit.title|dialog.quit.question|dialog.quit.title|common.cancel")
				helpers.assert_eq(yes.quits, 1)
				local no = run(false)
				helpers.assert_eq(no.quits, 0)
				helpers.assert_nil(no.result, "false would tell the user that Quit was refused")
			end)
		end)

		helpers.it("opens one question at a time", function()
			with_stored(true, function()
				local inner
				local outer = run(function() inner = run(true); return false end)
				helpers.assert_eq(inner.asked, 0)
				helpers.assert_eq(inner.quits, 0)
				helpers.assert_eq(outer.asked, 1)
				helpers.assert_eq(run(true).quits, 1, "the next click asks again")
			end)
		end)

		helpers.it("still quits when no dialog can open", function()
			with_stored(true, function()
				helpers.assert_eq(run(nil).quits, 1, "no answer is not a no")
				helpers.assert_eq(run(function() error("no display") end).quits, 1)
			end)
		end)
	end)
end
