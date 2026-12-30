--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_classification.lua

--- ==============================================================================
--- MODULE: Keymap Window Classification Tests
--- DESCRIPTION:
--- Which windows hotstrings stay out of, what a password or private window does,
--- and when typing is admitted without a field verdict.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function state(utils)
	local mode, reason = utils.text_automation_state()
	return { mode, reason }
end

helpers.describe("keymap window: an ordinary field", function()
	helpers.it("admits it and binds a destination to it", function()
		local utils, world = Fixture.classified()
		helpers.assert_eq(Fixture.ignored(utils), false)
		helpers.assert_eq((utils.is_secure_field()), false)
		helpers.assert_eq(state(utils), { "field", "field" })
		helpers.assert_eq(select(3, utils.text_automation_state()), 1000 * 1e9)
		local destination = utils.capture_text_destination()
		helpers.assert_eq({ destination.pid, destination.window_id }, { 41, 7 })
		helpers.assert_true(rawequal(destination.app, world.app))
		helpers.assert_true(rawequal(destination.element, world.element))
		helpers.assert_eq(destination.generation, select(2, utils.is_secure_field()))
		helpers.assert_eq(utils.window_mode_admits(), false)
	end)

	helpers.it("keeps the age of a mode that repeats", function()
		local utils, world = Fixture.classified()
		world.clock = world.clock + 100
		utils.ignored_window_rules_changed()
		Fixture.refresh(world)
		helpers.assert_eq(select(3, utils.text_automation_state()), 1000 * 1e9)
	end)

	helpers.it("has no destination without a focused element", function()
		local utils = Fixture.classified(nil, nil, function(world) world.element = nil end)
		helpers.assert_eq(utils.capture_text_destination(), nil)
		helpers.assert_eq(Fixture.ignored(utils), false)
	end)
end)

helpers.describe("keymap window: ignored titles", function()
	local function judged(titles, patterns)
		local utils, world = Fixture.classified(titles, patterns)
		return Fixture.ignored(utils, titles, patterns), utils, world
	end

	helpers.it("ignores an exact title and never logs it", function()
		local ignored, utils, world = judged({ Draft = true })
		helpers.assert_eq(ignored, true)
		helpers.assert_eq(state(utils), { "closed", "ignored_window" })
		helpers.assert_true(Fixture.logged(world, "debug: ", "Window ignored (exact title)."))
		helpers.assert_eq(Fixture.logged(world, "Draft"), false)
	end)

	helpers.it("ignores a title matching a pattern, after one that does not", function()
		local ignored, utils, world = judged({}, { 5, "^Other", "^Dra" })
		helpers.assert_eq(ignored, true)
		helpers.assert_eq(state(utils), { "closed", "ignored_window" })
		helpers.assert_true(Fixture.logged(world, "debug: ", "title pattern 3"))
		helpers.assert_eq(Fixture.logged(world, "warn: "), false)
	end)

	helpers.it("skips and names a malformed pattern", function()
		local ignored, _, world = judged({}, { "(" })
		helpers.assert_eq(ignored, false)
		helpers.assert_true(Fixture.logged(world, "warn: ", "Invalid ignored-window pattern '('"))
	end)

	helpers.it("lets another title through", function()
		helpers.assert_eq((judged({ Other = true }, { "^Other" })), false)
	end)

	helpers.it("applies the rules passed by a later start", function()
		local utils, world = Fixture.classified()
		local generation = select(2, utils.is_ignored_window({}, {}))
		helpers.assert_eq(utils.start_ignored_win_tracking({ Draft = true }, {}), generation)
		utils.ignored_window_rules_changed()
		Fixture.refresh(world)
		helpers.assert_eq(Fixture.ignored(utils, { Draft = true }), true)
	end)

	helpers.it("applies the patterns of a later start to the queued refresh", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking({}, {})
		utils.is_secure_field()
		utils.start_ignored_win_tracking({}, { "Dra" })
		Fixture.refresh(world)
		helpers.assert_eq(utils.capture_text_destination(), nil)
		helpers.assert_eq(state(utils), { "closed", "ignored_window" })
	end)

	helpers.it("reads rules that are not tables as no rules", function()
		local utils, world = Fixture.new()
		utils.start_ignored_win_tracking("Draft", 7)
		utils.is_ignored_window("Draft", 7)
		Fixture.refresh(world)
		helpers.assert_eq((utils.is_ignored_window(nil, nil)), false)
	end)
end)

helpers.describe("keymap window: the driver's own windows", function()
	for name, setup in pairs({
		["the Hammerspoon console"] = function(world) world.app_name = "Hammerspoon" end,
		["a window of this process"] = function(world) world.own_pid = world.pid end,
	}) do
		helpers.it("ignores " .. name .. " without reading its title", function()
			local utils, world = Fixture.classified(nil, nil, function(world)
				setup(world)
				world.broken.title = "throw"
			end)
			helpers.assert_eq(Fixture.ignored(utils), true)
			helpers.assert_eq((utils.is_secure_field()), false)
			helpers.assert_eq(state(utils), { "closed", "ignored_window" })
			helpers.assert_eq(world.latest.title, nil)
		end)
	end

	helpers.it("types into the field run's scratch window", function()
		local utils = Fixture.classified(nil, nil, function(world)
			world.own_pid, world.scratch = world.pid, world.window_id
		end)
		helpers.assert_eq(Fixture.ignored(utils), false)
		helpers.assert_eq((utils.selftest_window_context()), false)
	end)

	for name, setup in pairs({
		["another window than the scratch one"] = function(world) world.scratch = 99 end,
		["a window whose id is unreadable"] = function(world)
			world.scratch, world.broken.window_id = world.window_id, "throw"
		end,
	}) do
		helpers.it("still ignores " .. name, function()
			local utils = Fixture.classified(nil, nil, function(world)
				world.own_pid = world.pid
				setup(world)
			end)
			helpers.assert_eq(Fixture.ignored(utils), true)
		end)
	end

	for name, mode in pairs({ unreadable = "throw", absent = "nil" }) do
		helpers.it("takes another application with an " .. name .. " pid for a stranger", function()
			local utils = Fixture.classified(nil, nil, function(world)
				world.own_pid, world.broken.pid = nil, mode
			end)
			helpers.assert_eq(Fixture.ignored(utils), false)
		end)
	end
end)

helpers.describe("keymap window: passwords and private windows", function()
	local function judged(setup)
		local utils, world = Fixture.classified(nil, nil, setup)
		return utils, world, (utils.is_secure_field())
	end

	helpers.it("closes a password manager without reading its field", function()
		local utils, _, secure = judged(function(world) world.app_name = "Vault" end)
		helpers.assert_eq(secure, true)
		helpers.assert_eq(state(utils), { "closed", "password_app" })
		helpers.assert_eq(utils.capture_text_destination(), nil)
	end)

	local function reprobe(utils, world)
		utils.ignored_window_rules_changed()
		-- A refresh an unreadable field left queued is stale and re-arms once.
		Fixture.refresh(world)
		Fixture.refresh(world)
		return (utils.is_secure_field())
	end

	helpers.it("latches a password field until an ordinary one is seen", function()
		local utils, world, secure = judged(function(world) world.secure = true end)
		helpers.assert_eq(secure, true)
		helpers.assert_eq(state(utils), { "closed", "secure_field" })
		world.secure = nil
		helpers.assert_eq(reprobe(utils, world), nil)
		helpers.assert_eq(state(utils), { "closed", "password_field_latched" })
		helpers.assert_eq(utils.window_mode_admits(), false)
		world.secure = false
		reprobe(utils, world)
		world.secure = nil
		reprobe(utils, world)
		helpers.assert_eq(state(utils), { "window", "focus_unreadable" })
	end)

	helpers.it("forgets the latch when tracking stops", function()
		local utils, world = judged(function(world) world.secure = true end)
		utils.stop()
		world.secure = nil
		utils.start_ignored_win_tracking({}, {})
		reprobe(utils, world)
		helpers.assert_eq(state(utils), { "window", "focus_unreadable" })
	end)

	helpers.it("closes a private window whose field cannot be read", function()
		local utils = judged(function(world)
			world.secure, world.title = nil, "Banque — Navigation privée"
		end)
		helpers.assert_eq(state(utils), { "closed", "private_window" })
	end)

	helpers.it("admits plain hotstrings by window when the field cannot be read", function()
		local utils, world, secure = judged(function(world)
			world.secure, world.detail = nil, "AX refused"
		end)
		helpers.assert_eq(secure, nil)
		helpers.assert_eq(utils.window_mode_admits(), true)
		helpers.assert_true(Fixture.logged(world, "debug: ", "Focused element unreadable: AX refused"))
		helpers.assert_true(Fixture.logged(world, "info: ", "without a password-field check", "focus_unreadable"))
		local lines = #world.logs
		reprobe(utils, world)
		world.secure = false
		reprobe(utils, world)
		world.secure = nil
		reprobe(utils, world)
		for index = lines + 1, #world.logs do
			helpers.assert_eq(world.logs[index]:find("password-field check", 1, true), nil)
		end
	end)
end)
