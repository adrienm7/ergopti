--- tests/unit/updater/ui/menu_about/test_about_update_rows.lua

--- ==============================================================================
--- MODULE: About Submenu Update Rows (macOS)
--- DESCRIPTION:
--- The version, check, channel, mode, frequency and last-check rows: what each
--- shows for a packaged and a source build and what each click does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")
local Fixture = require("tests.unit.updater.ui.menu_about.menu_about_fixture")

local with_menu = Fixture.with_menu

local CHECK = "about.source_check"

--- The check row's command id.
local function check_command(world)
	local COMMAND = world.choice_keys()
	CHECK = COMMAND.ABOUT_SOURCE_CHECK
	return CHECK
end

helpers.describe("about submenu: the rows of a packaged build", function()
	helpers.it("draws version, separator, channel, check, mode, frequency and last check in order", function()
		with_menu(function(world)
			local menu = world.build()
			local rows = menu.submenu
			helpers.assert_eq(menu.label, "menu.about.title")
			helpers.assert_eq(#rows, 8)
			helpers.assert_eq(rows[1].label, "release 1.2.3 abc")
			helpers.assert_eq({ rows[2].separator, rows[3].separator }, { 1, 2 })
			helpers.assert_eq(world.template, "about_version_separator")
			helpers.assert_eq(rows[4].choice, "about_update_channel_menu")
			helpers.assert_eq(rows[5].command, check_command(world))
			helpers.assert_eq(rows[5].menu, "about_source_menu")
			helpers.assert_nil(rows[5].label, "no release found: the manifest's own title")
			helpers.assert_eq(rows[6].choice, "about_update_mode_menu")
			helpers.assert_eq(rows[7].choice, "about_update_frequency_menu")
			helpers.assert_eq(rows[8].label, "last record " .. os.date("*t", 0).year)
			helpers.assert_eq(rows[8].disabled, true)
			helpers.assert_eq(rows[5].getters.about_source_release_ready(), true)
			helpers.assert_eq({ world.built.menu, world.built.title, world.built.a, world.built.b },
				{ "about_menu", "About" })
		end)
	end)

	helpers.it("names the found release on the version and check rows", function()
		with_menu(function(world)
			world.strings["menu.about.update_now"] = "Update to {tag} now"
			world.latest = { tag = "v2.0.0", channel = "dev" }
			world.build()
			helpers.assert_eq(world.menu.submenu[1].label, "release 1.2.3 abc > v2.0.0")
			helpers.assert_eq(world.command(check_command(world)).label, "Update to v2.0.0 now")
		end)
	end)

	helpers.it("fills a placeholder that opens the translation", function()
		with_menu(function(world)
			world.strings["menu.about.update_now"] = "{tag}: update"
			world.latest = { tag = "v2", channel = "dev" }
			world.build()
			helpers.assert_eq(world.command(check_command(world)).label, "v2: update")
		end)
	end)

	helpers.it("appends the tag to a translation without its placeholder", function()
		with_menu(function(world)
			world.strings["menu.about.update_now"] = "Update:"
			world.latest = { tag = "v2%1", channel = "dev" }
			world.build()
			helpers.assert_eq(world.command(check_command(world)).label, "Update: v2%1")
		end)
	end)

	for label, latest in pairs({ no_tag = { channel = "dev" }, empty_tag = { tag = "", channel = "dev" },
		number_tag = { tag = 7, channel = "dev" }, no_channel = { tag = "v2" },
		empty_channel = { tag = "v2", channel = "" }, number_channel = { tag = "v2", channel = 7 },
		not_a_table = "v2" }) do
		helpers.it("offers no install for an incomplete release (" .. label .. ")", function()
			with_menu(function(world)
				world.latest = latest
				world.build()
				helpers.assert_nil(world.command(check_command(world)).label)
			end)
		end)
	end
end)

helpers.describe("about submenu: missing owners and rows", function()
	helpers.it("logs a missing channel owner and leaves the picker out", function()
		with_menu(function(world, lines)
			world.build(world.context({ channel_owner = false }))
			helpers.assert_nil(world.choices.about_update_channel_menu)
			helpers.assert_eq(Log.texts(lines, "error"),
				{ "No update channel owner in the menu context — the channel rows are left out." })
			helpers.assert_eq(lines[1].tag, "menu_about")
		end)
	end)

	helpers.it("builds without a context", function()
		with_menu(function(world)
			world.build(false)
			helpers.assert_eq(world.menu.submenu[1].label, "release 1.2.3 abc")
		end)
	end)

	helpers.it("leaves the frequency rows out without an automatic-check owner", function()
		with_menu(function(world, lines)
			world.build(world.context({ update_checks = "owner" }))
			helpers.assert_nil(world.choices.about_update_mode_menu)
			helpers.assert_nil(world.choices.about_update_frequency_menu)
			helpers.assert_eq(Log.texts(lines, "error"),
				{ "No automatic update-check owner in the menu context — the frequency rows are left out." })
			helpers.assert_eq(world.menu.submenu[#world.menu.submenu].label:sub(1, 8), "last nil")
		end)
	end)

	helpers.it("shows no record for an owner that keeps none", function()
		with_menu(function(world)
			world.checks.check_record = nil
			world.build()
			helpers.assert_nil(world.check_record_seen)
		end)
	end)

	helpers.it("draws no menu without the version separator, and none of a refused row", function()
		with_menu(function(world)
			world.no_template = true
			helpers.assert_nil(world.build())
			world.no_template, world.no_command_row = false, true
			helpers.assert_eq(#world.build().submenu, 7)
		end)
	end)
end)

helpers.describe("about submenu: the channel and interval pickers", function()
	helpers.it("subscribes through the owner and reports whether it committed", function()
		with_menu(function(world, lines)
			local answers = { true, false, "raise", 1 }
			local asked = {}
			world.owner.set = function(id)
				asked[#asked + 1] = id
				local answer = table.remove(answers, 1)
				if answer == "raise" then error("no save") end
				return answer
			end
			world.build()
			local COMMAND, KEY = world.choice_keys()
			local row = world.choices.about_update_channel_menu
			helpers.assert_eq(row.key, COMMAND.UPDATE_CHANNEL)
			local set = row.actions.update_channel
			helpers.assert_eq({ set("main"), set("dev"), set("main"), set("main") }, { true, false, false, false })
			helpers.assert_eq(asked[1], "main")
			helpers.assert_eq(row.getters[KEY.UPDATER_CHANNEL](), "dev")
			helpers.assert_eq(row.getters.installed_build(), true)
			helpers.assert_eq(Log.texts(lines, "info")[1], "User chose the update channel 'main'.")
		end)
	end)

	helpers.it("persists the chosen mode through the owner's interval", function()
		with_menu(function(world, lines)
			world.build()
			local COMMAND, KEY = world.choice_keys()
			local row = world.choices.about_update_mode_menu
			helpers.assert_eq(row.key, COMMAND.UPDATE_MODE)
			helpers.assert_eq(row.actions.update_mode(0), true)
			helpers.assert_eq(world.interval_set, 0)
			local Schedule = require("updater.engine.schedule")
			helpers.assert_eq(row.actions.update_mode(86400), true)
			helpers.assert_eq(world.interval_set, Schedule.interval_for_mode(86400, 86400))
			helpers.assert_eq(row.getters[KEY.UPDATER_CHECK_INTERVAL_SECONDS](),
				Schedule.mode_choice(86400, world.timing))
			helpers.assert_eq(row.getters.installed_build(), true)
			helpers.assert_eq(Log.texts(lines, "info"),
				{ "User chose no update check.", "User chose a notice of new versions." })
			world.checks.set_interval = function() return 1 end
			helpers.assert_eq(row.actions.update_mode(0), false)
		end)
	end)
end)

helpers.describe("about submenu: the frequency and source rows", function()
	helpers.it("persists the chosen frequency through the owner", function()
		with_menu(function(world, lines)
			world.build()
			local COMMAND, KEY = world.choice_keys()
			local row = world.choices.about_update_frequency_menu
			helpers.assert_eq(row.key, COMMAND.UPDATE_CHECK_INTERVAL)
			helpers.assert_eq(row.actions.update_check_interval(1800), true)
			helpers.assert_eq(world.interval_set, 1800)
			helpers.assert_eq(row.getters[KEY.UPDATER_CHECK_INTERVAL_SECONDS](), 86400)
			helpers.assert_eq(row.getters.installed_build(), true)
			helpers.assert_eq(Log.texts(lines, "info"), { "User chose the check interval 1800s." })
			world.checks.set_interval = function() return "yes" end
			helpers.assert_eq(row.actions.update_check_interval(1800), false)
		end)
	end)

	helpers.it("grays the check and interval rows of a source build over the stored interval", function()
		with_menu(function(world)
			world.local_source = true
			local state = { marker = true }
			world.build(world.context({ state = state, update_checks = false }))
			local _, KEY = world.choice_keys()
			local check = world.command(check_command(world))
			helpers.assert_true(world.stored_state == state)
			helpers.assert_eq(check.menu, "about_source_menu")
			helpers.assert_eq(check.action(), false)
			helpers.assert_eq(check.getters.about_source_release_ready(), false)
			for _, id in ipairs({ "about_update_mode_menu", "about_update_frequency_menu" }) do
				local row = world.choices[id]
				helpers.assert_eq(row.getters.installed_build(), false)
			end
			local mode, frequency = world.choices.about_update_mode_menu, world.choices.about_update_frequency_menu
			helpers.assert_eq(frequency.getters[KEY.UPDATER_CHECK_INTERVAL_SECONDS](), 3600)
			helpers.assert_eq(mode.getters[KEY.UPDATER_CHECK_INTERVAL_SECONDS](),
				require("updater.engine.schedule").mode_choice(3600, world.timing))
			helpers.assert_eq(mode.actions.update_mode(0), false)
			helpers.assert_eq(frequency.actions.update_check_interval(300), false)
			helpers.assert_eq(world.choices.about_update_channel_menu.getters.installed_build(), false)
		end)
	end)

	helpers.it("shows checks switched off on a source build that stores never", function()
		with_menu(function(world)
			world.local_source, world.stored_seconds = true, 0
			world.build(world.context({ update_checks = false }))
			local _, KEY = world.choice_keys()
			helpers.assert_eq(world.choices.about_update_mode_menu.getters[KEY.UPDATER_CHECK_INTERVAL_SECONDS](), 0)
		end)
	end)

	helpers.it("reads an empty state for a source build without one", function()
		for _, state in ipairs({ false, "state" }) do
			with_menu(function(world)
				world.local_source = true
				world.no_command_row = state == false
				world.build(world.context({ state = state or nil }))
				helpers.assert_eq(world.stored_state, {})
				helpers.assert_eq(#world.menu.submenu, state == false and 7 or 8)
			end)
		end
	end)
end)
