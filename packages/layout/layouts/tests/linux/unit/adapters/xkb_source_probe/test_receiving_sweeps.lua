--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_sweeps.lua

--- ==============================================================================
--- MODULE: Receiving Source Interruption Sweeps
--- DESCRIPTION:
--- Interrupts the receiving source at each question it asks its writer, one run a
--- question: a single denial, a failure or a close must end it, whatever was going
--- on, and everything it held must come back.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")

local MAP = Receiving.MAP

--- Captures, associates and inspects once.
--- @return any result "value" when nothing was refused on the way.
--- @return table|nil ports
local function whole_life(probe, x)
	local capability = probe.capture_receiving_source(x.kernel)
	local ports = capability and probe.receiving_source_ports(capability)
	if not ports or Receiving.settle(ports) ~= true then return nil, ports end
	return ports.inspect(MAP, 2, function() return "value" end), ports
end

--- How often an undisturbed life asks the writer a question.
--- @return number total
--- @return number captured How many of them before the capability is handed out.
local function questions(name)
	local count, captured
	Receiving.with(function(probe, x)
		local capture = probe.capture_receiving_source
		helpers.assert_eq((whole_life(probe, x)), "value")
		count = x.count[name]
		assert(capture(x.kernel))
		captured = x.count[name] - count
	end)
	return count, captured
end

--- Records a call made to a display that is already closed.
local function watch_closed_display(x)
	for _, name in ipairs({ "XISelectEvents", "XInternAtom", "xcb_send_request64", "xcb_poll_for_reply64",
		"xkb_x11_keymap_new_from_device" }) do
		x.on[name] = function(default, ...)
			if x.count.XCloseDisplay then x.misuse[#x.misuse + 1] = "closed display in " .. name end
			return default(...)
		end
	end
end

--- Runs one life for each question, disturbed at that one only.
--- @param disturb function(probe) Answers the question.
local function sweep(name, disturb, label)
	local total, captured = questions(name)
	helpers.assert_true(total > 20, name)
	for rank = 1, total do
		Receiving.with(function(probe, x)
			watch_closed_display(x)
			x.on[name] = function(default, ...)
				if x.count[name] == rank then return disturb(probe) end
				return default(...)
			end
			local at = label .. " " .. rank .. "/" .. total
			local result, ports = whole_life(probe, x)
			-- A close at the very last question comes after the answer was complete.
			if label ~= "closed" or rank < total then helpers.assert_nil(result, at) end
			if label ~= "closed" then helpers.assert_eq(ports == nil, rank <= captured, at) end
			if ports then
				helpers.assert_eq(ports.retire(), true, at)
				helpers.assert_eq(ports.current(), false, at)
			end
			probe.close()
			helpers.assert_eq(x:leaks(), "", at)
			helpers.assert_nil(next(x.awaited), at)
			helpers.assert_eq(x.count.XCloseDisplay, 1, at)
		end)
	end
end

helpers.describe("xkb receiving sweeps: the writer's answers", function()
	for _, name in ipairs({ "owner_current", "closed" }) do
		helpers.it("ends at any single denial of " .. name, function()
			sweep("writer." .. name, function() return false end, "denied")
		end)

		helpers.it("ends at any single failure of " .. name, function()
			sweep("writer." .. name, function() error("writer failure", 0) end, "failed")
		end)

		helpers.it("gives everything back when closed at any " .. name, function()
			sweep("writer." .. name, function(probe) probe.close() return true end, "closed")
		end)
	end
end)

helpers.describe("xkb receiving sweeps: an inspection", function()
	helpers.it("can be asked again after a denial that did not end the source", function()
		local again = 0
		for rank = 1, 40 do
			Receiving.settled(function(ports, x)
				local first = x.count["writer.closed"]
				x.on["writer.closed"] = function(default) return x.count["writer.closed"] ~= first + rank and default() end
				ports.inspect(MAP, 2, function() return "value" end)
				x.on = {}
				if ports.current() then
					again = again + 1
					helpers.assert_eq(ports.inspect(MAP, 2, function() return "value" end), "value", rank)
				end
			end)
		end
		helpers.assert_true(again > 0)
	end)
end)
