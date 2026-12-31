--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_probe_failures.lua

--- ==============================================================================
--- MODULE: Keymap Window Probe Failure Tests
--- DESCRIPTION:
--- A window that cannot be read stays unclassified, and the log names the stage
--- that failed or waited.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function prewarm(setup)
	local utils, world = Fixture.new()
	setup(world)
	utils.start_ignored_win_tracking({}, {})
	local ready = utils.prewarm_ignored_win_watchers()
	return utils, world, ready
end

local function unclassified(utils, world, stage)
	local mode, reason = utils.text_automation_state()
	helpers.assert_eq({ mode, reason }, { "closed", "unclassified" })
	helpers.assert_eq(utils.capture_text_destination(), nil)
	helpers.assert_true(Fixture.logged(world, "warn: ", "probe stage " .. stage .. ", TTL refresh armed"))
end

helpers.describe("keymap window: an unreadable window", function()
	for name, case in pairs({
		["no focused window"] = { "focused_window", function(w) w.broken.focused_window = "nil" end },
		["a focused window that raises"] = { "focused_window", function(w) w.broken.focused_window = "throw" end },
		["no application"] = { "application", function(w) w.broken.application = "nil" end },
		["an application that raises"] = { "application", function(w) w.broken.application = "throw" end },
		["an application name that raises"] = { "app_name", function(w) w.broken.app_name = "throw" end },
		["an application name that is no text"] = { "app_name", function(w) w.broken.app_name = "number" end },
		["a title that raises"] = { "title", function(w) w.broken.title = "throw" end },
		["a title that is no text"] = { "title", function(w) w.broken.title = "number" end },
		["a refused focus watcher"] = { "context_watchers", function(w) w.watch.focus = { new = "throw" } end },
		["a refused watcher on an own window"] = { "context_watchers", function(w)
			w.app_name, w.watch.focus = "Hammerspoon", { new = "throw" }
		end },
		["no application watcher"] = { "watchers", function(w) w.watch.app = { new = "nil" } end },
	}) do
		helpers.it("stays unclassified with " .. name, function()
			local utils, world, ready = prewarm(case[2])
			helpers.assert_eq(ready, false)
			unclassified(utils, world, case[1])
		end)
	end

	helpers.it("survives a front application it cannot read", function()
		for _, mode in ipairs({ "throw", "nil" }) do
			local _, world, ready = prewarm(function(w) w.broken.front = mode end)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(world.asked.pid, nil)
		end
		local _, world = prewarm(function(w) w.broken.pid = "throw" end)
		helpers.assert_eq(world.asked.pid, nil)
	end)

	helpers.it("charges an unanswered focused window to the front application", function()
		local _, world = prewarm(function(w)
			w.broken.focused_window = "nil"
		end)
		helpers.assert_eq({ world.asked.pid, world.asked.now }, { 41, 1000 })
		helpers.assert_eq({ world.noted.pid, world.noted.seconds, world.noted.now }, { 41, 0, 1000 })
	end)

	helpers.it("measures how long the focused window took to fail", function()
		local _, world = prewarm(function(w)
			local hs = _G.hs
			hs.window.focusedWindow = function()
				w.clock = w.clock + 2
				return nil
			end
		end)
		helpers.assert_eq(world.noted.seconds, 2)
	end)

	helpers.it("does not ask an application known not to answer", function()
		local utils, world, ready = prewarm(function(w) w.unanswering = true end)
		helpers.assert_eq(ready, false)
		helpers.assert_eq(world.window_reads, 0)
		unclassified(utils, world, "focused_window")
	end)

	helpers.it("drops the previous verdict when a refresh fails", function()
		local utils, world = Fixture.classified()
		local generation = select(2, utils.is_secure_field())
		world.broken.title = "throw"
		Fixture.expire(world)
		helpers.assert_eq(utils.capture_text_destination(), nil)
		helpers.assert_eq(utils.window_mode_admits(), false)
		local secure, after = utils.is_secure_field()
		helpers.assert_eq(secure, nil)
		helpers.assert_true(after > generation)
		helpers.assert_true(utils.field_changed_since(generation))
		helpers.assert_eq(utils.focus_moved_since(generation), false)
	end)
end)

helpers.describe("keymap window: a slow probe", function()
	local function slowed(app_name, seconds)
		local _, world = prewarm(function(w) w.app_name, w.slow.application = app_name, seconds end)
		return world
	end

	for name, app in pairs({ editor = "Editor", own = "Hammerspoon" }) do
		helpers.it("names each stage of a slow probe of an " .. name .. " window", function()
			helpers.assert_true(Fixture.logged(slowed(app, 0.5), "warn: ", "Slow ignored-window probe 500 ms",
				"watchers=0 focused_window=0 application=500 app_name=0"))
		end)
	end

	helpers.it("reports from 250 ms, not below", function()
		helpers.assert_true(Fixture.logged(slowed("Editor", 0.25), "Slow ignored-window probe 250 ms"))
		helpers.assert_eq(Fixture.logged(slowed("Editor", 0.249), "Slow ignored-window probe"), false)
	end)

	helpers.it("names the stage a slow failing probe stopped at", function()
		local _, world = prewarm(function(w)
			w.slow.title = 0.5
			w.watch.title = { new = "throw" }
		end)
		helpers.assert_true(Fixture.logged(world, "warn: ", "title=500 context_watchers=0"))
	end)
end)

helpers.describe("keymap window: the prewarm", function()
	helpers.it("announces watchers ready and how long they took", function()
		local _, world, ready = prewarm(function(w) w.slow.title = 0.004 end)
		helpers.assert_eq(ready, true)
		helpers.assert_true(Fixture.logged(world, "start: ", "Preparing ignored-window watchers"))
		helpers.assert_true(Fixture.logged(world, "success: ", "watchers ready (4.0 ms)"))
		helpers.assert_eq(Fixture.pending(world, 5), 1)
	end)

	helpers.it("uses the rules it is given", function()
		local utils = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.prewarm_ignored_win_watchers({ Draft = true }, {})
		helpers.assert_eq(select(2, utils.text_automation_state()), "ignored_window")
		utils.prewarm_ignored_win_watchers({}, { "Dra" })
		helpers.assert_eq(select(2, utils.text_automation_state()), "ignored_window")
		utils.prewarm_ignored_win_watchers(1, 2)
		helpers.assert_eq(select(2, utils.text_automation_state()), "ignored_window")
		utils.prewarm_ignored_win_watchers({}, {})
		helpers.assert_eq(select(2, utils.text_automation_state()), "field")
	end)

	helpers.it("does nothing before tracking starts", function()
		local utils, world = Fixture.new()
		helpers.assert_eq(utils.prewarm_ignored_win_watchers(), false)
		helpers.assert_eq(world.window_reads, 0)
	end)

	helpers.it("says when the periodic refresh could not be armed", function()
		local _, world, ready = prewarm(function(w) w.refuse.after = "uncommitted" end)
		helpers.assert_eq(ready, false)
		helpers.assert_true(Fixture.logged(world, "warn: ", "probe stage passed, TTL refresh not armed"))
	end)
end)
