--- tests/unit/platform/system/test_tray_host_untyped_owner.lua

--- ==============================================================================
--- MODULE: Tray Host Probe Without A Boolean Answer
--- DESCRIPTION:
--- probe() promises a reason whenever it cannot read the session. A bus that
--- answers NameHasOwner with another type than a boolean gave neither facts nor
--- reason, and the log read « could not read the session (nil) ».
--- ==============================================================================

local helpers = require("tests.helpers")

local GIO_NAMES = [[g_bus_get_sync g_dbus_connection_call_sync g_variant_new_string g_variant_new_tuple
	g_variant_get_child_value g_variant_is_of_type g_variant_type_new g_variant_type_free g_variant_unref
	g_object_unref g_variant_get_boolean]]

--- A GIO double that records what is released.
--- @param released table Receives « symbol(name) » per release, in order.
--- @param answers table symbol -> function, for the calls that must answer.
--- @return table
local function gio_double(released, answers)
	local library = {}
	for name in GIO_NAMES:gmatch("%S+") do library[name] = answers[name] or function() end end
	for _, name in ipairs({ "g_object_unref", "g_variant_unref" }) do
		library[name] = function(value) released[#released + 1] = name .. "(" .. tostring(value.name) .. ")" end
	end
	return library
end

--- Runs a body while these modules are the loaded ones.
--- @param modules table name -> module
--- @param body function
--- @return any, any The body's first two results.
local function with_loaded(modules, body)
	local saved = {}
	for name, module in pairs(modules) do
		saved[name] = package.loaded[name]
		package.loaded[name] = module
	end
	local ok, first, second = pcall(body)
	for name in pairs(modules) do package.loaded[name] = saved[name] end
	if not ok then error(first, 0) end
	return first, second
end

helpers.describe("tray host probe: an owner answer that is not a boolean", function()
	helpers.it("(tray-host-untyped-owner) gives a reason and releases the connection", function()
		local released = {}
		local reply = { name = "reply", child = { name = "value" } }
		local gio = gio_double(released, {
			g_bus_get_sync = function() return { name = "bus" } end,
			g_dbus_connection_call_sync = function() return reply end,
			g_variant_get_child_value = function(value) return value.child end,
			g_variant_type_new = function(text) return { name = "type-" .. text } end,
			g_variant_is_of_type = function() return 0 end,
		})
		local ffi = {
			cdef = function() end,
			load = function() return gio end,
			new = function() return { name = "slot" } end,
		}
		local facts, reason = with_loaded({
			ffi = ffi,
			["_generated.native_runtime"] = { x11 = "x11.test", network_runtime = { libraries = { gio = "gio.test" } } },
			["core.timing.engine.timings"] = { ms = function() return 1234 end, sec = function() return 1.234 end },
		}, function()
			return helpers.fresh_module("tray.adapters.status_notifier_host").probe()
		end)
		helpers.assert_nil(facts)
		helpers.assert_eq(reason, "NameHasOwner gave no boolean")
		helpers.assert_eq(released[#released], "g_object_unref(bus)")
		helpers.assert_eq(released[#released - 1], "g_variant_unref(reply)")
	end)
end)
