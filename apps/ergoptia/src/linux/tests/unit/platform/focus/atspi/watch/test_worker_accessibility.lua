--- tests/unit/platform/focus/atspi/watch/test_worker_accessibility.lua

--- ==============================================================================
--- MODULE: Session Accessibility Switch Tests
--- DESCRIPTION:
--- Reading org.a11y.Status and turning it on when it is off: what the worker
--- reports for each answer of the session bus, and that it owns nothing after.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")
local Worker = require("platform.focus.atspi_focus_watch_worker")

-- The switch's own module turns it on where it can, else the worker does.
local turn_on = require("platform.focus.atspi_switch").turn_on or Worker.ensure_accessibility

local BOUND_MS = 700

--- Asks a prepared session bus for its switch.
local function ensure(prepare)
	local world = Process.new()
	prepare(world.bus, world)
	-- What the worker declared before it asks.
	world.ffi.api.cdef("void g_object_unref(void *object); void g_error_free(void *error);")
	local status = turn_on(world.ffi.api, world.ffi.api.load("libglib-2.0.so.0"),
		world.ffi.api.load("libgobject-2.0.so.0"), BOUND_MS)
	return status, world
end

--- A Get reply holding one value.
local function reply(kind, inner)
	return { type = kind, items = { { type = "v", value = inner } } }
end

helpers.describe("the session's accessibility switch", function()
	helpers.it("leaves a switch that is on alone", function()
		local status, world = ensure(function(bus) bus.enabled = true end)
		helpers.assert_eq(status, "enabled")
		helpers.assert_eq(world.bus.timeouts, { BOUND_MS }, "one bounded question, nothing set")
		helpers.assert_eq(world.owed(), {})
	end)

	helpers.it("turns a switch that is off on, and says so", function()
		local status, world = ensure(function(bus) bus.enabled = false end)
		helpers.assert_eq(status, "enabled_now")
		helpers.assert_eq(world.bus.enabled, true, "applications now publish their fields")
		helpers.assert_eq(world.bus.timeouts, { BOUND_MS, BOUND_MS }, "both calls are bounded")
		helpers.assert_eq(world.owed(), {})
	end)

	helpers.it("starts the accessibility service when it sleeps", function()
		local status, world = ensure(function(bus) bus.enabled, bus.dormant = false, true end)
		helpers.assert_eq(status, "enabled_now")
		helpers.assert_eq(world.bus.enabled, true)
	end)

	helpers.it("answers unavailable for a bus, a service or a reply it cannot use", function()
		for name, prepare in pairs({
			["no GIO library"] = function(_, world) world.libraries["libgio-2.0.so.0"] = nil end,
			["no session bus"] = function(bus) bus.absent = true end,
			["a refused change"] = function(bus) bus.enabled, bus.read_only = false, true end,
			["a refused question"] = function(_, world)
				local gio = world.libraries["libgio-2.0.so.0"]
				gio.g_dbus_connection_call_sync = function(_, _, _, _, _, _, _, _, _, _, slot)
					slot[0] = world.ledger.take("error", {})
					return nil
				end
			end,
			["a reply of another shape"] = function(bus) bus.reply = reply("(s)", { type = "b", value = 1 }) end,
			["a boxed value of another type"] = function(bus) bus.reply = reply("(v)", { type = "s", value = "true" }) end,
		}) do
			local status, world = ensure(prepare)
			helpers.assert_eq(status, "unavailable", name)
			helpers.assert_eq(world.owed(), {}, name .. ": every reference is given back")
		end
	end)

	helpers.it("changes nothing when it could not read the switch", function()
		local _, world = ensure(function(bus) bus.enabled, bus.reply = false, reply("(v)", { type = "s", value = "false" }) end)
		helpers.assert_eq(world.bus.enabled, false)
		helpers.assert_eq(#world.bus.timeouts, 1, "an unread switch is not turned on")
	end)

	helpers.it("frees an error that came with a usable connection", function()
		local status, world = ensure(function(_, world)
			local gio = world.libraries["libgio-2.0.so.0"]
			local connect = gio.g_bus_get_sync
			gio.g_bus_get_sync = function(kind, cancellable, slot)
				slot[0] = world.ledger.take("error", {})
				return connect(kind, cancellable, slot)
			end
		end)
		helpers.assert_eq(status, "enabled")
		helpers.assert_eq(world.owed(), {})
	end)
end)
