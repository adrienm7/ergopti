--- tests/unit/metrics/ui/typing/test_typing_ingest_subscription.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, One Subscription For Life
--- DESCRIPTION:
--- The dashboard follows the figures by subscribing once to the end of each
--- save. A subscription per opening would refresh the page as many times as the
--- window was ever opened, and a refusal must say what the journal answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.metrics.typing_scope")
local load_dashboard = require("tests.support.metrics.typing_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local scheduler, lines_of = Probe.idle_scheduler, Probe.lines_of

helpers.describe("typing dashboard: its subscription to the figures", function()
	Scope.it("is taken once, however often the window is opened", function()
		local subscriptions = 0
		local dashboard = load_dashboard(scheduler(), function()
			subscriptions = subscriptions + 1
			return true
		end)
		local said = lines_of("debug")
		for _ = 1, 3 do
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(dashboard.close(), true)
		end
		helpers.assert_eq(subscriptions, 1)
		local registered = 0
		for _, line in ipairs(said) do
			if line:find("live-update listener registered", 1, true) then registered = registered + 1 end
		end
		helpers.assert_eq(registered, 1, "the log tells when the live refresh became possible")
	end)

	for label, answer in pairs({ ["nil"] = {}, ["false"] = { false }, ["yes"] = { "yes" } }) do
		Scope.it("names the answer " .. label .. " of a journal that refused", function()
			local dashboard = load_dashboard(scheduler(), function() return answer[1] end)
			local errors = lines_of("error")
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(errors, { "Typing metrics ingest-listener acquisition failed: " .. label .. "." })
		end)
	end
end)
