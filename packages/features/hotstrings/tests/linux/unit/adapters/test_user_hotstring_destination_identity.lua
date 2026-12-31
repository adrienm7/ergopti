--- tests/unit/hotstrings/adapters/test_user_hotstring_destination_identity.lua

--- ==============================================================================
--- MODULE: Field a programmed hotstring types into (Linux)
--- DESCRIPTION:
--- A programmed hotstring types only in the field it was fired in: the field is
--- named by its bus and object path, never by a window title, and a password,
--- inactive or unnamed field owns nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local function snapshot(overrides)
	local made = { active_scope = true, native_bus_name = ":1.42",
		native_object_path = "/org/a11y/atspi/accessible/7", role = 61 }
	for key, value in pairs(overrides or {}) do made[key] = value end
	return made
end

local function with_focus(body)
	local focus = { cached = snapshot(), fresh = snapshot(), conclusive = true }
	local destination = helpers.load_module_with_dependency("hotstrings.adapters.user_hotstring_destination",
		"platform.focus.atspi_focus", {
			cached_snapshot = function() return focus.cached end,
			get_snapshot = function() return focus.fresh, focus.conclusive end,
		})
	package.loaded["hotstrings.adapters.user_hotstring_destination"] = nil
	body(destination, focus)
end

local REFUSED = {
	["an inactive window"] = { active_scope = false },
	["no bus"] = { native_bus_name = false },
	["a named bus"] = { native_bus_name = "org.editor" },
	["a bus with a suffix"] = { native_bus_name = ":1.42x" },
	["a bus with a prefix"] = { native_bus_name = "x:1.42" },
	["no path"] = { native_object_path = false },
	["a relative path"] = { native_object_path = "7/8" },
	["a password field"] = { role = 40 },
}

helpers.describe("the destination of a programmed hotstring (linux-destination)", function()
	helpers.it("captures the bus and path of an active field, from the daemon's own probe", function()
		with_focus(function(destination, focus)
			focus.fresh = nil
			local receipt = destination.capture()
			helpers.assert_eq(receipt.bus, ":1.42")
			helpers.assert_eq(receipt.path, "/org/a11y/atspi/accessible/7")
		end)
	end)

	helpers.it("captures nothing for a field that cannot be owned", function()
		with_focus(function(destination, focus)
			for why, change in pairs(REFUSED) do
				focus.cached, focus.fresh = snapshot(change), snapshot(change)
				helpers.assert_nil(destination.capture(), why)
				helpers.assert_nil(destination.capture_current(), why)
			end
			focus.cached, focus.fresh = nil, nil
			helpers.assert_nil(destination.capture(), "no observation")
			helpers.assert_nil(destination.capture_current(), "no observation")
		end)
	end)

	helpers.it("takes a fresh capture only from a conclusive probe", function()
		with_focus(function(destination, focus)
			focus.cached = nil
			helpers.assert_eq(destination.capture_current().bus, ":1.42")
			focus.conclusive = false
			helpers.assert_nil(destination.capture_current())
			focus.conclusive = nil
			helpers.assert_nil(destination.capture_current())
		end)
	end)

	helpers.it("still owns only the very field it captured", function()
		with_focus(function(destination, focus)
			local receipt = destination.capture()
			helpers.assert_true(destination.current(receipt))
			focus.fresh = snapshot({ native_object_path = "/org/a11y/atspi/accessible/8" })
			helpers.assert_true(not destination.current(receipt), "another field")
			focus.fresh = snapshot({ native_bus_name = ":1.43" })
			helpers.assert_true(not destination.current(receipt), "another application")
			focus.fresh = snapshot({ role = 40 })
			helpers.assert_true(not destination.current(receipt), "a password field took the focus")
			focus.fresh = snapshot()
			helpers.assert_true(not destination.current(nil), "no receipt")
			helpers.assert_true(not destination.current("atspi"), "not a receipt")
		end)
	end)
end)
