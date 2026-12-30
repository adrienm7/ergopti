--- tests/unit/platform/input/keyboard_hook/dispatch/test_layer_pointer_reports.lua

--- ==============================================================================
--- MODULE: The Reports Of A Mouse The Navigation Layer Holds
--- DESCRIPTION:
--- Each wheel notch or button the layer binds runs its binding and never reaches
--- the desktop as itself; every other movement, notch and button is relayed.
--- A report that could not be relayed stops the capture, because the grabbed
--- mouse would otherwise be dead.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, LEFT, MIDDLE = 30, 0x110, 0x112
local EV_SYN, EV_KEY, EV_REL = Dispatch.EV_SYN, Dispatch.EV_KEY, Dispatch.EV_REL
local REL_X, REL_HWHEEL, REL_WHEEL, REL_WHEEL_HI, REL_HWHEEL_HI = 0, 6, 8, 11, 12
local VOLUME_UP = 115

local function yes() return true end

--- Runs a capture whose mouse the layer already holds.
--- @param fields table|nil Engine ports (wheel_binding, wheel, button).
--- @param options table|nil { start?, relay? }
local function held(fields, options, body)
	options = options or {}
	local relative = {}
	local ports = { has_combinations = false, pointer_bound = yes }
	for name, port in pairs(fields or {}) do ports[name] = port end
	local start = options.start or {}
	start.onEmitRelative = function(axis, value)
		relative[#relative + 1] = axis .. ":" .. value
		if options.relay then return options.relay() end
		return true
	end
	Dispatch.session({ engine = Engines.new({}, ports), pointers = { Dispatch.MOUSE }, start = start }, function(s)
		s.type({ KEY_A, 1 }, { KEY_A, 0 })
		assert_eq(s.device.grabs, { "grab " .. Dispatch.MOUSE_SLOT })
		s.relative, s.wire = relative, {}
		body(s)
	end)
end

--- An engine that binds the vertical wheel upwards to the volume.
local function volume_wheel(turned)
	return {
		wheel_binding = function(_, axis, direction) return axis == "vertical" and direction == 1 end,
		wheel = function(_, axis, direction)
			turned[#turned + 1] = axis .. " " .. direction
			return { { code = VOLUME_UP, value = 1, holder = "wheel" }, { code = VOLUME_UP, value = 0, holder = "wheel" } }
		end,
	}
end

helpers.describe("held mouse: its wheel", function()
	helpers.it("runs the binding once per notch and drops the fine report of the same notch", function()
		local turned = {}
		held(volume_wheel(turned), nil, function(s)
			s.mouse({ EV_REL, REL_WHEEL_HI, 240 }, { EV_REL, REL_WHEEL, 2 })
			assert_eq(turned, { "vertical 1", "vertical 1" })
			assert_eq(s.wire, { "115:1", "115:0", "115:1", "115:0" })
			assert_eq(s.relative, {})
		end)
	end)

	helpers.it("relays movement, the other directions and an empty notch", function()
		local turned = {}
		held(volume_wheel(turned), nil, function(s)
			s.mouse({ EV_REL, REL_X, 5 }, { EV_REL, REL_WHEEL, -1 }, { EV_REL, REL_WHEEL_HI, -120 }, { EV_REL, REL_HWHEEL, 1 })
			s.mouse({ EV_REL, REL_HWHEEL_HI, 120 }, { EV_REL, REL_WHEEL, 0 })
			assert_eq(s.relative, { "0:5", "8:-1", "11:-120", "6:1", "12:120", "8:0" })
			assert_eq({ turned, s.wire }, { {}, {} })
		end)
	end)

	helpers.it("names a downward or a sideways notch as the layer does", function()
		local asked = {}
		held({ wheel_binding = function(_, axis, direction) asked[#asked + 1] = axis .. " " .. direction; return false end }, nil, function(s)
			s.mouse({ EV_REL, REL_WHEEL, -3 }, { EV_REL, REL_HWHEEL, 2 })
			assert_eq(asked, { "vertical -1", "horizontal 1" })
		end)
	end)

	helpers.it("relays every notch of an engine that binds no wheel", function()
		held(nil, nil, function(s)
			s.mouse({ EV_REL, REL_WHEEL, 1 })
			assert_eq(s.relative, { "8:1" })
		end)
	end)

	helpers.it("goes on after a notch that gave no keys", function()
		local turns = 0
		held({ wheel_binding = yes, wheel = function() turns = turns + 1; return nil end }, nil, function(s)
			s.mouse({ EV_REL, REL_WHEEL, 3 })
			assert_eq({ turns, s.relative, s.hook.isRunning() }, { 3, {}, true })
		end)
	end)

	helpers.it("stops turning once its own keys replaced the engine", function()
		local turns = 0
		held({ wheel_binding = yes, wheel = function()
			turns = turns + 1
			return { { code = VOLUME_UP, value = 1, holder = "wheel" }, { code = VOLUME_UP, value = 0, holder = "wheel" } }
		end }, { start = { onConsume = function(detail)
			if detail.code == VOLUME_UP then package.loaded["platform.input.keyboard_hook"].set_remapper(nil) end
		end } }, function(s)
			s.mouse({ EV_REL, REL_WHEEL, 3 })
			assert_eq({ turns, s.hook.isRunning() }, { 1, false }, "an engine replaced inside its batch ends the capture")
		end)
	end)
end)

helpers.describe("held mouse: its buttons", function()
	helpers.it("runs a bound button's keys instead of its click", function()
		held({ button = function(_, code, value) return code == MIDDLE and { { code = 1, value = value, holder = "button" } } or nil end }, nil, function(s)
			s.mouse({ EV_KEY, MIDDLE, 1 }, { EV_KEY, MIDDLE, 0 }, { EV_KEY, LEFT, 1 }, { EV_KEY, LEFT, 0 })
			assert_eq(s.wire, { "1:1", "1:0", "272:1", "272:0" })
		end)
	end)

	helpers.it("relays every button and key code the kernel defines, and nothing else", function()
		held(nil, nil, function(s)
			s.mouse({ EV_KEY, 0, 1 }, { EV_KEY, 0x300, 1 }, { EV_KEY, LEFT, 3 })
			assert_eq(s.wire, {}, "no key, a code past the last, an unknown edge")
			s.mouse({ EV_KEY, 1, 1 }, { EV_KEY, 1, 2 }, { EV_KEY, 1, 0 }, { EV_KEY, 0x2ff, 1 }, { EV_KEY, 0x2ff, 0 })
			assert_eq(s.wire, { "1:1", "1:2", "1:0", "767:1", "767:0" })
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("ignores the reports that carry no movement and no key", function()
		held(nil, nil, function(s)
			s.mouse({ EV_SYN, 0, 0 }, { 4, 4, 1 })
			assert_eq({ s.wire, s.relative, s.hook.isRunning() }, { {}, {}, true })
		end)
	end)
end)

helpers.describe("held mouse: a report it cannot relay", function()
	helpers.it("stops the capture when a movement is refused or fails", function()
		for name, relay in pairs({ refused = function() return false end, failed = function() error("closed") end }) do
			held(nil, { relay = relay }, function(s)
				s.mouse({ EV_REL, REL_X, 1 })
				assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "emergency_stop" }, name)
			end)
		end
	end)

	helpers.it("leaves a capture started meanwhile alone", function()
		local restart
		held(nil, { relay = function() if restart then restart() end; return false end }, function(s)
			restart = function() restart = nil; s.hook.stop(); s.hook.start(s.start) end
			s.mouse({ EV_REL, REL_X, 1 })
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("stops at once when the grabbed queue lost reports", function()
		held(nil, nil, function(s)
			s.mouse({ EV_SYN, 3, 0 }, { EV_KEY, LEFT, 1 })
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, false })
		end)
	end)
end)

helpers.describe("a keyboard's own tilt wheel", function()
	--- What one relative report of the keyboard becomes.
	local function tilt(relay, options)
		local seen
		options = options or {}
		local relative = {}
		Dispatch.session({ observe = options.observe, start = { onEmitRelative = relay and function(axis, value)
			relative[#relative + 1] = axis .. ":" .. value
			return relay()
		end or nil } }, function(s)
			s.keyboard({ options.type or EV_REL, REL_HWHEEL, -1 })
			seen = { relative, s.logged("warn"), s.hook.isRunning() }
		end)
		return seen
	end

	helpers.it("is relayed under the grab, with one warning when that fails", function()
		assert_eq(tilt(yes), { { "6:-1" }, 0, true })
		assert_eq(tilt(function() return false end), { { "6:-1" }, 1, true })
		assert_eq(tilt(function() error("closed") end), { { "6:-1" }, 1, true })
	end)

	helpers.it("is left alone without a grab, an output or a tilt", function()
		assert_eq(tilt(yes, { observe = true }), { {}, 0, true }, "the desktop already has it")
		assert_eq(tilt(nil), { {}, 0, true })
		assert_eq(tilt(yes, { type = 4 }), { {}, 0, true }, "a scan code")
	end)
end)
