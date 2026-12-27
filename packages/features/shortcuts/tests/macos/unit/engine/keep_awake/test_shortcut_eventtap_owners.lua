--- tests/unit/shortcuts/engine/keep_awake/test_shortcut_eventtap_owners.lua

--- ==============================================================================
--- MODULE: Shortcut Eventtap Ownership Tests (macOS)
--- DESCRIPTION:
--- The handle every eventtap factory returns: deleting it stops the tap for
--- good, a refused stop stays a debt that blocks the next tap, and each refusal
--- is logged with what failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local function bind(desk, decide)
	return desk.system.bind_tap_keys(nil, decide or function() return nil end)
end

helpers.describe("shortcut eventtap owners", function()
	helpers.it("stops its tap once and stays deleted", function()
		Desk.with({}, function(desk)
			local owner = bind(desk)
			helpers.assert_eq(desk.taps[1].enabled, true)
			helpers.assert_eq(owner:delete(), true)
			helpers.assert_eq(desk.taps[1].enabled, false)
			helpers.assert_eq(owner:delete(), true)
			helpers.assert_eq(desk.taps[1].stops, 1)
			helpers.assert_eq(desk:log_text("error"), "")
		end)
	end)

	helpers.it("ignores a key delivered before the tap is proven live", function()
		local plan = {}
		Desk.with({ tap_plans = { plan } }, function(desk)
			plan.deliver_on_start = desk:event({ keycode = 18 })
			bind(desk, function() return function() end end)
			helpers.assert_eq(plan.early_answer, false)
			helpers.assert_eq(#desk.queue, 0)
		end)
	end)

	helpers.it("keeps an unsettled tap silent and reports why it remains", function()
		for name, plan in pairs({
			stop_false = { stop_false = true },
			still_enabled = { stays_enabled = true },
		}) do
			Desk.with({ tap_plans = { plan } }, function(desk)
				local ran = 0
				local owner = bind(desk, function() return function() ran = ran + 1 end end)
				helpers.assert_eq(owner:delete(), false, name)
				helpers.assert_contains(desk:log_text("error"), "'tap keys' teardown did not settle")
				helpers.assert_eq(desk.taps[1].callback(desk:event({})), false, name)
				helpers.assert_eq(#desk.queue, 0, name)
			end)
		end
	end)

	helpers.it("refuses to claim a tap it could not stop or probe", function()
		for _, plan in ipairs({ { no_stop = true }, { no_probe = true } }) do
			Desk.with({ tap_plans = { plan } }, function(desk)
				local owner = bind(desk)
				if owner then helpers.assert_eq(owner:delete(), false) end
				helpers.assert_contains(desk:log_text("error"), "has no complete teardown contract")
			end)
		end
	end)

	helpers.it("blocks every later tap while a failed one still refuses to stop", function()
		Desk.with({ tap_plans = { { enabled = false, stop_false = true } } }, function(desk)
			helpers.assert_nil(bind(desk))
			helpers.assert_nil(desk.system.bind_wrap_text_if_selected())
			helpers.assert_eq(#desk.taps, 1)
			helpers.assert_eq(desk.taps[1].stops, 2)
			helpers.assert_contains(desk:log_text("error"),
				"'selection wrapping' cannot start while prior cleanup remains pending")
			desk.tap_plans[1].stop_false = false
			helpers.assert_not_nil(desk.system.bind_wrap_text_if_selected())
			helpers.assert_eq(desk.taps[1].stops, 3)
		end)
	end)

	helpers.it("logs a tap that cannot be constructed", function()
		Desk.with({ tap_plans = { { construct_raise = true } } }, function(desk)
			helpers.assert_nil(bind(desk))
			helpers.assert_contains(desk:log_text("error"), "'tap keys' construction failed")
			helpers.assert_contains(desk:log_text("error"), "construction refused")
		end)
	end)
end)

helpers.describe("shortcut eventtap owners, part 2", function()
	helpers.it("names what the Accessibility probe said of a refused activation", function()
		for _, case in ipairs({
			{ trusted = true, expected = "accessibility_trusted=true" },
			{ trusted = false, expected = "accessibility_trusted=false" },
			{ trust_detail = "no answer", expected = "accessibility_trusted=unknown: no answer" },
			{ trust_raises = true, expected = "no permission probe" },
		}) do
			Desk.with({
				tap_plans = { { enabled = false } }, trusted = case.trusted,
				trust_detail = case.trust_detail, trust_raises = case.trust_raises,
			}, function(desk)
				helpers.assert_nil(bind(desk))
				helpers.assert_contains(desk:log_text("error"), case.expected)
				helpers.assert_contains(desk:log_text("error"), "enabled=false")
			end)
		end
	end)

	helpers.it("lets the event through when the callback fails", function()
		Desk.with({}, function(desk)
			bind(desk, function() error("assignment broke", 0) end)
			helpers.assert_eq(desk.taps[1].callback(desk:event({})), false)
			helpers.assert_contains(desk:log_text("error"), "'tap keys' callback failed")
			helpers.assert_contains(desk:log_text("error"), "assignment broke")
		end)
	end)
end)

return true
