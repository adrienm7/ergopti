--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_verdict_age.lua

--- ==============================================================================
--- MODULE: Keymap Window Verdict Age Tests
--- DESCRIPTION:
--- A verdict is good for five seconds, for the scratch window it was read with,
--- and a destination only while the focus is still in its field.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function answers(utils, now)
	return {
		ignored = function() return (utils.is_ignored_window({}, {}, now)) end,
		secure = function() return (utils.is_secure_field(now)) end,
	}
end

helpers.describe("keymap window: the age of a verdict", function()
	for _, name in ipairs({ "ignored", "secure" }) do
		for label, case in pairs({
			["just before five seconds"] = { 1004.999, false },
			["at once"] = { 1000, false },
			["at five seconds"] = { 1005, nil },
			["from a clock gone back"] = { 999, nil },
		}) do
			helpers.it("answers " .. name .. " " .. label, function()
				local utils = Fixture.classified()
				helpers.assert_eq(answers(utils, case[1])[name](), case[2])
				helpers.assert_eq(utils.ignored_window_activity().invalidations.ttl, case[2] == nil and 1 or nil)
			end)
		end

		helpers.it("reads the clock itself for " .. name, function()
			local utils, world = Fixture.classified()
			world.clock = 1006
			helpers.assert_eq(answers(utils)[name](), nil)
		end)
	end

	helpers.it("bounds the window mode by the same age", function()
		local utils, world = Fixture.classified(nil, nil, function(world) world.secure = nil end)
		helpers.assert_eq(utils.window_mode_admits(1000), true)
		helpers.assert_eq(utils.window_mode_admits(1004.999), true)
		helpers.assert_eq(utils.window_mode_admits(1005), false)
		helpers.assert_eq(utils.window_mode_admits(999), false)
		world.clock = 1006
		helpers.assert_eq(utils.window_mode_admits(), false)
	end)

	helpers.it("refuses the window mode in an ignored window", function()
		local utils = Fixture.classified({ Draft = true }, {}, function(world) world.secure = nil end)
		helpers.assert_eq(utils.window_mode_admits(), false)
		helpers.assert_eq(utils.capture_text_destination(), nil)
	end)

	helpers.it("refuses the window mode once the verdict is stale", function()
		local utils = Fixture.classified(nil, nil, function(world) world.secure = nil end)
		utils.ignored_window_rules_changed()
		helpers.assert_eq(utils.window_mode_admits(), false)
	end)

	for name, ask in pairs({
		["a key"] = function(utils) return utils.is_ignored_window({}, {}) end,
		["the field run"] = function(utils) return utils.selftest_window_context() end,
	}) do
		helpers.it("reads the window again for " .. name .. " when the scratch window changes", function()
			local utils, world = Fixture.classified()
			world.scratch = 9
			local verdict, generation = ask(utils)
			helpers.assert_eq(verdict, nil)
			helpers.assert_eq(generation, select(2, utils.is_secure_field()))
			helpers.assert_eq(utils.ignored_window_activity().invalidations.selftest, 1)
		end)
	end

	helpers.it("answers the field run from the classified window", function()
		local utils = Fixture.classified()
		local generation = select(2, utils.is_secure_field())
		helpers.assert_eq(table.pack(utils.selftest_window_context()), { false, generation, n = 2 })
	end)

	helpers.it("copies the activity it reports", function()
		local utils = Fixture.classified()
		utils.ignored_window_rules_changed()
		local activity = utils.ignored_window_activity()
		activity.invalidations.rules = 99
		helpers.assert_eq(utils.ignored_window_activity(), { probes = 1, retitle = 0, invalidations = { rules = 1 } })
	end)
end)

helpers.describe("keymap window: the age of a verdict, continued", function()
	for _, name in ipairs({ "focus_moved_since", "field_changed_since" }) do
		helpers.it(name .. " refuses a missing generation", function()
			local utils = Fixture.new()
			local ok, err = pcall(utils[name], nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, name .. " needs a context generation")
		end)
	end
end)

helpers.describe("keymap window: a remembered destination", function()
	local function captured()
		local utils, world = Fixture.classified()
		return utils, world, utils.capture_text_destination()
	end

	helpers.it("is still owned while the focus never left", function()
		local utils, _, receipt = captured()
		helpers.assert_eq(utils.is_back_at(receipt), true)
		helpers.assert_eq(utils.owns_text_destination(receipt), true)
	end)

	helpers.it("is back but not owned after the focus left and returned", function()
		local utils, world, receipt = captured()
		world.latest.focus.callback()
		Fixture.refresh(world)
		helpers.assert_eq(utils.is_back_at(receipt), true)
		helpers.assert_eq(utils.owns_text_destination(receipt), false)
	end)

	for name, change in pairs({
		["another application"] = function(world) world.pid = 42 end,
		["another window"] = function(world) world.window_id = 8 end,
		["another field"] = function(world) world.element = { "field" } end,
		["no field"] = function(world) world.element = nil end,
		["a password field"] = function(world) world.secure = true end,
		["an unreadable field"] = function(world) world.secure = nil end,
		["an own window"] = function(world) world.app_name = "Hammerspoon" end,
		["an unreadable window"] = function(world) world.broken.focused_window = "nil" end,
	}) do
		helpers.it("is lost in " .. name, function()
			local utils, world, receipt = captured()
			change(world)
			helpers.assert_eq(utils.is_back_at(receipt), false)
		end)
	end

	helpers.it("is nothing without a receipt", function()
		local utils, world = captured()
		local reads = world.window_reads
		helpers.assert_eq(utils.is_back_at(nil), false)
		helpers.assert_eq(world.window_reads, reads)
	end)
end)
