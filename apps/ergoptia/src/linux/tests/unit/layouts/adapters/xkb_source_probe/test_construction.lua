--- tests/unit/layouts/adapters/xkb_source_probe/test_construction.lua

--- ==============================================================================
--- MODULE: Connection Lifetime Of The X11 Source Probe
--- DESCRIPTION:
--- Opening the probe's X connection takes a dozen native calls, and any of them
--- can refuse, throw, or run a callback that closes the probe. Whatever happens,
--- the display and the context it acquired are released once, in order, and what
--- it could not release is never opened over.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

local MAP = Fixture.keymap("us")
local RETIRED = "native-construction-owner-retired"
local PENDING = "native-cookie-retirement-pending"
-- The native calls of one connection, in the order the libraries require.
local STEPS = { "XOpenDisplay", "XkbQueryExtension", "XGetXCBConnection", "xkb_x11_setup_xkb_extension",
	"xkb_context_new", "XkbSelectEvents", "XkbSelectEventDetails", "XQueryExtension", "XIQueryVersion",
	"XDefaultRootWindow", "XISelectEvents" }
local CONTEXT_STEP = 5

--- The calls expected when construction stops during a step: those up to it, then
--- the release of what was acquired.
local function stopped_at(step, acquired_context)
	local calls = {}
	for index = 1, step do calls[index] = STEPS[index] end
	if acquired_context then calls[#calls + 1] = "xkb_context_unref" end
	calls[#calls + 1] = "XCloseDisplay"
	return calls
end

--- Asserts a refusal, then that the next read opens a working connection.
local function assert_refused_then_open(probe, x, reason, label)
	local receipt, why = probe.read(MAP, 2)
	helpers.assert_nil(receipt, label)
	helpers.assert_eq(why, reason, label)
	helpers.assert_eq(x:leaks(), "", label)
	x.on = {}
	helpers.assert_eq(probe.read(MAP, 2).group, 0, label)
end

local function opening_cases()
	helpers.it("asks the server for exactly the events a source change sends", function()
		Fixture.with({ xi = true }, function(probe, x)
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(x.opened, { ":7" })
			for index, name in ipairs(STEPS) do helpers.assert_eq(x.calls[index], name) end
			helpers.assert_eq(x.xkb_version, { 1, 0 })
			helpers.assert_eq(x.selected_events, { 0x100, 7, 7 })
			helpers.assert_eq(x.selected_details, { 0x100, 2, 0xff, 0xff })
			helpers.assert_eq(x.xi_version, { 2, 0 })
			helpers.assert_eq(x.xi_selections, { { root = 469, count = 1, device = 0, bytes = { 0, 16 } } })
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "unavailable", reason = "native-property-unobserved" })
			helpers.assert_eq(x.logs, 1)
		end)
	end)

	helpers.it("keeps one connection per display and follows DISPLAY", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			probe.read(MAP, 2)
			helpers.assert_eq(x.opened, { ":7" })
			x.display_name = ":8"
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(x.opened, { ":7", ":8" })
			helpers.assert_eq(x:leaks(), "context,display", "only the new connection is held")
			probe.close()
			helpers.assert_eq(x:leaks(), "")
		end)
	end)

	helpers.it("names the call that refused and releases what was acquired", function()
		local cases = {
			{ 1, nil, "native-display-unavailable" }, { 2, 0, "native-xkb-unavailable" },
			{ 3, nil, "native-xkb-connection-unavailable" }, { 4, 0, "native-xkb-connection-unavailable" },
			{ 5, nil, "native-context-unavailable" }, { 6, 0, "native-source-events-unavailable" },
			{ 7, 0, "native-source-events-unavailable" }, { 8, 0, "native-property-events-unavailable" },
			{ 9, 1, "native-property-events-unavailable" }, { 11, 1, "native-property-events-unavailable" },
		}
		for _, case in ipairs(cases) do
			local step, answer, reason = case[1], case[2], case[3]
			Fixture.with({ xi = true }, function(probe, x)
				x.on[STEPS[step]] = function() return answer end
				local receipt, why = probe.read(MAP, 2)
				helpers.assert_nil(receipt)
				helpers.assert_eq(why, reason, STEPS[step])
				local expected = step == 1 and { "XOpenDisplay" } or stopped_at(step, step > CONTEXT_STEP)
				helpers.assert_eq(x.calls, expected)
				assert_refused_then_open(probe, x, reason, STEPS[step])
			end)
		end
	end)

	helpers.it("needs XInput 2, whatever later version the server has", function()
		for major, reason in pairs({ [1] = "native-property-events-unavailable", [2] = false, [3] = false }) do
			Fixture.with({ xi = true }, function(probe, x)
				x.on.XIQueryVersion = function(_, _, version) version[0] = major return 0 end
				local receipt, why = probe.read(MAP, 2)
				helpers.assert_eq(receipt == nil and why, reason, "XInput " .. major)
			end)
		end
	end)
end

local function interruption_cases()
	helpers.it("stops at the next step when closed during any native call", function()
		for step, name in ipairs(STEPS) do
			Fixture.with({ xi = true }, function(probe, x)
				x.on[name] = function(default, ...)
					local answer = default(...)
					probe.close()
					return answer
				end
				local receipt, why = probe.read(MAP, 2)
				helpers.assert_nil(receipt, name)
				helpers.assert_eq(why, RETIRED, name)
				helpers.assert_eq(x.calls, stopped_at(step, step >= CONTEXT_STEP), name)
				assert_refused_then_open(probe, x, RETIRED, name)
			end)
		end
	end)

	helpers.it("stops when closed while it allocates its result buffers", function()
		-- The XKB buffers come before the first query, the XInput ones after step 7.
		for allocation, step in pairs({ [1] = 1, [5] = 1, [6] = 7, [12] = 7 }) do
			Fixture.with({ xi = true }, function(probe, x)
				x.on.new = function(default, ...)
					if x.count.new == allocation then probe.close() end
					return default(...)
				end
				local _, why = probe.read(MAP, 2)
				helpers.assert_eq(why, RETIRED, allocation)
				helpers.assert_eq(x.calls, stopped_at(step, step >= CONTEXT_STEP), allocation)
			end)
		end
	end)
end

local function replacement_cases()
	helpers.it("stops when a bound function is replaced under it", function()
		Fixture.with({ xi = true }, function(probe, x)
			local bound = x.x11.XPending
			x.on.XkbQueryExtension = function(default, ...)
				x.x11.XPending = function() return 0 end
				return default(...)
			end
			local _, why = probe.read(MAP, 2)
			helpers.assert_eq(why, RETIRED)
			helpers.assert_eq(x.calls, stopped_at(2, false))
			x.x11.XPending = bound
			x.on = {}
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)

	helpers.it("stops when a bound function can no longer be looked up", function()
		Fixture.with({}, function(probe, x)
			x.on.XkbQueryExtension = function(default, ...)
				x.bridge.XGetXCBConnection = nil
				setmetatable(x.bridge, { __index = function() error("symbol gone") end })
				return default(...)
			end
			local _, why = probe.read(MAP, 2)
			helpers.assert_eq(why, RETIRED)
			helpers.assert_eq(x:leaks(), "")
		end)
	end)

	helpers.it("answers busy to a read made during the opening", function()
		Fixture.with({}, function(probe, x)
			local nested
			x.on.XkbSelectEvents = function(default, ...)
				nested = { probe.read(MAP, 2) }
				nested.reason = select(2, probe.read(MAP, 2))
				return default(...)
			end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_nil(nested[1])
			helpers.assert_eq(nested.reason, "native-connection-busy")
			helpers.assert_eq(#x.opened, 1)
		end)
	end)

	helpers.it("retires a connection closed, broken or orphaned while it is announced", function()
		local cases = {
			closed = function(probe) probe.close() end,
			throwing = function() error("the log sink failed") end,
			replaced = function(_, x) x.x11.XPending = function() return 0 end end,
		}
		for name, act in pairs(cases) do
			Fixture.with({}, function(probe, x)
				local bound = x.x11.XPending
				x.on.log = function(index) if index == 1 then act(probe, x) end end
				local receipt, why = probe.read(MAP, 2)
				helpers.assert_nil(receipt, name)
				helpers.assert_eq(why, RETIRED, name)
				helpers.assert_eq(x:leaks(), "", name)
				x.x11.XPending = bound
				helpers.assert_eq(probe.read(MAP, 2).group, 0, name)
			end)
		end
	end)
end

local function unresolved_cases()
	helpers.it("releases everything when a step throws", function()
		for step, name in ipairs(STEPS) do
			if step ~= 1 and step ~= CONTEXT_STEP then
				Fixture.with({ xi = true }, function(probe, x)
					x.on[name] = function() error("native failure") end
					assert_refused_then_open(probe, x, "native-construction-refused", name)
				end)
			end
		end
	end)

	helpers.it("opens nothing more after an acquisition whose outcome is unknown", function()
		local cases = {
			{ "XOpenDisplay", "native-display-acquisition-unresolved", "" },
			{ "xkb_context_new", "native-context-acquisition-unresolved", "display" },
		}
		for _, case in ipairs(cases) do
			Fixture.with({}, function(probe, x)
				x.on[case[1]] = function() error("native failure") end
				local _, why = probe.read(MAP, 2)
				helpers.assert_eq(why, case[2])
				helpers.assert_eq(probe.property_invalidation_view(),
					{ status = "retiring", reason = "native-construction-retirement-pending" })
				x.on = {}
				probe.close()
				_, why = probe.read(MAP, 2)
				helpers.assert_eq(why, PENDING)
				helpers.assert_eq(x.count.XOpenDisplay, 1)
				helpers.assert_eq(x:leaks(), case[3], "the display stays with the unknown acquisition")
			end)
		end
	end)
end

local function closing_cases()
	helpers.it("releases the context before the display, once", function()
		Fixture.with({ xi = true }, function(probe, x)
			probe.read(MAP, 2)
			x.calls = {}
			probe.close()
			probe.close()
			helpers.assert_eq(x.calls, { "xkb_context_unref", "XCloseDisplay" })
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "unavailable", reason = "native-property-connection-retired" })
			helpers.assert_eq(x.logs, 2, "the opening and the closing are logged")
		end)
	end)

	helpers.it("never retries a release that failed, nor opens over it", function()
		local throws = function() error("native failure") end
		local cases = {
			{ "xkb_context_unref", throws, "context,display" },
			{ "xkb_context_unref", function() return 1 end, "context,display" },
			{ "XCloseDisplay", throws, "display" },
			{ "XCloseDisplay", function() return 1 end, "display" },
		}
		for index, case in ipairs(cases) do
			Fixture.with({}, function(probe, x)
				probe.read(MAP, 2)
				x.on[case[1]] = case[2]
				probe.close()
				probe.close()
				helpers.assert_eq(x.count[case[1]], 1, index)
				helpers.assert_eq(x:leaks(), case[3], index)
				helpers.assert_eq(probe.property_invalidation_view(), { status = "retiring", reason = PENDING })
				local receipt, why = probe.read(MAP, 2)
				helpers.assert_nil(receipt)
				helpers.assert_eq(why, PENDING)
				helpers.assert_eq(x.count.XOpenDisplay, 1)
			end)
		end
	end)
end

local function switching_cases()
	helpers.it("opens no other display while the previous one cannot be closed", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.on.XCloseDisplay = function() return 1 end
			x.display_name = ":8"
			local _, why = probe.read(MAP, 2)
			helpers.assert_eq(why, RETIRED)
			helpers.assert_eq(x.opened, { ":7" })
		end)
	end)

	helpers.it("closes once when a release calls close again", function()
		for _, name in ipairs({ "xkb_context_unref", "XCloseDisplay" }) do
			Fixture.with({}, function(probe, x)
				probe.read(MAP, 2)
				x.on[name] = function(default, ...) probe.close() return default(...) end
				probe.close()
				helpers.assert_eq(x.count.xkb_context_unref, 1)
				helpers.assert_eq(x.count.XCloseDisplay, 1)
				helpers.assert_eq(x:leaks(), "")
				x.on = {}
				helpers.assert_eq(probe.read(MAP, 2).group, 0, "closed for good, so it can reopen")
			end)
		end
	end)

	helpers.it("completes the closing around its log sink", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			local nested
			x.on.log = function()
				x.on.log = nil
				nested = select(2, probe.read(MAP, 2))
				error("the log sink failed")
			end
			probe.close()
			helpers.assert_eq(nested, "native-connection-busy")
			helpers.assert_eq(x:leaks(), "")
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)

	helpers.it("lets a close during a display switch cancel the new opening", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.display_name = ":8"
			x.on.log = function() x.on.log = nil probe.close() end
			local _, why = probe.read(MAP, 2)
			helpers.assert_eq(why, RETIRED)
			helpers.assert_eq(x.opened, { ":7" })
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)
end

helpers.describe("xkb source probe: opening", opening_cases)
helpers.describe("xkb source probe: interrupted opening", interruption_cases)
helpers.describe("xkb source probe: opening under a changing host", replacement_cases)
helpers.describe("xkb source probe: unresolved acquisition", unresolved_cases)
helpers.describe("xkb source probe: closing", closing_cases)
helpers.describe("xkb source probe: closing reentrancy", switching_cases)
