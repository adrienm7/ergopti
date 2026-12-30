--- tests/unit/platform/system/adapters/test_notices_and_power.lua

--- ==============================================================================
--- MODULE: Notification And Power Source Tests
--- DESCRIPTION:
--- A notification counts only when macOS hands it back as sent, and an
--- unreadable power source paces for the battery, reported once per change.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local NOTIFIER = "platform.system.notifier"
local POWER = "platform.system.power_source"
local raises, nothing = World.raises, World.nothing

--- Runs body over a notifier whose native notification answers send() this way.
local function with_notifier(send, body)
	local built = {}
	World.with_adapter(NOTIFIER, { native = { notify = { new = function(properties)
		built[#built + 1] = properties
		return World.object({ send = send })
	end } } }, function(notifier, reported) body(notifier, reported, built) end)
end

local function accepted(note) return note end

helpers.describe("notifier: what is shown", function()
	helpers.it("shows the title, the body and the urgency's caption", function()
		local cases = {
			{ { body = "Done", kind = "warn" }, "Done", "⚠️ common.warning" },
			{ { body = "Done", kind = "error" }, "Done", "🔴 common.error_title" },
			{ { body = "Done", kind = "info" }, "Done", "" }, { { body = "Done", kind = "other" }, "Done", "" },
			{ { body = "Done" }, "Done", "" }, { { body = 7, kind = 7 }, "", "" }, { {}, "", "" }, { nil, "", "" },
			{ 7, "", "" },
		}
		with_notifier(accepted, function(notifier, reported, built)
			for index = 1, 9 do
				local case = cases[index]
				helpers.assert_eq(notifier.send("Updates", case[1]), true, "sent " .. index)
				helpers.assert_eq(built[index], { title = "Updates", informativeText = case[2], subTitle = case[3] },
					"notification " .. index)
			end
			helpers.assert_eq(reported(), {}, "a delivered notification is no incident")
		end)
	end)
end)

helpers.describe("notifier: what counts as delivered", function()
	helpers.it("answers false and one error line for a refusal", function()
		for _, send in ipairs({ nothing, function() return false end, function() return true end,
			function() return World.object({}) end }) do
			with_notifier(send, function(notifier, reported)
				helpers.assert_eq(notifier.send("Updates"), false, "macOS did not take it")
				helpers.assert_eq(reported(), { "error " .. NOTIFIER }, "one error line")
			end)
		end
	end)

	helpers.it("keeps the system's reason when the call raises", function()
		with_notifier(raises, function(notifier, reported)
			helpers.assert_eq(notifier.send("Updates"), false, "macOS did not take it")
			local lines, text = reported()
			helpers.assert_eq(lines, { "error " .. NOTIFIER }, "one error line")
			helpers.assert_contains(text, "native refusal", "it carries the reason")
		end)
	end)
end)

helpers.describe("power source: pacing background work", function()
	--- Asks the adapter once per source in turn.
	local function ask(steps)
		local source
		World.with_adapter(POWER, { native = { battery = { powerSource = function()
			if type(source) == "function" then return source() end
			return source
		end } } }, function(power, reported)
			for _, step in ipairs(steps) do
				source = step[1]
				helpers.assert_eq(power.on_battery(), step[2], step[4])
				helpers.assert_eq(reported(), step[3] and { "warn " .. POWER } or {}, step[4] .. ": reported lines")
			end
		end)
	end

	helpers.it("knows the three sources macOS names, in silence", function()
		ask({ { "Battery Power", true, false, "on its battery" }, { "AC Power", false, false, "on the mains" },
			{ "UPS Power", true, false, "on an emergency supply" } })
	end)

	helpers.it("paces for the battery when the source is unreadable, reporting each change once", function()
		ask({
			{ "Solar", true, true, "an unknown source" }, { "Solar", true, false, "the same one again" },
			{ raises, true, true, "a refusal" }, { raises, true, false, "the same refusal again" },
			{ "AC Power", false, false, "readable again" }, { raises, true, true, "the refusal comes back" },
			{ function() error("AC Power", 0) end, true, true, "a refusal that only names a source" },
			{ nothing, true, true, "no answer" },
		})
	end)
end)
