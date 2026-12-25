--- tests/unit/platform/input/keyboard_hook/dispatch/test_position_observation.lua

--- ==============================================================================
--- MODULE: Observing One Key's Position For An Editor
--- DESCRIPTION:
--- A page may ask which key is pressed next. The hook tells it once, for the
--- first key that is no modifier, with the modifiers held on every keyboard, and
--- only when that press, its keyboard and the page are all still genuine. The
--- key itself is typed as usual whatever the outcome, and a refused observation
--- is over: it never waits for another key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S = 30, 31
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }

local function yes() return true end
local function no() return false end
local function raise() error("controlled fault") end

--- Enrolls a page and returns what it received.
local function enrol(s, current, receive)
	local seen = {}
	local token = s.hook.capture_position(current or yes, function(facts)
		seen[#seen + 1] = facts
		return (receive or yes)(facts)
	end)
	return seen, token
end

helpers.describe("position observation: what the page hears", function()
	helpers.it("tells the first key that is no modifier, once, and still types it", function()
		Dispatch.session(nil, function(s)
			local seen, token = enrol(s)
			assert_eq(s.hook.position_capture_available(), false, "one page at a time")
			assert_eq(s.hook.capture_position(yes, yes), nil)
			s.type({ 29, 1 }, { KEY_A, 1 }, { KEY_A, 2 }, { KEY_A, 0 }, { KEY_S, 1 })
			assert_eq(seen, { { native_code = KEY_A, mods = { ctrl = true } } })
			assert_eq(s.wire, { "29:1", "30:1", "30:2", "30:0", "31:1" })
			assert_eq({ s.hook.position_capture_available(), s.hook.cancel_position(token) }, { true, true })
		end)
	end)

	helpers.it("names the modifier each held key is, on either keyboard", function()
		for code, name in pairs({ [29] = "ctrl", [97] = "ctrl", [56] = "alt", [42] = "shift", [54] = "shift", [125] = "super", [126] = "super" }) do
			Dispatch.session({ keyboards = BOTH }, function(s)
				local seen = enrol(s)
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, code, 1 })
				s.hook.pump()
				s.type({ KEY_A, 1 })
				assert_eq(seen, { { native_code = KEY_A, mods = { [name] = true } } }, "key " .. code)
			end)
		end
	end)

	helpers.it("ignores releases, repeats and the keys an engine produced", function()
		local engine = Engines.new({ process = function(_, code, value) return { { code = code + 1, value = value } } end },
			{ has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			local seen = enrol(s)
			s.type({ KEY_A, 0 }, { KEY_A, 1 })
			assert_eq(seen, { { native_code = KEY_A, mods = {} } }, "the hand's key, not the engine's")
			assert_eq(s.wire[#s.wire], "31:1")
		end)
	end)

	helpers.it("goes on waiting when a release makes the engine press a key", function()
		local engine = Engines.new({ process = function(_, code, value)
			if code ~= KEY_A then return nil end
			return value == 0 and { { code = 1, value = 1 }, { code = 1, value = 0 } } or {}
		end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ KEY_A, 1 })
			local seen = enrol(s)
			s.type({ KEY_A, 0 })
			assert_eq({ s.wire, seen }, { { "1:1", "1:0" }, {} })
			s.type({ KEY_S, 1 })
			assert_eq(seen, { { native_code = KEY_S, mods = {} } })
		end)
	end)

	helpers.it("answers after a cancellation only to the next page", function()
		Dispatch.session(nil, function(s)
			local first, token = enrol(s)
			assert_eq({ s.hook.cancel_position({}), s.hook.cancel_position(token) }, { false, true })
			local second = enrol(s)
			s.type({ KEY_A, 1 })
			assert_eq({ #first, #second }, { 0, 1 })
			assert_eq(s.hook.cancel_position(token), true, "a finished observation may be cancelled again")
			token.copied = true
			assert_eq(s.hook.cancel_position(token), false, "an altered token is not the one issued")
		end)
	end)

	helpers.it("keeps the next page's observation when a finished one is cancelled", function()
		Dispatch.session(nil, function(s)
			local _, token = enrol(s)
			s.type({ KEY_A, 1 })
			local second = enrol(s)
			s.hook.cancel_position(token)
			s.type({ KEY_S, 1 })
			assert_eq(#second, 1)
		end)
	end)
end)

--- The doubles that make one observed press untrustworthy.
local PRESS_FAULTS = {
	["the page is gone"] = { page = no }, ["the page fails"] = { page = raise },
	["the event has no receipt"] = { event_view = function() return nil end },
	["the event is not native"] = { event_view = function(base, receipt) local view = base(receipt); view.origin = "replay"; return view end },
	["the event names another keyboard"] = { event_view = function(base, receipt) local view = base(receipt); view.source = "/dev/x"; return view end },
	["the event names another slot"] = { event_view = function(base, receipt) local view = base(receipt); view.slot = "x"; return view end },
	["the event names another key"] = { event_view = function(base, receipt) local view = base(receipt); view.code = 99; return view end },
	["the event is not a press"] = { event_view = function(base, receipt) local view = base(receipt); view.value = 2; return view end },
	["the event is stale"] = { event_current = no }, ["the source was reopened"] = { source_current = no },
	["the held keys cannot be read"] = { capture_pressed_keys = function() return nil end },
	["the held keys expired"] = { pressed_keys_view = function() return nil end },
	["the held keys changed"] = { pressed_keys_current = no },
	["the held keys are another device's"] = { pressed_keys_view = function(base, receipt) local view = base(receipt); view.source = "/dev/x"; return view end },
	["the held keys are not native"] = { pressed_keys_view = function(base, receipt) local view = base(receipt); view.origin = "replay"; return view end },
	["the key is not among the held ones"] = { pressed_keys_view = function(base, receipt) local view = base(receipt); view.down = {}; return view end },
	["the layout source fails"] = { source = raise }, ["the layout source has no number"] = { source = function() return "1", nil, yes end },
	["the layout source is negative"] = { source = function() return -1, nil, yes end },
	["the layout source is a fraction"] = { source = function() return 1.5, nil, yes end },
	["the layout source cannot be checked"] = { source = function() return 1 end },
	["the layout source moved"] = { source = function() return 1, nil, no end },
	["the layout check fails"] = { source = function() return 1, nil, raise end },
}

helpers.describe("position observation: a press that proves nothing", function()
	helpers.it("tells the page nothing, types the key and waits for no other", function()
		for name, fault in pairs(PRESS_FAULTS) do
			Dispatch.session(nil, function(s)
				local broken = false
				local seen = enrol(s, function() if broken and fault.page then return fault.page() end; return true end)
				for port, double in pairs(fault) do
					if port == "source" then s.source_generation = double
					elseif port ~= "page" then s.on.reader[port] = double end
				end
				broken = true
				s.type({ KEY_A, 1 })
				broken = false
				s.heal()
				s.type({ KEY_S, 1 })
				assert_eq(seen, {}, name)
				assert_eq({ s.wire[1], s.wire[2] }, { "30:1", "31:1" }, name)
			end)
		end
	end)

	helpers.it("accepts a layout source numbered zero", function()
		Dispatch.session(nil, function(s)
			s.source_generation = function() return 0, nil, yes end
			local seen = enrol(s)
			s.type({ KEY_A, 1 })
			assert_eq(#seen, 1)
		end)
	end)

	helpers.it("tells nothing while the right Alt is held, which is AltGr elsewhere", function()
		Dispatch.session(nil, function(s)
			local seen = enrol(s)
			s.type({ 100, 1 }, { KEY_A, 1 })
			assert_eq(seen, {})
		end)
	end)

	helpers.it("does not take the other keyboard's key for this one's", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			local seen = enrol(s)
			s.device.down[Dispatch.SECOND_SLOT] = { [KEY_A] = true }
			s.on.reader.pressed_keys_view = function(base, receipt)
				local view = base(receipt)
				if view.source == Dispatch.KEYBOARD then view.down = {} end
				return view
			end
			s.type({ KEY_A, 1 })
			assert_eq(seen, {})
		end)
	end)

	helpers.it("is over after the page refused or failed", function()
		for name, receive in pairs({ refused = no, failed = raise }) do
			Dispatch.session(nil, function(s)
				local seen = enrol(s, nil, receive)
				s.type({ KEY_A, 1 }, { KEY_S, 1 })
				assert_eq(#seen, 1, name)
				assert_eq(s.hook.position_capture_available(), true, name)
			end)
		end
	end)
end)

--- Whether a page could ask, and did, once `prepare` changed the session.
local function available(prepare, options)
	local answer
	Dispatch.session(options, function(s)
		if prepare then prepare(s) end
		answer = { s.hook.position_capture_available(), s.hook.capture_position(yes, yes) ~= nil }
	end)
	return answer
end

helpers.describe("position observation: when it can be asked", function()
	helpers.it("needs a running capture that owns a genuine keyboard", function()
		assert_eq(available(), { true, true })
		assert_eq(available(function(s) s.hook.stop() end), { false, false }, "a stopped hook")
		assert_eq(available(nil, { observe = true }), { false, false }, "a hook that only observes")
		assert_eq(available(function(s)
			s.on.finder.physical_sources = function(base, paths) local rows = base(paths); rows[1].physical = false; return rows end
			s.hook.physical_source_receipt()
		end), { false, false }, "a virtual keyboard")
		assert_eq(available(function(s) s.on.reader.source_owner_current = no end), { false, false }, "a reopened keyboard")
		assert_eq(available(function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { Dispatch.EV_SYN, 3, 0 })
			s.hook.pump()
		end), { false, false }, "a keyboard whose queue overflowed")
	end)

	helpers.it("refuses while the capture lost its keyboard, even if the reader still vouches for it", function()
		assert_eq(available(function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { fatal = "unplugged" })
			s.hook.pump()
			s.on.reader.source_owner_current = function() return true, true, true end
			assert_eq(s.hook.isRunning(), false)
		end), { false, false })
	end)

	helpers.it("refuses while the keyboards are being re-read", function()
		Dispatch.session(nil, function(s)
			local during
			s.on.finder.find_devices = function(base)
				during = { s.hook.position_capture_available(), s.hook.capture_position(yes, yes) ~= nil }
				return base()
			end
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			assert_eq(during, { false, false })
			assert_eq(s.hook.position_capture_available(), true)
		end)
	end)
end)

helpers.describe("position observation: what makes it refuse a page", function()
	helpers.it("refuses once any port it relies on was replaced", function()
		local function replaced(module, name)
			return available(function(s)
				local original = s[module][name]
				s[module][name] = function(...) return original(...) end
			end)
		end
		for _, name in ipairs({ "capture_pressed_keys", "pressed_keys_view", "pressed_keys_current", "event_view" }) do
			assert_eq(replaced("reader", name), { false, false }, name)
		end
		assert_eq(replaced("layout", "source_generation"), { false, false })
		assert_eq(available(function(s) s.hook.cancel_position = function() return true end end), { false, false })
		for _, name in ipairs({ "platform.input.keyboard_hook", "platform.input.evdev_reader", "layouts.adapters.xkb_capture",
			"keyboard.engine.keys.combination_engine", "hotstrings.engine.device_finder" }) do
			local answer = available(function() package.loaded[name] = {} end)
			assert_eq(answer, { false, false }, name)
		end
	end)

	helpers.it("takes only a page that can be checked and told, and forgets one already gone", function()
		Dispatch.session(nil, function(s)
			assert_eq({ s.hook.capture_position(nil, yes), s.hook.capture_position(yes, nil) }, {})
			assert_eq(s.hook.capture_position(no, yes), nil)
			assert_eq(s.hook.capture_position(raise, yes), nil)
			assert_eq(s.hook.position_capture_available(), true, "a refused page leaves the place free")
		end)
	end)

	helpers.it("does not let a page enrol another from its own checks", function()
		Dispatch.session(nil, function(s)
			local nested = {}
			local function nest() nested[#nested + 1] = s.hook.capture_position(yes, yes) or false; return true end
			local seen = enrol(s, nest, nest)
			s.type({ KEY_A, 1 })
			assert_eq(#seen, 1)
			assert(#nested > 0)
			for _, token in ipairs(nested) do assert_eq(token, false) end
		end)
	end)
end)
