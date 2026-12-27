--- tests/unit/keyboard/engine/test_runtime_approval_answers.lua

--- ==============================================================================
--- MODULE: Owned Runtime Driver Approval Answers
--- DESCRIPTION:
--- A listing that answers several times, even from inside another answer, makes
--- keyboard/adapters/runtime/approval_watch.lua cancel its next look only once.
--- ==============================================================================

local helpers = require("tests.helpers")

local function listing(state)
	return "1 extension(s)\n*\t*\tG43BCU2T37\torg.pqrs.Karabiner-DriverKit-VirtualHIDDevice (8.5.0/8.5.0)\t"
		.. "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice\t[" .. state .. "]\n"
end

helpers.describe("owned runtime driver approval: a listing that answers again", function()
	helpers.it("cancels the scheduled look once when an answer arrives inside another", function()
		helpers.with_fresh_modules({ "keyboard.adapters.runtime.approval_watch" }, function()
			local answer, during_version
			local scheduled, canceled = 0, {}
			local watch = require("keyboard.adapters.runtime.approval_watch").new({
				listing = function(callback) answer = callback end,
				now = function() return 1000 end,
				after = function() scheduled = scheduled + 1; return "look " .. scheduled, true end,
				cancel = function(handle) canceled[#canceled + 1] = handle end,
				open_settings = function() return true end,
				reload = function() end,
				version = function()
					local nested = during_version
					during_version = nil
					if nested then nested() end
					return "8.5.0"
				end,
			})
			watch.start()
			answer(listing("activated waiting for user"))
			helpers.assert_eq({ scheduled, canceled, watch.active() }, { 1, {}, true })
			during_version = function() answer(listing("activated enabled")) end
			answer(listing("activated enabled"))
			helpers.assert_eq(canceled, { "look 1" }, "a handle is given back once")
			helpers.assert_eq(watch.active(), false)
		end)
	end)
end)
