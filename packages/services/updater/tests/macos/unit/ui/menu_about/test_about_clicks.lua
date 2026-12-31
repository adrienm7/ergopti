--- tests/unit/updater/ui/menu_about/test_about_clicks.lua

--- ==============================================================================
--- MODULE: About Submenu Clicks (macOS)
--- DESCRIPTION:
--- The version row's changelog, the check with and without its window, the one
--- click install of the offered release, the restart that completes a pending
--- install, and the commands below the update block.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")
local Fixture = require("tests.unit.updater.ui.menu_about.menu_about_fixture")

local with_menu = Fixture.with_menu

--- Builds, then returns the check row.
local function check_row(world, ctx)
	world.build(ctx)
	return world.command((world.choice_keys()).ABOUT_SOURCE_CHECK)
end

helpers.describe("about submenu: notes and the check", function()
	helpers.it("opens the changelog of the subscribed channel from both rows", function()
		with_menu(function(world, lines)
			world.build()
			local COMMAND = world.choice_keys()
			world.menu.submenu[1].action()
			world.built.context.commands[COMMAND.ABOUT_CHANGELOG]()
			helpers.assert_eq(#world.changelogs, 2)
			for _, options in ipairs(world.changelogs) do
				helpers.assert_eq(options.channel, "dev")
				helpers.assert_true(options.channel_owner == world.owner)
			end
			helpers.assert_eq(Log.texts(lines, "info"), {
				"User opened changelog from the version row (channel: dev).",
				"Opening changelog window (channel=dev).",
				"User opened changelog (channel: dev).",
				"Opening changelog window (channel=dev).",
			})
		end)
	end)

	helpers.it("follows the installed channel without an owner", function()
		with_menu(function(world)
			world.build({})
			world.menu.submenu[1].action()
			helpers.assert_eq(world.changelogs[1].channel, "installed")
		end)
	end)

	helpers.it("opens the update-check window over the session's owners", function()
		with_menu(function(world, lines)
			local refresh = function() end
			local row = check_row(world, world.context({ updateMenu = refresh }))
			helpers.assert_eq(row.action(), true)
			helpers.assert_true(world.windows[1].checks == world.checks)
			helpers.assert_true(world.windows[1].channel_owner == world.owner)
			helpers.assert_true(world.windows[1].on_change == refresh)
			helpers.assert_nil(world.checked)
			helpers.assert_eq(Log.texts(lines, "info"), { "User asked for an update check (channel: dev)." })
		end)
	end)

	helpers.it("notifies the answer when the window does not open", function()
		for _, case in ipairs({ { state = "error", kind = "warning" }, { state = "up_to_date", kind = "info" } }) do
			with_menu(function(world, lines)
				world.window_answer = "no"
				local refreshed = 0
				world.strings["label.dev"] = "Development"
				local row = check_row(world, world.context({ updateMenu = function() refreshed = refreshed + 1 end }))
				helpers.assert_eq(row.action(), true)
				helpers.assert_eq(world.checked, "dev")
				world.answer({ state = case.state })
				helpers.assert_eq(world.notices,
					{ { "updater.window_title", "body " .. case.state .. " Development gone", case.kind } })
				helpers.assert_eq(refreshed, 1)
				helpers.assert_eq(Log.texts(lines, "warn"),
					{ "The update-check window could not open; the answer is notified instead." })
				helpers.assert_eq(Log.texts(lines, "error"), {})
			end)
		end
	end)

	helpers.it("logs a refused notification and needs no menu refresh", function()
		with_menu(function(world, lines)
			world.window_answer, world.refuse_notice = false, true
			check_row(world).action()
			world.answer({ state = "error" })
			helpers.assert_eq(Log.texts(lines, "error"),
				{ "The update-check answer could not be notified: do not disturb." })
		end)
	end)
end)

helpers.describe("about submenu: a check with no window and no owner", function()
	for label, broken in pairs({
		no_checks = function(world) return world.context({ update_checks = false }) end,
		no_check_now = function(world) world.checks.check_now = nil end,
		no_owner = function(world) return world.context({ channel_owner = false }) end,
		no_get = function(world)
			return world.context({ channel_owner = setmetatable({}, { __index = { get = false } }) })
		end,
	}) do
		helpers.it("cannot check without its window or owners (" .. label .. ")", function()
			with_menu(function(world, lines)
				world.window_answer = false
				local ctx = broken(world)
				if label == "no_get" then
					local calls = 0
					ctx.channel_owner.get = nil
					ctx.channel_owner = setmetatable({}, { __index = function()
						calls = calls + 1
						if calls == 1 then return function() return "dev" end end
					end })
				end
				helpers.assert_eq(check_row(world, ctx).action(), false)
				helpers.assert_nil(world.checked)
				local errors = Log.texts(lines, "error")
				helpers.assert_eq(errors[#errors],
					"No automatic-check owner: the update check cannot run without its window.")
			end)
		end)
	end

	helpers.it("answers false for a check that was not dispatched", function()
		with_menu(function(world)
			world.window_answer = false
			world.checks.check_now = function() return "sent" end
			helpers.assert_eq(check_row(world).action(), false)
		end)
	end)
end)

helpers.describe("about submenu: install and restart clicks", function()
	local function offered(world, ctx)
		world.latest = { tag = "v2.0.0", channel = "dev" }
		return check_row(world, ctx)
	end

	helpers.it("installs exactly the offered release on its click", function()
		with_menu(function(world, lines)
			local row = offered(world)
			helpers.assert_eq(row.action(), true)
			helpers.assert_eq(world.installs, { { "dev", "v2.0.0" } })
			helpers.assert_eq(Log.texts(lines, "info"),
				{ "User triggered one-click update to v2.0.0 (channel: dev)." })
			world.install = function() return "sent" end
			helpers.assert_eq(row.action(), false)
			world.install = function() error("launcher gone") end
			helpers.assert_eq(row.action(), false)
		end)
	end)

	for label, change in pairs({
		channel = function(world) world.owner.get = function() return "main" end end,
		tag = function(world) world.latest = { tag = "v3.0.0", channel = "dev" } end,
		offer_channel = function(world) world.latest = { tag = "v2.0.0", channel = "main" } end,
		offer_gone = function(world) world.latest = nil end,
		offer_text = function(world) world.latest = "v2.0.0" end,
		mutated = function(world) world.latest.tag = "v3.0.0" end,
		owner_get = function(world) world.owner.get = nil end,
		checks_latest = function(world) world.checks.latest = nil end,
	}) do
		helpers.it("installs nothing once the offer changed (" .. label .. ")", function()
			with_menu(function(world)
				local row = offered(world)
				change(world)
				helpers.assert_eq(row.action(), false)
				helpers.assert_eq(world.installs, {})
			end)
		end)
	end

	helpers.it("completes a pending install instead of checking", function()
		with_menu(function(world, lines)
			world.strings["menu.about.restart_to_finish_install"] = "Restart to finish {tag}"
			world.pending = { tag = "v2.1.0" }
			local row = offered(world)
			helpers.assert_eq(row.label, "Restart to finish v2.1.0")
			helpers.assert_eq(row.action(), "completed")
			helpers.assert_eq({ world.completed, #world.installs, #world.windows }, { 1, 0, 0 })
			helpers.assert_eq(Log.texts(lines, "info"), { "User asked to restart on installed release v2.1.0." })
		end)
	end)

	for label, pending in pairs({ text = "v2", no_tag = {}, number_tag = { tag = 2 } }) do
		helpers.it("ignores a pending install without a tag (" .. label .. ")", function()
			with_menu(function(world)
				world.pending = pending
				helpers.assert_nil(check_row(world).label)
			end)
		end)
	end
end)

helpers.describe("about submenu: the commands below the updates", function()
	helpers.it("hands the renderer the context, the session's actions and its getters", function()
		with_menu(function(world)
			local keys = require("settings._generated.keys")
			local start, uninstall = function() end, function() end
			local getters = { mine = function() return "kept" end }
			local ctx = world.context({ marker = 1, state_getters = getters })
			world.build(ctx, { start_at_login = start, uninstall = uninstall })
			local rendered = world.built.context
			helpers.assert_eq(rendered.marker, 1)
			helpers.assert_true(rendered ~= ctx)
			helpers.assert_true(rendered.commands[keys.COMMAND.START_AT_LOGIN] == start)
			helpers.assert_true(rendered.commands["uninstall"] == uninstall)
			helpers.assert_eq(rendered.state_getters.mine(), "kept")
			helpers.assert_eq(rendered.state_getters.installed_build(), true)
			helpers.assert_eq(rendered.state_getters.startup_command_available(), true)
			helpers.assert_eq(rendered.state_getters.start_at_login_enabled(), "login-state")
			helpers.assert_nil(getters.installed_build, "the caller's getters are not written")
			rendered.commands[keys.COMMAND.ABOUT_RELEASES_PAGE]()
			helpers.assert_eq(world.opened, { "https://example.test/releases" })
		end)
	end)

	helpers.it("registers no session command without actions and no getter of a bad table", function()
		with_menu(function(world)
			local keys = require("settings._generated.keys")
			world.local_source = true
			world.build(world.context({ state_getters = "x" }), "actions")
			local rendered = world.built.context
			helpers.assert_nil(rendered.commands[keys.COMMAND.START_AT_LOGIN])
			helpers.assert_nil(rendered.commands["uninstall"])
			helpers.assert_eq(rendered.state_getters.installed_build(), false)
		end)
	end)
end)
