--- tests/unit/ai/ui/menu/startup/test_startup_refused_disarm.lua

--- ==============================================================================
--- MODULE: Startup Refused Disarm
--- DESCRIPTION:
--- Switches the AI off while the timer of the interrupted download refuses to
--- stop: the next switch-on must arm that reattachment again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

--- Boots with a reattachment armed, then switches the AI off with a refused stop.
local function switch_off_refused(f)
	Fixture.boot_reattachment(f)
	f.state.llm_enabled = false
	f.answers["timer.cancel"] = false
	helpers.assert_eq(f.switch.disarm(), false)
	f.answers["timer.cancel"] = nil
end

--- Switches the AI on and proves that the download is dispatched once.
local function assert_reattached(f)
	f.state.llm_enabled = true
	helpers.assert_eq(f.switch.arm(), true)
	helpers.assert_eq(f.live(), { 0.5 })
	f.fire(0.5)
	local dispatched = 0
	for _, call in ipairs(f.take_calls()) do
		if call == "reattach" then dispatched = dispatched + 1 end
	end
	helpers.assert_eq(dispatched, 1)
end

helpers.describe("startup reattachment: a disarm that is refused", function()
	helpers.it("arms the reattachment again over the timer that stayed", function()
		Fixture.with_startup(function(f)
			switch_off_refused(f)
			assert_reattached(f)
		end)
	end)

	helpers.it("arms the reattachment again once the fenced timer ran out", function()
		Fixture.with_startup(function(f)
			switch_off_refused(f)
			f.fire(0.5)
			helpers.assert_eq(f.arguments.reattach, nil, "the AI is off")
			assert_reattached(f)
		end)
	end)

	helpers.it("leaves the reattachment to the switch-on across a pause", function()
		Fixture.with_startup(function(f)
			switch_off_refused(f)
			helpers.assert_eq(f.pause(), true)
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), {}, "the AI is off")
			assert_reattached(f)
		end)
	end)
end)
