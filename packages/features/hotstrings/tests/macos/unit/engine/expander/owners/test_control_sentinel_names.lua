--- tests/unit/hotstrings/engine/expander/owners/test_control_sentinel_names.lua

--- ==============================================================================
--- MODULE: Control Sentinel Names
--- DESCRIPTION:
--- The names a claimed Karabiner sentinel publishes, which the keymap and the
--- keyboard watchers compare, and what the owner says when it is misused.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.expander.control_sentinels"
local KEYCODE_F20 = 90
local KEYCODE_CONTEXT_MENU = 110

local function with_owner(callback)
	local world = { labels = {}, deferred = {}, errors = {}, signals = {} }
	helpers.with_fresh_modules({ NAME, "platform.input.synthetic_input", "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({
			error = function(tag, format, ...) world.errors[#world.errors + 1] = { tag, format:format(...) } end,
		}, { __index = function() return function() end end })
		package.loaded["platform.input.synthetic_input"] = { defer_after_callback = function(label, fn)
			world.labels[#world.labels + 1] = label
			world.deferred[#world.deferred + 1] = fn
			return true
		end }
		local Sentinels = require(NAME)
		Sentinels.set_listener("observer", function(signal) world.signals[#world.signals + 1] = signal end)
		callback(Sentinels, world)
	end)
end

helpers.describe("control sentinels: the published names", function()
	helpers.it("publishes each tagged signal under its shared name", function()
		with_owner(function(Sentinels, world)
			Sentinels.claim_key(KEYCODE_F20, true, { ctrl = true, alt = true, shift = true })
			Sentinels.claim_key(KEYCODE_F20, true, { ctrl = true, alt = true, cmd = true })
			Sentinels.claim_key(KEYCODE_F20, true, { ctrl = true, alt = true, cmd = true, shift = true })
			Sentinels.claim_key(KEYCODE_CONTEXT_MENU, true)
			helpers.assert_eq(world.signals, { Sentinels.CAPSWORD_ACTIVATED, Sentinels.CAPSWORD_DEACTIVATED,
				Sentinels.TAP_HOLD_COMMAND, Sentinels.TAP_HOLD_MODIFIER })
			helpers.assert_eq(world.signals,
				{ "capsword_activated", "capsword_deactivated", "tap_hold_command", "tap_hold_modifier" })
		end)
	end)

	helpers.it("names what a caller got wrong", function()
		with_owner(function(Sentinels)
			local function refusal(call, ...)
				local ok, message = pcall(call, ...)
				helpers.assert_eq(ok, false)
				return tostring(message)
			end
			helpers.assert_contains(refusal(Sentinels.set_listener, ""), "name must be a non-empty string")
			helpers.assert_contains(refusal(Sentinels.set_listener, "a", 1), "callback must be a function or nil")
			helpers.assert_contains(refusal(Sentinels.publish_nav_layer, 1), "active must be a boolean")
		end)
	end)

	helpers.it("reports a failing listener off the tap, under the keymap's name", function()
		with_owner(function(Sentinels, world)
			Sentinels.set_listener("observer", function() error("broken", 0) end)
			Sentinels.publish_nav_layer(true)
			helpers.assert_eq(world.labels, { "control sentinel listener failure" })
			helpers.assert_eq(world.errors, {})
			world.deferred[1]()
			helpers.assert_eq(world.errors,
				{ { "keymap.control_sentinels", "Sentinel listener 'observer' failed: broken." } })
		end)
	end)
end)
