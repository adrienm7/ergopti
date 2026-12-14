--- tests/unit/keyboard/tap_hold/test_engine_layout_matrix.lua

--- ==============================================================================
--- MODULE: Tap-Hold Engine Under Every OS Layout Class
--- DESCRIPTION:
--- Every driver feature is tested under every class of OS keyboard layout
--- (maintainer decision of 2026-12-14). The classes come from the shared list
--- _shared/tests/fixtures/layout_matrix/os_layout_classes.json; for each class
--- with a Linux layout, the engine reads the keys through the class's own
--- key_text (Windows scan codes are the evdev codes of the main block) and
--- holds alt_gr, Ctrl and a layer. The evdev engine works below XKB, so no
--- class may change what it emits, and no modifier may stay down after any
--- scenario (the AZERTY fake LCtrl of 0c75d1cd02 has no evdev twin).
--- ==============================================================================

package.loaded["tests.support.keyboard.engine.tap_hold_engine_fixture"] = nil
local Fixture = require("tests.support.keyboard.engine.tap_hold_engine_fixture")
local Json = require("core.text.engine.json")
local helpers, Engine, DOWN, UP, ALT, CTRL, trail =
	Fixture.helpers, Fixture.Engine, Fixture.DOWN, Fixture.UP, Fixture.ALT, Fixture.CTRL, Fixture.trail

local ALTGR, BACKSPACE = 100, 14

--- The shared layout classes that name a Linux layout.
--- @return table classes
local function linux_classes()
	local path = helpers.driver_root() .. "/../_shared/tests/fixtures/layout_matrix/os_layout_classes.json"
	local fh = assert(io.open(path, "r"), "cannot open " .. path)
	local raw = fh:read("*a")
	fh:close()
	local classes = {}
	for _, class in ipairs(assert(Json.decode(raw), "the layout classes are not valid JSON").classes) do
		if type(class.linux) == "table" then classes[#classes + 1] = class end
	end
	return classes
end

--- An engine reading the keys as the class's layout types them.
--- @param class table A layout class.
--- @param keys table The tap-hold keys.
local function engine_for(class, keys)
	local sample = class.windows.sample
	local text = { [sample[1]] = sample[2] }
	return Engine.new({ keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		nav_layer = require("tests.support.nav_layer_fixture").recommended(),
		key_text = function(code) return text[code] end, plan_text = function() return nil end,
		one_shot_result = function() return nil end })
end

--- Collects the events of several process() answers into one list.
local function collect(all, events)
	for _, ev in ipairs(events or {}) do all[#all + 1] = ev end
end

--- Fails when a key went down more often than it came up.
local function assert_nothing_held(events, label)
	local balance = {}
	for _, ev in ipairs(events) do
		if ev.value == DOWN then balance[ev.code] = (balance[ev.code] or 0) + 1 end
		if ev.value == UP then balance[ev.code] = (balance[ev.code] or 0) - 1 end
	end
	for code, count in pairs(balance) do
		helpers.assert_true(count <= 0, label .. ": key " .. code .. " stays down after the scenario")
	end
end

local function assert_no_ctrl(events, label)
	for _, ev in ipairs(events) do
		helpers.assert_true(ev.code ~= CTRL, label .. ": an AltGr gesture never emits Ctrl (" .. trail(events) .. ")")
	end
end




helpers.describe("tap-hold engine: every OS layout class", function()

	local classes = linux_classes()

	helpers.it("reads at least the AZERTY, QWERTY and QWERTZ classes from the shared list", function()
		local ids = {}
		for _, class in ipairs(classes) do ids[class.id] = true end
		for _, id in ipairs({ "azerty_fr", "qwerty_us", "qwertz_de" }) do
			helpers.assert_true(ids[id], "the shared list names the Linux class " .. id)
		end
	end)

	for _, class in ipairs(classes) do
		local altgr_keys = { left_alt = { tap_action = "backspace", hold_modifier = "alt_gr", time_activation_seconds = 0.2 } }

		helpers.it("[" .. class.id .. "] LAlt held as AltGr holds the right Alt and releases it", function()
			local e, events = engine_for(class, altgr_keys), {}
			collect(events, e:process(ALT, DOWN, 0))
			helpers.assert_true(trail(events):find(ALTGR .. "↓", 1, true) ~= nil, class.label .. ": AltGr is held at once")
			collect(events, e:process(class.windows.sample[1], DOWN, 30))
			collect(events, e:process(class.windows.sample[1], UP, 60))
			local out, tap = e:process(ALT, UP, 400)
			collect(events, out)
			helpers.assert_nil(tap, class.label .. ": a chord is no tap")
			assert_no_ctrl(events, class.label)
			assert_nothing_held(events, class.label)
		end)

		helpers.it("[" .. class.id .. "] LAlt tapped types one plain Backspace", function()
			local e, events = engine_for(class, altgr_keys), {}
			collect(events, e:process(ALT, DOWN, 0))
			collect(events, e:process(ALT, UP, 100))
			helpers.assert_true(trail(events):find(BACKSPACE .. "↓ " .. BACKSPACE .. "↑", 1, true) ~= nil,
				class.label .. ": the tap is Backspace (" .. trail(events) .. ")")
			assert_no_ctrl(events, class.label)
			assert_nothing_held(events, class.label)
		end)

		helpers.it("[" .. class.id .. "] a Left-Ctrl tap-hold and an AltGr hold leave nothing down", function()
			local keys = {
				left_ctrl = { tap_action = "backspace", hold_modifier = "ctrl", time_activation_seconds = 0.2 },
				left_alt = altgr_keys.left_alt,
			}
			local e, events = engine_for(class, keys), {}
			collect(events, e:process(CTRL, DOWN, 0))
			collect(events, e:process(ALT, DOWN, 20))
			collect(events, e:process(class.windows.sample[1], DOWN, 40))
			collect(events, e:process(class.windows.sample[1], UP, 60))
			collect(events, e:process(ALT, UP, 400))
			collect(events, e:process(CTRL, UP, 450))
			assert_nothing_held(events, class.label)
		end)

		helpers.it("[" .. class.id .. "] the navigation layer hold sends its keys and leaves nothing down", function()
			local keys = { left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = 0.2 } }
			local e, events = engine_for(class, keys), {}
			collect(events, e:process(ALT, DOWN, 0))
			collect(events, e:process(36, DOWN, 30))
			collect(events, e:process(36, UP, 60))
			local out, tap = e:process(ALT, UP, 400)
			collect(events, out)
			helpers.assert_nil(tap, class.label .. ": a layer chord is no tap")
			helpers.assert_true(#events > 0, class.label .. ": the layer key emits its action")
			assert_nothing_held(events, class.label)
		end)
	end

end)
