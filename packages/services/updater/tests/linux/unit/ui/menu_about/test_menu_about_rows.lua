--- tests/unit/updater/ui/menu_about/test_menu_about_rows.lua

--- ==============================================================================
--- MODULE: About Submenu Update Row Tests
--- DESCRIPTION:
--- The version, channel, check, install and frequency rows of the About submenu
--- for an installed release, a source run and a package, and what each click
--- does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys")
local VersionLabel = require("updater.engine.version_label")
local Schedule = require("updater.engine.schedule")
local LastCheck = require("updater.engine.last_check")
local World = require("tests.unit.updater.ui.menu_about.menu_about_world")

local function identity_t(key) return key end
local VERSION = VersionLabel.format("release", "1.0.0", "abc", identity_t)
local UPDATE_NOW = "menu.about.update_now"

helpers.describe("about version and channel rows", function()
	helpers.it("names the build, then the pending release it found", function()
		World.with(function(world)
			local rows = world.rows()
			helpers.assert_eq(rows[1].label, VERSION)
			helpers.assert_eq(rows[2], "sep")
			helpers.assert_eq(world.templates, { "about_version_separator" })
			world.release = { tag = "v2" }
			helpers.assert_eq(world.rows()[1].label, VersionLabel.with_pending(VERSION, "v2", identity_t))
			world.release = "v2"
			helpers.assert_eq(world.rows()[1].label, VERSION)
			world.updater.get_cached_release = nil
			helpers.assert_eq(world.rows()[1].label, VERSION)
		end)
	end)

	helpers.it("opens the release notes from the version row", function()
		World.with(function(world)
			local shown = {}
			world.ctx.webview = { show = function(app) shown[#shown + 1] = app end }
			world.rows()[1].action()
			helpers.assert_eq(shown, { "changelog" })
			for _, webview in ipairs({ "none", { show = "open" } }) do
				world.ctx.webview = webview
				world.rows()[1].action()
			end
			world.ctx.webview = nil
			world.rows()[1].action()
			helpers.assert_eq(#shown, 1)
			helpers.assert_eq(world.logs[1].level, "error")
			helpers.assert_eq(world.logs[1].text, "No webview manager — the release notes cannot open.")
			helpers.assert_eq(world.logs[1].tag, "updater.ui.menu_about")
		end)
	end)

	helpers.it("shows nothing without its separator fragment, only the version without an updater", function()
		World.with(function(world)
			world.separator = nil
			helpers.assert_eq(world.rows(), {})
		end)
		World.with(function(world)
			world.ctx.updater = nil
			local rows = world.rows()
			helpers.assert_eq(#rows, 2)
			helpers.assert_eq(rows[1].label, VERSION)
			helpers.assert_eq(world.logs[1].text, "No updater module — the About menu shows no channel or check row.")
		end)
	end)

	helpers.it("subscribes through the updater, redraws and tells the Versions page", function()
		World.with(function(world)
			local rows = world.rows()
			local picker = world.choices.about_update_channel_menu
			helpers.assert_eq(rows[3], picker)
			helpers.assert_eq(picker.command, Keys.COMMAND.UPDATE_CHANNEL)
			helpers.assert_eq(picker.getters[Keys.KEY.UPDATER_CHANNEL](), "dev")
			helpers.assert_eq(picker.getters.installed_build(), true)
			helpers.assert_eq(picker.handlers.update_channel("main"), true)
			helpers.assert_eq(world.sets, { "main" })
			helpers.assert_eq(world.redrawn, 1)
			helpers.assert_eq(world.pushed_channels, { "main" })
			world.ctx.on_menu_changed = nil
			helpers.assert_eq(picker.handlers.update_channel("dev"), true)
			world.source_run = true
			helpers.assert_eq(picker.getters.installed_build(), false)
		end)
	end)
end)

helpers.describe("about version and channel rows, part 2", function()
	helpers.it("changes nothing when the updater refuses the channel", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end,
			function() error("disk") end }) do
			World.with(function(world)
				world.on_set = refusal
				world.rows()
				helpers.assert_eq(world.choices.about_update_channel_menu.handlers.update_channel("main"), false)
				helpers.assert_eq(world.redrawn, nil)
				helpers.assert_eq(#world.pushed_channels, 0)
			end)
		end
	end)

	helpers.it("keeps the subscription when the Versions page cannot load", function()
		World.with(function(world)
			world.rows()
			local name = "updater.ui.changelog.bridge"
			local preload = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("broken page", 0) end
			local ok, committed = pcall(world.choices.about_update_channel_menu.handlers.update_channel, "main")
			package.preload[name] = preload
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq(committed, true)
			helpers.assert_eq(world.logs[#world.logs].level, "error")
			helpers.assert_true(world.logs[#world.logs].text:find("The Versions page bridge is unavailable: ", 1, true)
				~= nil and world.logs[#world.logs].text:find("broken page", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("about frequency rows", function()
	helpers.it("stores the interval, restarts the checks and redraws", function()
		World.with(function(world)
			world.rows()
			local frequency = world.choices.about_update_frequency_menu
			helpers.assert_eq(frequency.command, Keys.COMMAND.UPDATE_CHECK_INTERVAL)
			helpers.assert_eq(frequency.getters[Keys.KEY.UPDATER_CHECK_INTERVAL_SECONDS](),
				Schedule.snap_interval(3600, world.timing))
			helpers.assert_eq(frequency.getters.installed_build(), true)
			helpers.assert_eq(frequency.handlers.update_check_interval(86400), true)
			helpers.assert_eq(world.intervals, { 86400 })
			helpers.assert_eq(world.starts, 1)
			helpers.assert_eq(world.redrawn, 1)
			world.ctx.on_menu_changed = nil
			helpers.assert_eq(frequency.handlers.update_check_interval(0), true)
			world.source_run = true
			helpers.assert_eq(frequency.getters.installed_build(), false)
		end)
	end)

	helpers.it("reports a refused store or restart", function()
		for _, case in ipairs({ { "store_answer", false, 0 }, { "store_answer", "yes", 0 },
			{ "start_answer", false, 1 }, { "start_answer", "yes", 1 } }) do
			World.with(function(world)
				world[case[1]] = case[2]
				world.rows()
				local frequency = world.choices.about_update_frequency_menu
				helpers.assert_eq(frequency.handlers.update_check_interval(86400), false)
				helpers.assert_eq(world.starts, case[3])
				helpers.assert_eq(world.redrawn, nil)
			end)
		end
	end)

	helpers.it("offers the New versions choice over the same interval", function()
		World.with(function(world)
			world.rows()
			local mode = world.choices.about_update_mode_menu
			helpers.assert_eq(mode.command, Keys.COMMAND.UPDATE_MODE)
			helpers.assert_eq(mode.getters[Keys.KEY.UPDATER_CHECK_INTERVAL_SECONDS](),
				Schedule.mode_choice(3600, world.timing))
			helpers.assert_eq(mode.getters.installed_build(), true)
			local off = Schedule.mode_choice(0, world.timing)
			helpers.assert_eq(mode.handlers.update_mode(off), true)
			helpers.assert_eq(world.intervals, { Schedule.interval_for_mode(off, 3600) })
			world.source_run = true
			helpers.assert_eq(mode.getters.installed_build(), false)
		end)
	end)
end)

helpers.describe("about check row", function()
	local function check_row(world) return World.row(world.rows(), "Check label") end

	helpers.it("opens the update window with the menu's hooks", function()
		World.with(function(world)
			world.ctx.on_update_finished, world.ctx.on_open_today_log = function() end, function() end
			local row = check_row(world)
			helpers.assert_eq(row.disabled, false)
			row.action()
			helpers.assert_eq(world.opened.updater, world.updater)
			helpers.assert_eq(world.opened.on_menu_changed, world.ctx.on_menu_changed)
			helpers.assert_eq(world.opened.on_update_finished, world.ctx.on_update_finished)
			helpers.assert_eq(world.opened.on_open_today_log, world.ctx.on_open_today_log)
			helpers.assert_nil(world.checked)
		end)
	end)

	helpers.it("is grayed while the updater is busy", function()
		for state, disabled in pairs({ checking = true, downloading = true, installing = true,
			available = false, idle = false }) do
			World.with(function(world)
				world.state = state
				helpers.assert_eq(check_row(world).disabled, disabled, state)
			end)
		end
	end)

	helpers.it("checks and notifies the answer when no window opens", function()
		World.with(function(world)
			world.open_answer = false
			local notified = {}
			world.ctx.on_update_checked = function(result) notified[#notified + 1] = result end
			check_row(world).action()
			helpers.assert_nil(world.checked.channel)
			helpers.assert_eq(world.logs[1].level, "warn")
			helpers.assert_eq(world.logs[1].text,
				"The update-check window could not open; the answer is notified instead.")
			local result = { state = "available" }
			world.checked.callback(false, nil, nil, result)
			helpers.assert_eq(notified, { result })
			helpers.assert_eq(world.redrawn, 1)
			helpers.assert_eq(world.logs[2].level, "info")
			helpers.assert_eq(world.logs[2].text, "Update check answered: available (current: 1.0.0).")
			world.ctx.on_update_checked, world.ctx.on_menu_changed = nil, nil
			world.checked.callback(false, nil, "offline", "text")
			helpers.assert_eq(world.logs[3].text, "Update check failed: offline.")
			helpers.assert_eq(world.logs[4].text, "Update check answered: false (current: 1.0.0).")
		end)
	end)
end)

helpers.describe("about pending restart and install rows", function()
	helpers.it("offers the restart of an installed release and follows it", function()
		World.with(function(world)
			world.pending = { tag = "v3" }
			local rows = world.rows()
			local row = World.row(rows, "menu.about.restart_to_finish_install")
			helpers.assert_eq(row.label, "menu.about.restart_to_finish_install|{tag}=v3")
			helpers.assert_nil(World.row(rows, "Check label"))
			helpers.assert_eq(world.observer, world.ctx.on_menu_changed)
			row.action()
			helpers.assert_eq(world.completions, 1)
			helpers.assert_eq(world.logs[1].text, "User asked to restart on installed release v3.")
		end)
		World.with(function(world)
			world.ctx.on_menu_changed, world.observer = nil, "untouched"
			world.rows()
			helpers.assert_eq(world.observer, "untouched")
		end)
	end)

	helpers.it("offers the found release under its tag with this menu's consent", function()
		World.with(function(world)
			world.state, world.release = "available", { tag = "v2" }
			local row = World.row(world.rows(), UPDATE_NOW)
			helpers.assert_eq(row.label, UPDATE_NOW .. "|{tag}=v2")
			helpers.assert_nil(row.disabled)
			row.action()
			helpers.assert_eq(world.offered, { world.updater, world.release, world.ctx })
			world.state = "idle"
			helpers.assert_nil(World.row(world.rows(), UPDATE_NOW))
			world.state, world.release = "available", nil
			helpers.assert_nil(World.row(world.rows(), UPDATE_NOW))
		end)
	end)

	helpers.it("grays a release found only in the public feed", function()
		World.with(function(world)
			world.state, world.release = "available", { tag = "v2", check_only = true }
			local row = World.row(world.rows(), UPDATE_NOW)
			helpers.assert_eq(row, { label = UPDATE_NOW .. "|{tag}=v2", disabled = true,
				disabled_reason_key = "update_check.check_only" })
		end)
	end)

	helpers.it("grays the install and the frequency of a package, with its reason", function()
		World.with(function(world)
			world.state, world.release = "available", { tag = "v2" }
			world.updater.installation_kind = function() return "flatpak" end
			local rows = world.rows()
			local reason = require("updater.engine.install_origin").update_blocked_key("flatpak")
			helpers.assert_eq(World.row(rows, UPDATE_NOW), { label = UPDATE_NOW .. "|{tag}=v2", disabled = true,
				disabled_reason_key = reason })
			for _, name in ipairs({ "about_update_mode_menu", "about_update_frequency_menu" }) do
				local row = world.choices[name]
				helpers.assert_nil(row.items)
				helpers.assert_eq(row.disabled, true)
				helpers.assert_eq(row.disabled_reason_key, reason)
			end
		end)
	end)

	helpers.it("keeps the frequency of an AppImage that cannot replace itself", function()
		World.with(function(world)
			local AppImage = package.loaded["updater.engine.appimage_update"] or require("updater.engine.appimage_update")
			local refusal = next(AppImage.REFUSAL_KEYS)
			world.state, world.release = "available", { tag = "v2" }
			world.updater.installation_kind = function() return "appimage" end
			world.updater.installation_refusal = function() return refusal end
			helpers.assert_eq(World.row(world.rows(), UPDATE_NOW).disabled_reason_key, AppImage.REFUSAL_KEYS[refusal])
			helpers.assert_nil(world.choices.about_update_frequency_menu.disabled)
			helpers.assert_eq(world.choices.about_update_frequency_menu.items, { "item" })
		end)
	end)
end)

helpers.describe("about pending restart and install rows, part 2", function()
	helpers.it("ends with the two frequency rows and the last check", function()
		World.with(function(world)
			world.texts["menu.about.last_check"] = "Checked {date}"
			world.texts["menu.about.date_time"] = "{year}-{month}-{day} {hour}:{minute}"
			world.record = { last_check_at = 1000000, last_success_at = 1000000 }
			local rows = world.rows()
			helpers.assert_eq(rows[#rows - 2], world.choices.about_update_mode_menu)
			helpers.assert_eq(rows[#rows - 1], world.choices.about_update_frequency_menu)
			helpers.assert_eq(rows[#rows], { disabled = true,
				label = "Checked " .. os.date("%Y-%m-%d %H:%M", 1000000) })
			world.updater.check_record = nil
			rows = world.rows()
			helpers.assert_eq(rows[#rows].label, LastCheck.format(nil, nil, identity_t))
		end)
	end)

	helpers.it("places the restart, check or install rows before the frequency", function()
		World.with(function(world)
			world.pending = { tag = "v3" }
			helpers.assert_eq(world.rows()[4].label, "menu.about.restart_to_finish_install|{tag}=v3")
			world.pending = nil
			helpers.assert_eq(world.rows()[4].label, "Check label")
			for _, release in ipairs({ { tag = "v2" }, { tag = "v2", check_only = true } }) do
				world.state, world.release = "available", release
				local rows = world.rows()
				helpers.assert_eq(rows[4].label, "Check label")
				helpers.assert_eq(rows[5].label, UPDATE_NOW .. "|{tag}=v2")
				helpers.assert_eq(#rows, 8)
			end
			world.updater.installation_kind = function() return "flatpak" end
			world.release = { tag = "v2" }
			helpers.assert_eq(world.rows()[5].label, UPDATE_NOW .. "|{tag}=v2")
		end)
	end)

	helpers.it("draws a source run's check as its grayed manifest command", function()
		World.with(function(world)
			world.source_run, world.pending = true, { tag = "v3" }
			world.state, world.release = "available", { tag = "v2" }
			world.record = { last_check_at = 1000000, last_success_at = 1000000 }
			local rows = world.rows()
			helpers.assert_nil(World.row(rows, "menu.about.restart_to_finish_install"))
			helpers.assert_nil(World.row(rows, "Check label"))
			local command = world.source_command
			helpers.assert_eq(command.name, "about_source_menu")
			helpers.assert_eq(command.command, Keys.COMMAND.ABOUT_SOURCE_CHECK)
			helpers.assert_eq(command.handlers[Keys.COMMAND.ABOUT_SOURCE_CHECK](), false)
			helpers.assert_eq(command.getters.about_source_release_ready(), false)
			helpers.assert_eq(rows[4], world.source_row)
			helpers.assert_eq(World.row(rows, UPDATE_NOW).disabled_reason_key, "menu.about.source_run_reason")
			helpers.assert_eq(world.choices.about_update_frequency_menu.items, { "item" })
			helpers.assert_eq(rows[#rows].label, LastCheck.format(nil, nil, identity_t))
			world.source_row = nil
			helpers.assert_eq(#world.rows(), #rows - 1)
		end)
	end)
end)
