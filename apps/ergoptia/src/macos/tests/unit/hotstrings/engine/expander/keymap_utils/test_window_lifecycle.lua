--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_lifecycle.lua

--- ==============================================================================
--- MODULE: Keymap Window Lifecycle Tests
--- DESCRIPTION:
--- Tracking answers nothing outside start and stop, refreshes off the input
--- callback, expires stale verdicts and re-checks a destination.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function closed_answers(utils)
	helpers.assert_eq((utils.is_ignored_window({}, {})), nil)
	helpers.assert_eq((utils.is_secure_field()), nil)
	helpers.assert_eq((utils.selftest_window_context()), nil)
	helpers.assert_eq(utils.capture_text_destination(), nil)
	helpers.assert_eq(utils.window_mode_admits(), false)
	helpers.assert_eq(utils.is_back_at({}), false)
end

helpers.describe("keymap window: before start and after stop", function()
	helpers.it("answers nothing and arms nothing before start", function()
		local utils, world = Fixture.new()
		closed_answers(utils)
		helpers.assert_eq(table.pack(utils.is_secure_field()), { nil, 0, n = 2 })
		helpers.assert_eq(select(2, utils.selftest_window_context()), 0)
		utils.ignored_window_rules_changed()
		helpers.assert_eq({ #world.timers, world.window_reads }, { 0, 0 })
		helpers.assert_eq(table.pack(utils.text_automation_state()), { "closed", "stopped", nil, n = 3 })
		helpers.assert_eq(utils.ignored_window_activity(), { probes = 0, retitle = 0, invalidations = {} })
	end)

	helpers.it("opens with an unknown window", function()
		local utils = Fixture.new()
		helpers.assert_eq(utils.start_ignored_win_tracking({}, {}), 1)
		helpers.assert_true(utils.field_changed_since(0))
		helpers.assert_eq(utils.focus_moved_since(0), false)
		helpers.assert_eq(table.pack(utils.is_ignored_window({}, {})), { nil, 1, n = 2 })
	end)

	helpers.it("releases every timer and watcher", function()
		local utils, world = Fixture.classified()
		helpers.assert_eq(utils.stop(), true)
		closed_answers(utils)
		for _, handle in ipairs(world.watchers) do helpers.assert_eq(handle.running, false) end
		helpers.assert_eq(Fixture.pending(world, 5), 0)
		helpers.assert_eq(select(2, utils.text_automation_state()), "stopped")
		utils.start_ignored_win_tracking({}, {})
		helpers.assert_eq((utils.is_ignored_window({}, {})), nil)
		Fixture.refresh(world)
		helpers.assert_eq(Fixture.ignored(utils), false)
		helpers.assert_eq(#world.watchers, 8)
	end)

	helpers.it("lets a queued callback do nothing once stopped", function()
		local utils, world = Fixture.classified()
		local ttl = world.timers[#world.timers]
		utils.ignored_window_rules_changed()
		local queued = world.timers[#world.timers]
		local app = world.latest.app
		utils.stop()
		ttl.fn()
		queued.fn()
		app.callback("Other", "activated")
		helpers.assert_eq(world.window_reads, 1)
		helpers.assert_eq(utils.ignored_window_activity().probes, 1)
	end)

	for name, case in pairs({
		["refresh timer"] = {
			arm = function(utils) utils.ignored_window_rules_changed() end,
			refuse = "cancel", message = "refresh timer could not be cancelled",
		},
		["periodic timer"] = {
			arm = function() end, refuse = "cancel", message = "TTL timer could not be cancelled",
		},
	}) do
		helpers.it("does not reopen until the " .. name .. " stops", function()
			local utils, world = Fixture.classified()
			case.arm(utils)
			world.refuse.cancel = "false"
			helpers.assert_eq(utils.stop(), false)
			helpers.assert_true(Fixture.logged(world, "error: ", case.message))
			helpers.assert_eq(utils.start_ignored_win_tracking({}, {}), nil)
			world.refuse.cancel = nil
			helpers.assert_true(utils.start_ignored_win_tracking({}, {}) > 0)
		end)
	end
end)

helpers.describe("keymap window: before start and after stop, continued", function()
	for _, kind in ipairs({ "app", "title", "focus", "secure" }) do
		helpers.it("does not reopen while the " .. kind .. " watcher will not stop", function()
			local utils, world = Fixture.classified()
			world.watch[kind] = { stop = "false" }
			helpers.assert_eq(utils.stop(), false)
			helpers.assert_eq(utils.start_ignored_win_tracking({}, {}), nil)
			world.watch[kind] = nil
			helpers.assert_eq(utils.stop(), true)
			helpers.assert_true(utils.start_ignored_win_tracking({}, {}) > 0)
		end)
	end

	helpers.it("cancels a refresh queued before the stop", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		helpers.assert_eq(utils.stop(), true)
		helpers.assert_eq(Fixture.pending(world, 0), 0)
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		helpers.assert_eq(Fixture.pending(world, 0), 1)
	end)
end)

--- A periodic timer that refused to stop, then fires after an invalidation.
local function overtaken(after_invalidation)
	local utils, world = Fixture.classified()
	local ttl = world.timers[#world.timers]
	world.refuse.cancel = "false"
	utils.ignored_window_rules_changed()
	world.refuse.cancel = nil
	after_invalidation(utils, world)
	ttl.timer = nil
	local reads = world.window_reads
	ttl.fn()
	helpers.assert_eq(world.window_reads, reads, "a stale callback reads nothing itself")
	return { Fixture.pending(world, 0), Fixture.pending(world, 5) }
end

helpers.describe("keymap window: the refresh off the input callback", function()
	helpers.it("arms one refresh for a burst of keys", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.is_ignored_window({}, {})
		utils.is_secure_field()
		utils.selftest_window_context()
		helpers.assert_eq({ Fixture.pending(world, 0), world.window_reads }, { 1, 0 })
		Fixture.refresh(world)
		helpers.assert_eq({ Fixture.pending(world, 0), Fixture.pending(world, 5) }, { 0, 1 })
		utils.ignored_window_rules_changed()
		helpers.assert_eq(Fixture.pending(world, 0), 1)
	end)

	helpers.it("arms again after a refused refresh", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		world.refuse.after = "uncommitted"
		utils.is_secure_field()
		world.refuse.after = nil
		world.timers = {}
		utils.is_secure_field()
		helpers.assert_eq(Fixture.pending(world, 0), 1)
	end)

	helpers.it("discards a refresh an invalidation overtook and arms the next", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		utils.ignored_window_rules_changed()
		Fixture.refresh(world)
		helpers.assert_eq({ world.window_reads, Fixture.pending(world, 0) }, { 0, 1 })
		Fixture.refresh(world)
		helpers.assert_eq(world.window_reads, 1)
	end)

	helpers.it("arms no successor for a stale refresh already superseded by a probe", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		utils.ignored_window_rules_changed()
		utils.prewarm_ignored_win_watchers()
		Fixture.refresh(world)
		helpers.assert_eq({ world.window_reads, Fixture.pending(world, 0) }, { 1, 0 })
	end)

	helpers.it("keeps one periodic refresh and renews it", function()
		local utils, world = Fixture.classified()
		utils.prewarm_ignored_win_watchers()
		helpers.assert_eq(Fixture.pending(world, 5), 1)
		Fixture.expire(world)
		helpers.assert_eq({ world.window_reads, Fixture.pending(world, 5) }, { 3, 1 })
		world.timers[#world.timers].fired = true
		utils.prewarm_ignored_win_watchers()
		helpers.assert_eq(Fixture.pending(world, 5), 2)
	end)

	helpers.it("drops the periodic refresh on an invalidation", function()
		local utils, world = Fixture.classified()
		utils.ignored_window_rules_changed()
		helpers.assert_eq(Fixture.pending(world, 5), 0)
		helpers.assert_eq(utils.capture_text_destination(), nil)
	end)

	helpers.it("asks for a new read when overtaken on an unknown window", function()
		helpers.assert_eq(overtaken(function(_, world)
			world.broken.title = "throw"
			Fixture.refresh(world)
			world.timers = { world.timers[#world.timers] }
		end), { 1, 0 })
	end)

	helpers.it("only renews the periodic refresh when overtaken on a known window", function()
		helpers.assert_eq(overtaken(function(utils) utils.prewarm_ignored_win_watchers() end), { 1, 1 })
	end)
end)

helpers.describe("keymap window: the refresh off the input callback, continued", function()
	for name, fire in pairs({ refresh = Fixture.refresh, periodic = Fixture.expire }) do
		helpers.it("stays unclassified and keeps refreshing when the " .. name .. " probe raises", function()
			local utils, world = Fixture.new()
			utils.start_ignored_win_tracking({}, {})
			if name == "periodic" then
				utils.is_secure_field()
				Fixture.refresh(world)
			else
				utils.is_secure_field()
			end
			world.broken.inspect = true
			fire(world)
			helpers.assert_eq(utils.capture_text_destination(), nil)
			helpers.assert_eq(select(2, utils.text_automation_state()), "unclassified")
			helpers.assert_true(Fixture.logged(world, "error: ",
				name == "refresh" and "refresh failed" or "TTL probe failed", "inspect exploded"))
			helpers.assert_eq(Fixture.pending(world, 5), 1)
		end)
	end
end)
