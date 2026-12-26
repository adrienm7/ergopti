--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_retention.lua

--- ==============================================================================
--- MODULE: Keymap Window Retention Tests
--- DESCRIPTION:
--- Rules that must still apply on later reads, watchers that would not stop,
--- and windows whose names run into one another.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function reprobe(utils, world)
	utils.ignored_window_rules_changed()
	Fixture.refresh(world)
	Fixture.refresh(world)
end

local function reason(utils)
	return select(2, utils.text_automation_state())
end

helpers.describe("keymap window: rules on later reads", function()
	for name, rules in pairs({ title = { { Draft = true }, {} }, pattern = { {}, { "Dra" } } }) do
		helpers.it("keeps ignoring by " .. name .. " after the periodic refresh", function()
			local utils, world = Fixture.classified(rules[1], rules[2])
			Fixture.expire(world)
			helpers.assert_eq(reason(utils), "ignored_window")
			helpers.assert_eq(utils.capture_text_destination(), nil)
		end)

		helpers.it("takes a new " .. name .. " rule passed with a key", function()
			local utils, world = Fixture.new()
			utils.start_ignored_win_tracking({}, {})
			utils.is_ignored_window(rules[1], rules[2])
			Fixture.refresh(world)
			helpers.assert_eq(reason(utils), "ignored_window")
		end)

		helpers.it("reads by the start " .. name .. " rule when the field run asks first", function()
			local utils, world = Fixture.new()
			utils.start_ignored_win_tracking(rules[1], rules[2])
			helpers.assert_eq((utils.selftest_window_context()), nil)
			Fixture.refresh(world)
			helpers.assert_eq(reason(utils), "ignored_window")
		end)

		helpers.it("has lost a destination whose window now matches a " .. name .. " rule", function()
			local utils, world = Fixture.classified(rules[1], rules[2], function(world) world.title = "Plain" end)
			local receipt = utils.capture_text_destination()
			world.title = "Draft"
			helpers.assert_eq(utils.is_back_at(receipt), false)
		end)
	end

	helpers.it("keeps the rules when a prewarm passes none", function()
		local utils = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.prewarm_ignored_win_watchers({ Draft = true }, {})
		utils.prewarm_ignored_win_watchers(1, 2)
		helpers.assert_eq(reason(utils), "ignored_window")
	end)

	helpers.it("re-checks a destination at the current time", function()
		local utils, world = Fixture.classified()
		world.clock = 2000
		utils.is_back_at(utils.capture_text_destination() or {})
		helpers.assert_eq(world.asked.now, 2000)
	end)

	helpers.it("ignores an own window that has no id when no scratch window exists", function()
		local utils = Fixture.classified(nil, nil, function(world)
			world.own_pid, world.window_id = world.pid, nil
		end)
		helpers.assert_eq(Fixture.ignored(utils), true)
	end)

	helpers.it("answers the watchers ready while the periodic refresh is armed", function()
		local utils = Fixture.classified()
		helpers.assert_eq(utils.prewarm_ignored_win_watchers(), true)
		helpers.assert_eq(utils.prewarm_ignored_win_watchers(), true)
	end)
end)

helpers.describe("keymap window: transitions by name", function()
	local function moved(before, after)
		local utils, world = Fixture.classified(nil, nil, before)
		local generation = select(2, utils.is_secure_field())
		after(world)
		Fixture.expire(world)
		return utils.focus_moved_since(generation), select(2, utils.is_secure_field()) > generation
	end

	helpers.it("does not confuse window 1 of « 2x » with window 12 of « x »", function()
		helpers.assert_true((moved(function(w) w.window_id, w.app_name = 1, "2x" end,
			function(w) w.window_id, w.app_name = 12, "x" end)))
	end)

	helpers.it("does not confuse where an application name ends and a title starts", function()
		local _, advanced = moved(function(w) w.app_name, w.title = "Ed", "x" end,
			function(w) w.app_name, w.title = "E", "dx" end)
		helpers.assert_true(advanced)
	end)

	helpers.it("moves the focus to an own window the watchers missed", function()
		helpers.assert_true((moved(function() end, function(w) w.app_name, w.window_id = "Hammerspoon", 9 end)))
	end)
end)

helpers.describe("keymap window: a watcher that would not stop", function()
	for kind, event in pairs({ app = "activated", focus = "AXFocusedWindowChanged" }) do
		helpers.it("is not listened to any more (" .. kind .. ")", function()
			local utils, world = Fixture.classified()
			local switches = 0
			utils.set_context_change_listener(function() switches = switches + 1 end)
			world.watch[kind] = { stop = "false" }
			utils.stop()
			world.latest[kind].callback("Other", event)
			helpers.assert_eq(switches, 0)
		end)
	end

	for kind, label in pairs({
		app = "application", title = "title", focus = "focus", secure = "secure-field focus",
	}) do
		helpers.it("is named when the " .. kind .. " watcher refuses to stop", function()
			local utils, world = Fixture.classified()
			world.watch[kind] = { stop = "false" }
			utils.stop()
			helpers.assert_true(Fixture.logged(world, "error: ", "Ignored-window " .. label .. " watcher stop failed"))
		end)
	end

	for kind, label in pairs({ title = "title", secure = "secure-field focus", focus = "focus" }) do
		helpers.it("is named when the old " .. kind .. " watcher blocks a new window", function()
			local utils, world = Fixture.classified()
			world.watch[kind] = { stop = "false" }
			world.pid, world.window_id = 42, 8
			reprobe(utils, world)
			helpers.assert_true(Fixture.logged(world, "error: ", "Ignored-window " .. label .. " watcher stop failed"))
		end)
	end

	for _, kind in ipairs({ "app", "focus", "title" }) do
		helpers.it("ignores a notification delivered while the " .. kind .. " watcher starts", function()
			local utils = Fixture.classified(nil, nil, function(world) world.watch[kind] = { start = "deliver" } end)
			helpers.assert_eq(utils.ignored_window_activity(), { probes = 1, retitle = 0, invalidations = {} })
		end)
	end

	helpers.it("delivers no title change while it blocks a new window", function()
		local utils, world = Fixture.classified()
		world.watch.title = { stop = "false" }
		world.window_id = 8
		reprobe(utils, world)
		local activity = utils.ignored_window_activity()
		world.latest.title.callback()
		helpers.assert_eq(utils.ignored_window_activity(), activity)
	end)

	helpers.it("classifies nothing at once behind a secure-field watcher owing cleanup", function()
		local utils = Fixture.classified(nil, nil, function(world) world.watch.secure = { uncommitted = true } end)
		helpers.assert_eq(reason(utils), "unclassified")
	end)

	helpers.it("reads an unreadable field again at the next key", function()
		local utils, world = Fixture.classified(nil, nil, function(world) world.secure = nil end)
		helpers.assert_eq((utils.is_secure_field()), nil)
		world.secure = false
		Fixture.refresh(world)
		helpers.assert_eq((utils.is_secure_field()), false)
	end)

	helpers.it("delivers no window switch while it blocks a new application", function()
		local utils, world = Fixture.classified()
		world.watch.focus = { stop = "false" }
		world.pid = 42
		reprobe(utils, world)
		local activity = utils.ignored_window_activity()
		world.latest.focus.callback()
		helpers.assert_eq(utils.ignored_window_activity(), activity)
	end)
end)

helpers.describe("keymap window: a watcher that would not stop, continued", function()
	for kind, label in pairs({
		app = "application setup rollback", focus = "focus setup rollback", title = "title setup rollback",
	}) do
		helpers.it("classifies nothing and names a failed " .. label, function()
			local utils, world = Fixture.classified(nil, nil, function(world)
				world.watch[kind] = { start = "false", stop = "false" }
			end)
			helpers.assert_eq(reason(utils), "unclassified")
			helpers.assert_true(Fixture.logged(world, "error: ", "Ignored-window " .. label .. " watcher stop failed"))
		end)
	end

	helpers.it("logs the application watcher once it runs", function()
		local _, world = Fixture.classified()
		helpers.assert_true(Fixture.logged(world, "debug: ", "application watcher started."))
	end)
end)

helpers.describe("keymap window: what stop and restart leave", function()
	helpers.it("closes the text automation on stop", function()
		local utils = Fixture.classified()
		utils.stop()
		local mode, why = utils.text_automation_state()
		helpers.assert_eq({ mode, why }, { "closed", "stopped" })
	end)

	helpers.it("refreshes again after a refresh timer that would not stop", function()
		local utils, world = Fixture.classified()
		utils.ignored_window_rules_changed()
		world.refuse.cancel = "false"
		utils.stop()
		world.refuse.cancel = nil
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		helpers.assert_eq(Fixture.pending(world, 0), 1)
	end)

	helpers.it("takes the window found after a restart for no switch", function()
		local utils, world = Fixture.classified()
		utils.stop()
		world.window_id, world.title = 8, "Other"
		local generation = utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		Fixture.refresh(world)
		helpers.assert_eq(utils.focus_moved_since(generation), false)
	end)

	helpers.it("reports a very long prewarm in milliseconds", function()
		local utils, world = Fixture.new()
		world.slow.title = 100
		utils.start_ignored_win_tracking({}, {})
		utils.prewarm_ignored_win_watchers()
		helpers.assert_true(Fixture.logged(world, "success: ", "(100000.0 ms)"))
	end)

	helpers.it("says nothing when the listener succeeds or was removed", function()
		local utils, world = Fixture.classified()
		utils.set_context_change_listener(function() end)
		world.latest.focus.callback()
		utils.set_context_change_listener(nil)
		world.latest.focus.callback()
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
	end)

	helpers.it("blames the caller that registers something else than a function", function()
		local utils = Fixture.new()
		local ok, err = pcall(function() utils.set_context_change_listener(1) end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "test_window_retention.lua")
	end)

	helpers.it("logs what stays closed when a window is admitted without its field", function()
		local _, world = Fixture.classified(nil, nil, function(world) world.secure = nil end)
		helpers.assert_true(Fixture.logged(world, "info: ", "metrics and AI stay closed there."))
	end)

	for name, app in pairs({
		editor = { "Editor", "context_watchers=0 secure_field=0 destination=0 ms" },
		own = { "Hammerspoon", "app_name=0 context_watchers=0 ms" },
	}) do
		helpers.it("names every stage of a slow " .. name .. " probe", function()
			local _, world = Fixture.classified(nil, nil, function(world)
				world.app_name, world.slow.application = app[1], 0.5
			end)
			helpers.assert_true(Fixture.logged(world, "warn: ", app[2]))
		end)
	end
end)
