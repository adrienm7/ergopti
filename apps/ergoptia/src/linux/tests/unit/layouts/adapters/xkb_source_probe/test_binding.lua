--- tests/unit/layouts/adapters/xkb_source_probe/test_binding.lua

--- ==============================================================================
--- MODULE: Native Library Binding Of The X11 Source Probe
--- DESCRIPTION:
--- The probe loads libX11, libxkbcommon and, when declared, libXi once. A host
--- that misses a library, a symbol or a type gets a named refusal instead of a
--- crash, and a close or a second bind during the binding never publishes a
--- half-bound bundle.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")
local real = require("ffi")

local MAP = Fixture.keymap("us")

--- Reads through a prepared fixture and returns only the refusal.
local function refusal(options, prepare)
	local reason
	Fixture.with(options, function(probe, x)
		prepare(x, probe)
		local receipt, why = probe.read(MAP, 2)
		helpers.assert_nil(receipt)
		helpers.assert_eq(#x.opened, 0, "a refused binding opens no display")
		reason = why
	end)
	return reason
end

local function library_cases()
	helpers.it("loads each declared library once", function()
		Fixture.with({ xi = true }, function(probe, x)
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(x.loaded,
				{ "libX11.fake", "libX11-xcb.fake", "libxkbcommon.fake", "libxkbcommon-x11.fake", "libXi.fake" })
		end)
	end)

	helpers.it("names a library the host does not have", function()
		for _, name in ipairs({ "x11", "x11_xcb", "xkbcommon", "xkbcommon_x11" }) do
			local reason = refusal({}, function(x) x.runtime[name] = "libabsent.fake" end)
			helpers.assert_eq(reason, "native-x11-libraries-unavailable", name)
		end
	end)

	helpers.it("refuses a libXi that is badly declared or absent", function()
		local cases = {
			{ "", "native-xi-declaration-refused" },
			{ 5, "native-xi-declaration-refused" },
			{ false, "native-xi-declaration-refused" },
			{ "libabsent.fake", "native-xi-library-unavailable" },
		}
		for _, case in ipairs(cases) do
			local reason = refusal({ xi = true }, function(x) x.runtime.xi = case[1] end)
			helpers.assert_eq(reason, case[2], tostring(case[1]))
		end
	end)

	helpers.it("refuses a libXi whose load answers nothing", function()
		local reason = refusal({ xi = true }, function(x)
			x.on.load = function(default, name)
				if name ~= "libXi.fake" then return default(name) end
			end
		end)
		helpers.assert_eq(reason, "native-xi-library-unavailable")
	end)

	helpers.it("names an interpreter without ffi", function()
		local preload = package.preload.ffi
		local called, reason = pcall(refusal, {}, function()
			package.loaded.ffi = nil
			package.preload.ffi = function() error("no ffi in this interpreter") end
		end)
		package.preload.ffi = preload
		helpers.assert_eq(reason, "native-ffi-unavailable")
		helpers.assert_true(called)
	end)
end

local function declaration_cases()
	helpers.it("accepts types an earlier load declared, and refuses any other error", function()
		Fixture.with({}, function(probe, x)
			x.on.cdef = function(default, text)
				default(text)
				error("attempt to redefine 'ErgoptiXkbState' at line 6")
			end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
		local reason = refusal({}, function(x)
			x.on.cdef = function() error("declaration specifier expected near 'Display'") end
		end)
		helpers.assert_eq(reason, "native-declarations-refused")
	end)

	helpers.it("accepts libXi types that already exist when their declaration fails", function()
		Fixture.with({ xi = true }, function(probe, x)
			x.on.cdef = function(default, text)
				default(text)
				if x.count.cdef == 2 then error("attempt to redefine 'ErgoptiXIPropertyCookieV2'") end
			end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)

	helpers.it("refuses libXi types that do not fit the event buffer or are missing", function()
		local event_size
		Fixture.with({}, function(probe) probe.read(MAP, 2) event_size = real.sizeof("ErgoptiXkbEvent") end)
		local cases = {
			oversized = function(x)
				x.ffi.sizeof = function(name) return name:find("Cookie") and event_size + 1 or event_size end
			end,
			untyped_event = function(x)
				x.ffi.typeof = function(name) return name ~= "ErgoptiXIPropertyEventV2" and real.typeof(name) or error("undeclared") end
			end,
			untyped_mask = function(x)
				x.ffi.typeof = function(name) return name ~= "ErgoptiXIPropertyMaskV2" and real.typeof(name) or error("undeclared") end
			end,
			misordered = function(x) x.ffi.offsetof = function() return 8 end end,
		}
		for name, prepare in pairs(cases) do
			helpers.assert_eq(refusal({ xi = true }, prepare), "native-xi-declarations-refused", name)
		end
	end)

	helpers.it("accepts a cookie exactly as large as the event buffer", function()
		Fixture.with({ xi = true }, function(probe, x)
			x.ffi.sizeof = function() return 192 end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)
end

local XLIB = { "XOpenDisplay", "XCloseDisplay", "XkbQueryExtension", "XkbSelectEvents", "XkbSelectEventDetails",
	"XSync", "XPending", "XNextEvent" }
local XINPUT = { "XQueryExtension", "XDefaultRootWindow", "XGetEventData", "XFreeEventData" }

local function port_cases()
	helpers.it("refuses a bundle that misses any function it will need", function()
		local missing = { bridge = { "XGetXCBConnection" }, xkb11 = { "xkb_x11_setup_xkb_extension" },
			xkb = { "xkb_context_new", "xkb_context_unref" }, xi = { "XIQueryVersion", "XISelectEvents" },
			ffi = { "new", "cast" }, x11 = {} }
		for _, names in ipairs({ XLIB, XINPUT }) do
			for _, name in ipairs(names) do table.insert(missing.x11, name) end
		end
		for library, names in pairs(missing) do
			for _, name in ipairs(names) do
				local reason = refusal({ xi = true }, function(x) x[library][name] = nil end)
				helpers.assert_eq(reason, "native-required-ports-refused", name)
			end
		end
	end)

	helpers.it("needs no XInput function when libXi is not declared", function()
		Fixture.with({}, function(probe, x)
			helpers.assert_nil(x.x11.XQueryExtension)
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "unavailable", reason = "native-xi-undeclared" })
		end)
	end)

	helpers.it("accepts a C function or function pointer, never another C value", function()
		pcall(real.cdef, "void free(void *pointer);")
		local free = real.C.free
		local accepted = { free, real.cast("void (*)(void *)", free) }
		for index, port in ipairs(accepted) do
			Fixture.with({ xi = true }, function(probe, x)
				x.x11.XFreeEventData = port
				helpers.assert_eq(probe.read(MAP, 2).group, 0, "callable " .. index)
			end)
		end
		local refused = { real.cast("void (*)(void *)", 0), real.cast("void *", 8), real.new("int", 1), 5, "free", {} }
		for index = 1, 6 do
			local reason = refusal({ xi = true }, function(x) x.x11.XFreeEventData = refused[index] end)
			helpers.assert_eq(reason, "native-required-ports-refused", "not callable " .. index)
		end
	end)
end

local function reentrancy_cases()
	helpers.it("refuses a read made while the libraries are being loaded", function()
		Fixture.with({}, function(probe, x)
			local nested
			x.on.load = function(default, name)
				if not nested then nested = { probe.read(MAP, 2) } end
				return default(name)
			end
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_nil(nested[1])
			helpers.assert_eq(select(2, unpack(nested, 1, 2)), "native-binding-busy")
			helpers.assert_eq(#x.loaded, 4)
		end)
	end)

	helpers.it("publishes nothing when closed during the binding, then binds afresh", function()
		Fixture.with({}, function(probe, x)
			x.on.load = function(default, name) probe.close() return default(name) end
			local receipt, reason = probe.read(MAP, 2)
			helpers.assert_nil(receipt)
			helpers.assert_eq(reason, "native-binding-refused")
			helpers.assert_eq(#x.opened, 0)
			x.on.load = nil
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
			helpers.assert_eq(#x.loaded, 8, "the cancelled bundle was not kept")
		end)
	end)

	helpers.it("turns an error it cannot even print into a refusal, and can bind again", function()
		Fixture.with({}, function(probe, x)
			x.on.cdef = function() error(setmetatable({}, { __tostring = function() error("unprintable") end })) end
			local receipt, reason = probe.read(MAP, 2)
			helpers.assert_nil(receipt)
			helpers.assert_eq(reason, "native-binding-refused")
			x.on.cdef = nil
			helpers.assert_eq(probe.read(MAP, 2).group, 0)
		end)
	end)
end

helpers.describe("xkb source probe: libraries", library_cases)
helpers.describe("xkb source probe: declarations", declaration_cases)
helpers.describe("xkb source probe: required functions", port_cases)
helpers.describe("xkb source probe: binding reentrancy", reentrancy_cases)
