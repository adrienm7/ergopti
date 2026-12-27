--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_timings.lua

--- ==============================================================================
--- MODULE: Linux Tap-Holds Submenu, its switch, timings and windows
--- DESCRIPTION:
--- The feature switch, restore and clear, the timing rows, the Reload way out
--- of a capture that cannot remap, and the rows that open a window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

--- The lone tap choices of the built menu.
local function lone_choices(world)
	for _, row in ipairs(world.rows) do
		if row.menu and row.menu[1] and row.menu[1].title == T("menu.tapholds.lone_tap_off") then return row.menu end
	end
	error("no lone tap row")
end

helpers.describe("tap_hold (linux): the timing rows", function()
	helpers.it("writes the lone tap window chosen and refreshes once", function()
		Fixture.with_menu({}, function(world)
			helpers.assert_eq(lone_choices(world)[3].fn(), true)
			helpers.assert_eq({ world.writer.calls[1][1], world.writer.calls[1][2] }, { "set_lone_tap_max_ms", 750 })
			helpers.assert_eq(type(world.writer.calls[1][3]), "function")
			helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 1, 0 })
		end)
	end)

	helpers.it("tells a lone tap window that could not be saved", function()
		for _, failing in ipairs({ { result = false }, { raises = true }, { retired = true } }) do
			Fixture.with_menu({}, function(world)
				world.writer.result, world.writer.raises = failing.result, failing.raises
				if failing.retired then world.manager.live = false end
				helpers.assert_eq(lone_choices(world)[1].fn(), false)
				helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 1, 1 })
				helpers.assert_eq(#world.writer.calls, failing.retired and 0 or 1)
			end)
		end
	end)

	helpers.it("asks for the global and the sticky delay with the value in force", function()
		Fixture.with_menu({ global_seconds = 0.2996, one_shot_ms = 1200 }, function(world)
			Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "300 ms")).fn()
			Fixture.find(world.rows, T("menu.tapholds.sticky_title", "1200 ms")).fn()
			helpers.assert_eq({ world.dialogs.prompts[1].default, world.dialogs.prompts[2].default }, { "300", "1200" })
		end)
	end)
end)

helpers.describe("tap_hold (linux): the switch, restore and clear", function()
	helpers.it("turns the feature off in the file without touching the running engine", function()
		Fixture.with_menu({}, function(world)
			world.rows[1].fn()
			helpers.assert_eq({ world.writer.calls[1][1], world.writer.calls[1][2] }, { "set_enabled", false })
			helpers.assert_eq(world.manager.enabled_calls, {})
			helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 1, 0 })
		end)
	end)

	helpers.it("turns it on in the file, then lifts a runtime « Disable all »", function()
		Fixture.with_menu({ feature = false }, function(world)
			world.rows[1].fn()
			helpers.assert_eq(world.writer.calls[1][2], true)
			helpers.assert_eq(world.manager.enabled_calls, { true })
			helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 1, 0 })
		end)
	end)

	helpers.it("tells a switch that did not take", function()
		Fixture.with_menu({ feature = false }, function(world)
			world.writer.result = false
			world.rows[1].fn()
			helpers.assert_eq(world.manager.enabled_calls, {}, "an unsaved switch starts nothing")
			helpers.assert_eq(#world.dialogs.errors, 1)
		end)
		Fixture.with_menu({ feature = false }, function(world)
			world.manager.set_enabled_answer = false
			world.rows[1].fn()
			helpers.assert_eq(#world.dialogs.errors, 1)
		end)
	end)

	helpers.it("runs the recommended and the clear scope, and reports a refusal", function()
		local applied, answer = {}, true
		local scope = { apply = function(mode) applied[#applied + 1] = mode return answer end }
		Fixture.with_menu({ doubles = { ["tap_hold.engine.scope"] = scope } }, function(world)
			helpers.assert_eq(world.rows[2].fn(), true)
			helpers.assert_eq(world.rows[3].fn(), true)
			helpers.assert_eq(applied, { "recommended", "clear" })
			helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 2, 0 })
			answer = false
			helpers.assert_eq(world.rows[2].fn(), false)
			helpers.assert_eq({ world.refreshes, #world.dialogs.errors }, { 3, 1 })
		end)
	end)

	helpers.it("keeps working for a menu that takes no refresh callback", function()
		Fixture.with_menu({ ctx = { on_menu_changed = "none" } }, function(world)
			world.rows[1].fn()
			helpers.assert_eq(#world.writer.calls, 1)
		end)
	end)
end)

helpers.describe("tap_hold (linux): the rows that open a window", function()
	helpers.it("opens the home row and keyboards editors", function()
		local opened = {}
		local manager = { open_app = function(app) opened[#opened + 1] = app return true end }
		Fixture.with_menu({ doubles = { ["core.ui.ui.webview_manager"] = manager } }, function(world)
			Fixture.find(world.rows, T("menu.tapholds.home_row")).fn()
			Fixture.find(world.rows, T("menu.tapholds.keyboards")).fn()
			helpers.assert_eq(opened, { "home_row", "keyboards_editor" })
		end)
	end)

	helpers.it("opens the layout editor on the navigation layer through the menu's webview", function()
		local opened = {}
		local bridge = { open_editor_window = function(webview, options) opened[#opened + 1] = { webview, options } end }
		local webview = { show = function() end }
		Fixture.with_menu({ ctx = { webview = webview },
			doubles = { ["layouts.ui.layout_manager.bridge"] = bridge } }, function(world)
			Fixture.find(world.rows, T("menu.tapholds.edit_nav_layer")).fn()
			helpers.assert_true(rawequal(opened[1][1], webview))
			helpers.assert_eq(opened[1][2], { nav = true })
		end)
	end)

	helpers.it("logs a layout editor that has no webview to open in", function()
		for name, webview in pairs({ none = false, broken = {} }) do
			local bridge = { open_editor_window = function() error("must not open") end }
			Fixture.with_menu({ ctx = { webview = webview or nil },
				doubles = { ["layouts.ui.layout_manager.bridge"] = bridge } }, function(world)
				Fixture.find(world.rows, T("menu.tapholds.edit_nav_layer")).fn()
				local last = world.lines[#world.lines]
				helpers.assert_eq({ last.level, last.tag }, { "error", "tap_hold.ui.menu_tap_holds" }, name)
			end)
		end
	end)
end)

helpers.describe("tap_hold (linux): the Reload way out of a capture that cannot remap", function()
	--- Runs the Reload row with the daemon answering `answer`.
	--- @return number notices, table world
	local function reload(answer, in_flight)
		local notices, seen = 0, nil
		local refusal = { notify = function() notices = notices + 1 end }
		Fixture.with_menu({ remap = false, doubles = { ["settings.ui.reload_refusal"] = refusal },
			ctx = { on_reload = answer, reload_in_flight = in_flight } }, function(world)
			local row = assert(Fixture.find(world.rows, T("menu.global.reload")), "a Reload row")
			helpers.assert_eq(row.joins_reload, true, "the tray keeps the row live while reloading")
			row.fn()
			seen = world
		end)
		return notices, seen
	end

	local function errors(world)
		local count = 0
		for _, line in ipairs(world.lines) do
			if line.level == "error" and line.tag == "tap_hold.ui.menu_tap_holds" then count = count + 1 end
		end
		return count
	end

	helpers.it("says nothing about an accepted reload", function()
		local notices, world = reload(function() return true end)
		helpers.assert_eq({ notices, errors(world) }, { 0, 0 })
	end)

	helpers.it("says nothing about a reload already in flight", function()
		local notices, world = reload(function() return false end, function() return true end)
		helpers.assert_eq({ notices, errors(world) }, { 0, 0 })
	end)

	helpers.it("says a refused or failed reload", function()
		for name, case in pairs({
			refused = { function() return false end, function() return false end },
			["refused with nothing to ask"] = { function() return false end },
			failed = { function() error("boom") end, function() return true end },
		}) do
			local notices, world = reload(case[1], case[2])
			helpers.assert_eq({ notices, errors(world) }, { 1, 1 }, name)
		end
	end)

	helpers.it("adds no Reload row without a daemon to ask", function()
		Fixture.with_menu({ remap = false }, function(world)
			helpers.assert_nil(Fixture.find(world.rows, T("menu.global.reload")))
		end)
	end)
end)
