--- tests/unit/ai/engine/bridge/test_bridge_refresh_escape_trap_state.lua

--- ==============================================================================
--- MODULE: Reading whether the Escape trap is live
--- DESCRIPTION:
--- The trap is trusted only when Quartz itself answers that the tap is enabled.
--- An answer that is missing, raised or not a boolean is reported as such and
--- never read as "enabled".
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

--- Shows a tooltip with one native tap behind the trap.
--- @return any committed, string[] errors
local function arm_with(trap)
	local committed, errors
	Fixture.with(nil, function(world)
		_G.hs.eventtap.new = function() return trap end
		committed = world.on_show()
		errors = world.logged("error", "")
	end)
	return committed, errors
end

local function tap(is_enabled)
	return { start = function() end, stop = function() end, isEnabled = is_enabled }
end


helpers.describe("escape trap state", function()
	helpers.it("trusts a tap that answers it is enabled, table or native userdata", function()
		local native = assert(io.tmpfile())
		native:close()
		debug.setmetatable(native, { __index = tap(function() return true end) })
		for _, trap in ipairs({ tap(function() return true end), native }) do
			local committed, errors = arm_with(trap)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(errors, {})
		end
	end)

	helpers.it("asks the tap itself", function()
		local asked = nil
		local trap
		trap = tap(function(self) asked = self; return true end)
		arm_with(trap)
		helpers.assert_true(asked == trap)
	end)

	helpers.it("says why a tap is not trusted", function()
		for _, case in ipairs({
			{ is_enabled = nil, text = "eventtap isEnabled() is unavailable" },
			{ is_enabled = "yes", text = "eventtap isEnabled() is unavailable" },
			{ is_enabled = function() return nil end, text = "eventtap isEnabled() returned nil" },
			{ is_enabled = function() return 1 end, text = "eventtap isEnabled() returned 1" },
			{ is_enabled = function() return false end, text = "eventtap remained disabled" },
			{ is_enabled = function() error("tap gone", 0) end, text = "tap gone", traced = true },
		}) do
			local committed, errors = arm_with(tap(case.is_enabled))
			helpers.assert_eq(committed, false)
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "Escape trap start did not commit: " .. case.text)
			if case.traced then helpers.assert_contains(errors[1], "traceback") end
		end
	end)

	helpers.it("does not restart an armed trap whose state became unreadable", function()
		for _, case in ipairs({
			{ is_enabled = nil, text = "eventtap isEnabled() is unavailable" },
			{ is_enabled = function() return "yes" end, text = "eventtap isEnabled() returned yes" },
			{ is_enabled = function() error("tap gone", 0) end, text = "tap gone" },
		}) do
			local starts = 0
			local trap = tap(function() return true end)
			trap.start = function() starts = starts + 1 end
			Fixture.with(nil, function(world)
				_G.hs.eventtap.new = function() return trap end
				world.on_show()
				trap.isEnabled = case.is_enabled
				helpers.assert_eq(world.on_show(), false)
				helpers.assert_eq(starts, 1)
				local errors = world.logged("error", "")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1],
					"Escape trap state is unreadable; ownership not published: " .. case.text)
			end)
		end
	end)

	helpers.it("does not restart a live trap at the next tooltip", function()
		local starts = 0
		local trap = tap(function() return true end)
		trap.start = function() starts = starts + 1 end
		Fixture.with(nil, function(world)
			_G.hs.eventtap.new = function() return trap end
			helpers.assert_eq(world.on_show(), true)
			helpers.assert_eq(world.on_show(), true)
			helpers.assert_eq(starts, 1)
		end)
	end)
end)

return true
