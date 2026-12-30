--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_watchers.lua

--- ==============================================================================
--- MODULE: Keymap Window Watcher Tests
--- DESCRIPTION:
--- What a focus, title or field change does to the typing context, and how the
--- native watchers follow the focused window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

--- Classified, with a listener counting application and window switches.
local function watched(titles, setup)
	local utils, world = Fixture.classified(titles, {}, setup)
	world.switches = 0
	utils.set_context_change_listener(function() world.switches = world.switches + 1 end)
	return utils, world, select(2, utils.is_secure_field())
end

local function changes(utils, generation)
	return { utils.focus_moved_since(generation), utils.field_changed_since(generation),
		select(2, utils.is_secure_field()) > generation }
end

helpers.describe("keymap window: what a change means", function()
	for _, event in ipairs({ "activated", "deactivated" }) do
		helpers.it("moves the focus when an application is " .. event, function()
			local utils, world, generation = watched()
			world.latest.app.callback("Other", event)
			helpers.assert_eq(Fixture.ignored(utils), nil)
			helpers.assert_eq(changes(utils, generation), { true, true, true })
			helpers.assert_eq(world.switches, 1)
			helpers.assert_eq(utils.ignored_window_activity().invalidations.app, 1)
		end)
	end

	helpers.it("keeps the context when an application is only launched", function()
		local utils, world, generation = watched()
		world.latest.app.callback("Other", "launched")
		helpers.assert_eq(changes(utils, generation), { false, false, false })
		helpers.assert_eq(world.switches, 0)
	end)

	helpers.it("moves the focus on another focused window", function()
		local utils, world, generation = watched()
		world.latest.focus.callback()
		helpers.assert_eq(changes(utils, generation), { true, true, true })
		helpers.assert_eq(world.switches, 1)
		helpers.assert_eq(utils.ignored_window_activity().invalidations.window, 1)
	end)

	helpers.it("changes the field, not the window, on another focused element", function()
		local utils, world, generation = watched()
		world.latest.secure.callback()
		helpers.assert_eq(utils.capture_text_destination(), nil)
		helpers.assert_eq(changes(utils, generation), { false, true, true })
		helpers.assert_eq(world.switches, 0)
		helpers.assert_eq(utils.ignored_window_activity().invalidations.element, 1)
	end)

	helpers.it("keeps the field on a new title when no rule reads titles", function()
		local utils, world, generation = watched()
		local before = utils.capture_text_destination()
		world.latest.title.callback()
		helpers.assert_eq(Fixture.ignored(utils), false)
		helpers.assert_eq(changes(utils, generation), { false, false, true })
		local after = utils.capture_text_destination()
		helpers.assert_eq(before.generation, generation)
		helpers.assert_eq(after.generation, generation + 1)
		helpers.assert_eq({ after.pid, after.window_id }, { 41, 7 })
		helpers.assert_true(rawequal(after.app, before.app) and rawequal(after.element, before.element))
		helpers.assert_eq(utils.ignored_window_activity().retitle, 1)
		helpers.assert_eq(world.window_reads, 1)
	end)

	helpers.it("answers a new title without a destination", function()
		local utils, world = watched(nil, function(world) world.element = nil end)
		world.latest.title.callback()
		helpers.assert_eq(utils.capture_text_destination(), nil)
		helpers.assert_eq(utils.ignored_window_activity().retitle, 1)
	end)

	for name, rules in pairs({ title = { { Other = true }, {} }, pattern = { {}, { "^Other" } } }) do
		helpers.it("reads the window again on a new title under a " .. name .. " rule", function()
			local utils, world = Fixture.classified(rules[1], rules[2])
			local generation = select(2, utils.is_secure_field())
			world.latest.title.callback()
			helpers.assert_eq((utils.is_ignored_window(rules[1], rules[2])), nil)
			helpers.assert_eq(utils.field_changed_since(generation), false)
			helpers.assert_eq(utils.ignored_window_activity().invalidations.title, 1)
			helpers.assert_eq(utils.ignored_window_activity().retitle, 0)
		end)
	end

	helpers.it("reads the window again on a new title while the field is unknown", function()
		local utils, world = watched(nil, function(world) world.secure = nil end)
		world.latest.title.callback()
		helpers.assert_eq(utils.ignored_window_activity().invalidations.title, 1)
	end)
end)

helpers.describe("keymap window: what a change means, continued", function()
	helpers.it("reads the window again on a new title after a failed probe", function()
		local utils, world = watched()
		local title = world.latest.title
		world.broken.title = "throw"
		Fixture.expire(world)
		title.callback()
		helpers.assert_eq(utils.ignored_window_activity().invalidations.title, 1)
	end)

	helpers.it("logs a listener that raises", function()
		local utils, world = watched()
		utils.set_context_change_listener(function() error("listener exploded") end)
		world.latest.focus.callback()
		helpers.assert_true(Fixture.logged(world, "error: ", "listener raised", "listener exploded"))
		utils.set_context_change_listener(nil)
		world.latest.focus.callback()
	end)

	helpers.it("refuses a listener that is no function", function()
		local utils = Fixture.new()
		local ok, err = pcall(utils.set_context_change_listener, "x")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "context change listener must be a function or nil")
	end)
end)

helpers.describe("keymap window: a transition the watchers missed", function()
	local function reprobed(change)
		local utils, world, generation = watched()
		change(world)
		Fixture.expire(world)
		return utils, generation, world
	end

	helpers.it("keeps the context when nothing changed", function()
		local utils, generation = reprobed(function() end)
		helpers.assert_eq(changes(utils, generation), { false, false, false })
	end)

	for name, change in pairs({
		window = function(world) world.window_id = 8 end,
		application = function(world) world.app_name = "Other" end,
	}) do
		helpers.it("moves the focus for another " .. name, function()
			local utils, generation = reprobed(change)
			helpers.assert_eq(changes(utils, generation), { true, true, true })
		end)
	end

	helpers.it("only advances the context for another title", function()
		local utils, generation = reprobed(function(world) world.title = "Other" end)
		helpers.assert_eq(changes(utils, generation), { false, false, true })
	end)

	helpers.it("expects the new title after a title change it was told about", function()
		local utils, world = watched()
		world.latest.title.callback()
		local generation = select(2, utils.is_secure_field())
		world.title = "Other"
		Fixture.expire(world)
		helpers.assert_eq(changes(utils, generation), { false, false, false })
		world.title = "Third"
		Fixture.expire(world)
		helpers.assert_eq(changes(utils, generation), { false, false, true })
	end)

	helpers.it("sees another window behind a title change", function()
		local utils, world = watched()
		world.latest.title.callback()
		local generation = select(2, utils.is_secure_field())
		world.window_id = 8
		Fixture.expire(world)
		helpers.assert_eq(changes(utils, generation), { true, true, true })
	end)

	helpers.it("advances the context once for a failed probe, not again for the window read after it", function()
		local utils, world = watched()
		world.broken.title = "throw"
		Fixture.expire(world)
		local failed = utils.ignored_window_activity().probes
		local generation = select(2, utils.is_ignored_window({}, {}))
		world.broken.title = nil
		world.title = "Other"
		Fixture.expire(world)
		Fixture.refresh(world)
		helpers.assert_true(utils.ignored_window_activity().probes > failed, "the window was read again")
		helpers.assert_eq(Fixture.ignored(utils), false)
		helpers.assert_eq(select(2, utils.is_ignored_window({}, {})), generation)
	end)

	helpers.it("tells two windows without an id apart by application", function()
		local utils, world = watched(nil, function(world) world.broken.window_id = "throw" end)
		local generation = select(2, utils.is_secure_field())
		world.app_name = "Other"
		Fixture.expire(world)
		helpers.assert_eq(changes(utils, generation), { true, true, true })
	end)
end)
