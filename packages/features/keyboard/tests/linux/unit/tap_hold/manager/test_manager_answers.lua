--- tests/unit/keyboard/tap_hold/manager/test_manager_answers.lua

--- ==============================================================================
--- MODULE: What The Windows And The Shortcuts Ask The Tap-Hold Manager (Linux)
--- DESCRIPTION:
--- The keyboard map asks for the written layer, the home row window for each
--- decision, the shortcuts for the taps the engine owns, and the metrics for one
--- threshold. Each answer is read back from a real configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")

local HOME_ROW = Session.PRESET .. "[home_row]\nenabled = true\n"
local LEFT_CTRL, RIGHT_CTRL = 29, 97

local function window_cases()
	helpers.it("shows the layer as the file writes it, and none without a file", function()
		Session.run({ layers = true }, function(s)
			local written = s.manager.nav_layer()
			helpers.assert_eq({ written.KeyL, written.Digit6 }, { "arrow_right", "repeat_count:6" })
		end)
		Session.run(nil, function(s) helpers.assert_eq(s.manager.nav_layer(), {}) end)
		Session.run({ idle = true }, function(s) helpers.assert_eq(s.manager.nav_layer(), {}, "before the start") end)
	end)

	helpers.it("tells the home row window each decision until it closes", function()
		Session.run({ text = HOME_ROW }, function(s)
			local machine, trace = s.hook.home_row, function() end
			helpers.assert_true(type(machine) == "table")
			helpers.assert_eq({ s.manager.watch_home_row(trace), s.hook.home_row == machine, s.hook.trace == trace },
				{ true, true, true })
			helpers.assert_eq({ s.manager.reload(), s.hook.trace == trace }, { true, true }, "a reload keeps the listener")
			helpers.assert_eq({ s.manager.watch_home_row(nil), s.hook.trace }, { true })
			s.manager.set_paused(true)
			helpers.assert_eq({ s.manager.watch_home_row(trace), s.hook.home_row, s.hook.trace }, { false })
			s.manager.set_paused(false)
			helpers.assert_eq({ s.hook.home_row ~= nil, s.hook.trace }, { true }, "a listener refused is not kept")
		end)
	end)

	helpers.it("splits a tap from a hold at the nearest millisecond", function()
		for seconds, ms in pairs({ ["0.2004"] = 200, ["0.2006"] = 201 }) do
			Session.run({ text = "[tap_hold]\nenabled = true\ninherit_defaults = false\n[tap_hold.keys.caps_lock]\n"
				.. "tap_action = \"enter\"\nhold_modifier = \"ctrl\"\ntime_activation_seconds = " .. seconds .. "\n" }, function(s)
				helpers.assert_eq(s.manager.threshold_ms(), ms)
			end)
		end
	end)
end

local function shortcut_cases()
	helpers.it("names the keys released together, asked at each tap", function()
		local Partners = require("tap_hold.engine.release_partners")
		Session.run(nil, function(s)
			local on = true
			s.manager.set_release_pairs({ { "left_ctrl", "right_ctrl" } }, function() return on end)
			helpers.assert_eq({ Partners.by_code[LEFT_CTRL], Partners.by_code[RIGHT_CTRL], Partners.live() },
				{ { RIGHT_CTRL }, { LEFT_CTRL }, true })
			on = false
			helpers.assert_eq(Partners.live(), false)
			s.manager.set_release_pairs({}, function() return false end)
			helpers.assert_nil(next(Partners.by_code))
		end)
	end)

	helpers.it("knows no dance where no key has one, and refuses a delay that is none", function()
		Session.run({ text = "[tap_hold]\nenabled = true\ninherit_defaults = false\n[tap_hold.keys.tab]\ntap_action = \"copy\"\n" }, function(s)
			local m = s.manager
			helpers.assert_eq({ m.has_tap_dance("tab"), m.has_tap_dance(3), m.claims_tap("tab") }, { false, false, true })
			helpers.assert_eq({ m.set_lone_tap_max_ms(-1), m.set_one_shot_timeout_ms(-1) }, { false, false })
			helpers.assert_eq({ m.lone_tap_max_ms(), m.one_shot_timeout_ms() }, { 500, 2000 })
		end)
	end)

	helpers.it("owns the tap of a key that only dances, and no tap of a key that only holds", function()
		Session.run({ text = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
			.. "[tap_hold.keys.caps_lock]\ntap_action_2 = \"copy\"\nhold_modifier = \"ctrl\"\n"
			.. "[tap_hold.keys.left_ctrl]\nhold_modifier = \"ctrl\"\n[tap_hold.keys.tab]\ntap_action = \"copy\"\n" }, function(s)
			local m = s.manager
			local function of(id) return { m.get_tap_action(id), m.has_tap_dance(id), m.claims_tap(id) } end
			helpers.assert_eq({ of("caps_lock"), of("left_ctrl"), of("tab") },
				{ { "", true, true }, { "", false, false }, { "copy", false, true } })
			m.set_paused(true)
			helpers.assert_eq({ m.has_tap_dance("caps_lock"), m.claims_tap("caps_lock") }, { false, false })
		end)
	end)
end

helpers.describe("tap-hold manager: what a window shows (manager-answers)", window_cases)
helpers.describe("tap-hold manager: what the shortcuts ask (manager-answers)", shortcut_cases)
