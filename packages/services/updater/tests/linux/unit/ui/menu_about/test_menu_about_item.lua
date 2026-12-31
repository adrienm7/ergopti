--- tests/unit/updater/ui/menu_about/test_menu_about_item.lua

--- ==============================================================================
--- MODULE: About Submenu Item and Command Tests
--- DESCRIPTION:
--- The About item built from its manifest section, its startup, releases and
--- notes commands, and the confirmed Uninstall command with its captions.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys")
local World = require("tests.unit.updater.ui.menu_about.menu_about_world")

local function built(body, setup)
	World.with(function(world)
		local item = world.about.build(world.ctx)
		body(world, item, world.built and world.built.ctx.commands, world.built and world.built.ctx.state_getters)
	end, setup)
end

helpers.describe("about item", function()
	helpers.it("builds the manifest section into one group over a render copy", function()
		built(function(world, item)
			helpers.assert_eq(world.built.name, "about_menu")
			helpers.assert_eq(world.built.label, "About")
			helpers.assert_eq(world.built.extra, {})
			helpers.assert_true(world.built.ctx ~= world.ctx)
			helpers.assert_eq(world.built.ctx.updater, world.updater)
			helpers.assert_nil(world.ctx.commands)
			helpers.assert_eq(item, { level = "top_level", id = "about", rows = { "row" },
				getters = world.built.ctx.state_getters })
			helpers.assert_eq(world.reads[1].platform, "linux")
			helpers.assert_eq(world.reads[1].id, "about")
			helpers.assert_eq(world.reads[1].renderer, world.renderer)
			helpers.assert_eq(world.dense_asked, { { "row" }, true })
			local rows = world.built.providers.about_updates()
			helpers.assert_true(rows[1].label ~= nil)
		end)
	end)

	helpers.it("builds nothing without its source or with a sparse result", function()
		built(function(world, item)
			helpers.assert_nil(item)
			helpers.assert_nil(world.built)
		end, function(world) world.sources = { {} } end)
		built(function(_, item) helpers.assert_nil(item) end, function(world) world.dense = false end)
		built(function(_, item) helpers.assert_nil(item) end, function(world) world.unchanged = false end)
	end)

	helpers.it("builds nothing when the source changed while it rendered", function()
		for index = 1, 4 do
			built(function(_, item) helpers.assert_nil(item, "part " .. index) end, function(world)
				local first = world.sources[1]
				local second = { first[1], first[2], first[3], first[4], first[5] }
				second[index] = {}
				world.sources = { first, second }
			end)
		end
	end)

	helpers.it("keeps the menu's getters beside its own", function()
		built(function(world, _, _, getters)
			helpers.assert_eq(getters.mine(), "kept")
			helpers.assert_eq(getters.installed_build(), true)
			world.source_run = true
			helpers.assert_eq(getters.installed_build(), false)
			helpers.assert_nil(world.ctx.state_getters.installed_build)
		end, function(world) world.ctx_getters = true end)
	end)

	helpers.it("reads the login item once per build", function()
		for _, case in ipairs({ { { command_available = true, enabled = true }, true, true },
			{ { command_available = false, enabled = false }, false, false },
			{ { enabled = "yes" }, true, false }, { {}, true, false } }) do
			built(function(world, _, _, getters)
				helpers.assert_eq(world.snapshots, 0)
				helpers.assert_eq(getters.startup_command_available(), case[2])
				helpers.assert_eq(getters.start_at_login_enabled(), case[3])
				helpers.assert_eq(world.snapshots, 1)
			end, function(world) world.startup = case[1] end)
		end
	end)
end)

helpers.describe("about commands", function()
	helpers.it("toggles start at login and says a refusal", function()
		built(function(world, _, commands)
			commands[Keys.COMMAND.START_AT_LOGIN]()
			helpers.assert_eq(world.toggles, 1)
			helpers.assert_eq(#world.errors_shown, 0)
			helpers.assert_eq(world.redrawn, 1)
			world.toggle_answer = false
			commands[Keys.COMMAND.START_AT_LOGIN]()
			helpers.assert_eq(world.errors_shown, { { "dialog.start_at_login.failed", "menu.global.start_at_login" } })
			helpers.assert_eq(world.redrawn, 2)
		end)
		built(function(_, _, commands) commands[Keys.COMMAND.START_AT_LOGIN]() end,
			function(world) world.no_redraw = true end)
	end)

	helpers.it("opens the release notes and the releases page", function()
		built(function(world, _, commands)
			local shown = {}
			world.ctx.webview = { show = function(app) shown[#shown + 1] = app end }
			commands[Keys.COMMAND.ABOUT_CHANGELOG]()
			helpers.assert_eq(shown, { "changelog" })
			commands[Keys.COMMAND.ABOUT_RELEASES_PAGE]()
			helpers.assert_eq(world.executed, { "/bin/xdg-open 'https://x.invalid/releases' 2>/dev/null &" })
			helpers.assert_eq(world.logs[1].text, "Opening releases page: https://x.invalid/releases")
			world.ctx.updater = nil
			commands[Keys.COMMAND.ABOUT_RELEASES_PAGE]()
			helpers.assert_eq(world.logs[2].level, "error")
			helpers.assert_eq(world.logs[2].text, "No updater module — the releases page URL is unknown.")
			helpers.assert_eq(#world.executed, 1)
		end)
	end)
end)

helpers.describe("about uninstall command", function()
	helpers.it("runs the removal with its captions and dialogs", function()
		built(function(world, _, commands)
			helpers.assert_eq(world.caption_asked, { "about_menu/uninstall" })
			commands.uninstall()
			local options = world.runs[1]
			helpers.assert_eq(options.title, "Uninstall title")
			helpers.assert_eq(options.confirmation, "dialog.uninstall.confirm_with_locations")
			helpers.assert_eq(options.failure, "dialog.uninstall.failed")
			helpers.assert_eq(options.missing_program, "dialog.uninstall.missing_program")
			helpers.assert_eq(options.confirm("T", "Body"), true)
			helpers.assert_eq(world.asked, { "T", "plain:Body", "button.remove", "button.cancel" })
			world.confirm = false
			helpers.assert_eq(options.confirm("T", "Body"), false)
			options.fail("Broken")
			helpers.assert_eq(world.errors_shown, { { "plain:Broken", "menu.global.uninstall" } })
			local quits = 0
			world.ctx.on_quit = function() quits = quits + 1 end
			options.quit()
			helpers.assert_eq(quits, 1)
			world.ctx.on_quit = nil
			options.quit()
			helpers.assert_eq(world.logs[#world.logs].level, "error")
			helpers.assert_eq(world.logs[#world.logs].text, "Uninstall: ctx.on_quit is absent — the daemon cannot quit.")
		end)
	end)

	helpers.it("removes nothing once its caption owners changed", function()
		local changes = {
			function(world) world.renderer.command_caption_receiver = function() end end,
			function(world) setmetatable(world.renderer, {}) end,
			function() package.loaded["menu.engine.manifest_menu"] = {} end,
			function() package.loaded["core.i18n.engine.i18n"] = { get = function() end } end,
			function() package.loaded["core.i18n.engine.i18n"].get = function() end end,
			function() setmetatable(package.loaded["core.i18n.engine.i18n"], {}) end,
			function(world) world.caption_current = function() return false end end,
			function(world) world.on_receive = function() return nil end end,
		}
		for index, change in ipairs(changes) do
			built(function(world, _, commands)
				change(world)
				helpers.assert_eq(commands.uninstall(), false, "change " .. index)
				helpers.assert_eq(#world.runs, 0, "change " .. index)
			end)
		end
	end)

	helpers.it("stops at the step during which the caption went stale", function()
		local keys = { "dialog.uninstall.confirm_with_locations", "dialog.uninstall.failed",
			"dialog.uninstall.missing_program" }
		for index, key in ipairs(keys) do
			built(function(world, _, commands)
				local translated = {}
				world.on_translate = function(asked)
					translated[#translated + 1] = asked
					if asked == key then world.caption_current = function() return false end end
				end
				helpers.assert_eq(commands.uninstall(), false, key)
				helpers.assert_eq(#translated, index, key)
				helpers.assert_eq(#world.runs, 0)
			end)
		end
		built(function(world, _, commands)
			world.on_receive = function()
				world.caption_current = function() return false end
				return "title"
			end
			local asked = 0
			world.on_translate = function() asked = asked + 1 end
			helpers.assert_eq(commands.uninstall(), false)
			helpers.assert_eq(asked, 0)
		end)
	end)
end)

helpers.describe("about uninstall command, part 2", function()
	helpers.it("has no removal without the caption facade", function()
		World.with(function(world)
			world.about.build(world.ctx)
			helpers.assert_eq(world.built.ctx.commands.uninstall(), false)
			helpers.assert_eq(#world.runs, 0)
		end, function(world) world.renderer.command_caption_receiver = nil end)
	end)
end)

helpers.describe("about item guards", function()
	helpers.it("reads no renderer when the manifest menu is not a module", function()
		World.with(function(world)
			helpers.assert_nil(world.about.build(world.ctx))
			helpers.assert_nil(world.reads[1].renderer)
		end, function(world)
			package.loaded["menu.engine.manifest_menu"] = "broken"
			world.sources = { {} }
		end)
	end)

	helpers.it("rechecks the source for the same platform", function()
		built(function(world)
			helpers.assert_eq(world.reads[2].platform, "linux")
			helpers.assert_eq(world.reads[2].id, "about")
		end)
	end)

	helpers.it("asks no title from a stale or partial caption receiver", function()
		local function noop() return true end
		for index, pair in ipairs({ { "title", noop }, { noop, "current" } }) do
			World.with(function(world)
				world.about.build(world.ctx)
				helpers.assert_eq(world.built.ctx.commands.uninstall(), false, "pair " .. index)
			end, function(world)
				world.renderer.command_caption_receiver = function() return pair[1], pair[2] end
			end)
		end
		built(function(world, _, commands)
			local asked = 0
			world.on_receive = function() asked = asked + 1; return "title" end
			setmetatable(world.renderer, {})
			helpers.assert_eq(commands.uninstall(), false)
			helpers.assert_eq(asked, 0)
		end)
		World.with(function(world)
			world.about.build(world.ctx)
			helpers.assert_eq(world.built.ctx.commands.uninstall(), false)
		end, function(world)
			world.renderer.command_caption_receiver = function() return nil, function() return false end end
		end)
	end)
end)
