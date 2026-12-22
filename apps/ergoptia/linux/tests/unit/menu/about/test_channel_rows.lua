--- tests/unit/menu/about/test_channel_rows.lua

--- ==============================================================================
--- MODULE: The About Submenu Owns The Updater Rows (Linux tray)
--- DESCRIPTION:
--- Linux had its updater as a separate top-level "Updates" submenu with its own
--- 'stable'/'dev' rows, where the other two drivers keep it under About. The
--- About submenu now carries the same block on all three: the version, one row
--- per channel of the shared registry (ticked on the subscribed one) right
--- before the check row, then the check frequency. Built through the real tray
--- builder and renderer, so a row the renderer drops fails here.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The submenu of the top-level row whose title is the translation of `key`.
local function submenu_of(items, key)
	local label = require("core.i18n.engine.i18n").get(key)
	for _, item in ipairs(items) do
		if item.title == label then return item.menu end
	end
	return nil
end

--- An updater double over the real shared channel registry.
local function fake_updater(subscribed)
	local real = require("updater.engine.manager")
	local calls = { set = {}, checks = 0 }
	local up = {
		CHANNELS = real.CHANNELS,
		INTERVAL_PRESETS = real.INTERVAL_PRESETS,
		TIMING = real.TIMING,
		current_version = function() return "0.0.0-dev.140" end,
		repo_info = function() return { owner = "adrienm7", repo = "ergopti" } end,
		get_channel = function() return subscribed end,
		set_channel = function(id)
			calls.set[#calls.set + 1] = id
			subscribed = id
			return true
		end,
		get_check_interval = function() return real.INTERVAL_PRESETS[1].seconds end,
		get_menu_label = function() return require("core.i18n.engine.i18n").get("menu.about.check_for_updates") end,
		get_state = function() return "idle" end,
		get_cached_release = function() return nil end,
		check_for_updates = function() calls.checks = calls.checks + 1 return true end,
		releases_page_url = function() return real.releases_page_url() end,
	}
	return up, calls
end

-- Where the channel submenu sits: after the version row and its separator.
local CHANNEL_AT = 3
local MODE_AT, FREQUENCY_AT = CHANNEL_AT + 2, CHANNEL_AT + 3

-- The build the version row names, fixed so the row does not depend on the
-- checkout the suite runs from. It is an installed build, as the release it
-- names is: the checkout itself is a source run, whose Update row is greyed.
local IDENTITY = { kind = "release", version = "0.0.0-dev.140", commit = "c3005e0b9" }

--- Keeps an installed-build fixture's native owner live through the later click.
--- The real consent bridge is exercised with an explicitly unavailable progress
--- window; these tray fixtures do not claim a native GUI or real download.
local function bind_action_owners(items, source_run)
	local unpack_results = table.unpack or unpack
	local function packed(...) return { n = select("#", ...), ... } end
	for _, item in ipairs(items) do
		if type(item.fn) == "function" then
			local action = item.fn
			item.fn = function(...)
				local Installation = require("core.lifecycle.engine.installation")
				local original_owner = Installation.is_source_run
				local original_progress = package.loaded["updater.ui.download_window.bridge"]
				local original_webview = package.loaded["core.ui.ui.webview_manager"]
				local arguments = packed(...)
				Installation.is_source_run = function() return source_run == true end
				package.loaded["updater.ui.download_window.bridge"] = { show = function() return nil end }
				local result = packed(pcall(function()
					-- Keep the real consent/window path, with this click's native SDK
					-- explicitly unavailable instead of inheriting an earlier GTK owner.
					helpers.load_module_with_dependency("core.ui.ui.webview_manager", "lgi", false)
					return action(unpack_results(arguments, 1, arguments.n))
				end))
				Installation.is_source_run = original_owner
				package.loaded["updater.ui.download_window.bridge"] = original_progress
				package.loaded["core.ui.ui.webview_manager"] = original_webview
				if not result[1] then error(result[2], 0) end
				return unpack_results(result, 2, result.n)
			end
		end
		if type(item.menu) == "table" then bind_action_owners(item.menu, source_run) end
	end
	return items
end

--- @param source_run boolean|nil True to build the tray of a local version.
local function build(up, changed, source_run)
	local Version = require("updater.engine.version")
	local Installation = require("core.lifecycle.engine.installation")
	local real_identity = Version.identity
	local real_is_source_run = Installation.is_source_run
	Version.identity = function() return IDENTITY end
	Installation.is_source_run = function() return source_run == true end
	local mb = helpers.load_module("menu.ui.builder.builder")
	local ok, items = pcall(mb.build, {
		_version = "0.0.0-dev.140",
		updater = up,
		on_quit = function() end,
		on_menu_changed = function() if changed then changed.count = changed.count + 1 end end,
	})
	Version.identity = real_identity
	Installation.is_source_run = real_is_source_run
	if not ok then error(items, 0) end
	return bind_action_owners(items, source_run)
end

helpers.describe("tray (linux): one tray build reads the login startup once", function()
	-- A field boot logged menu.rebuild over its budget every time (251 to 1211
	-- ms, 24 rows). Each build asked the startup helper twice, one bash and
	-- systemctl run per About getter. One build now pays one run: charged here
	-- at 0.6 of the [budgets] menu_rebuild_ms each, two runs exceed it.
	helpers.it("(menu-rebuild-budget) one build runs the startup helper once, within the rebuild budget", function()
		local budget = require("core.timing.engine.timings").ms("budgets", "menu_rebuild_ms")
		local Shell = require("core.process.adapters.shell_runner")
		local real_exec = Shell.exec_checked
		-- The genuine module, bound to this runner: an earlier suite may leave
		-- another copy, or a double, in package.loaded.
		local previous_startup = package.loaded["onboarding.ui.menu_start_at_login"]
		helpers.load_module("onboarding.ui.menu_start_at_login")
		local runs, charged_ms = 0, 0
		Shell.exec_checked = function(command, ...)
			if type(command) == "string" and command:find("start_at_login.sh", 1, true) then
				runs = runs + 1
				charged_ms = charged_ms + budget * 0.6
				return true, "disabled\n"
			end
			return real_exec(command, ...)
		end
		local ok, err = pcall(build, fake_updater("dev"))
		Shell.exec_checked = real_exec
		package.loaded["onboarding.ui.menu_start_at_login"] = previous_startup
		if not ok then error(err, 0) end
		helpers.assert_eq(runs, 1, "both About getters share one helper answer")
		helpers.assert_true(charged_ms < budget, string.format("the helper alone costs %.0f ms of a %d ms budget",
			charged_ms, budget))
	end)

	-- The Layout submenu's choice rows and six switch rows each read and
	-- decoded config.toml: seven reads of the user's file per rebuild.
	helpers.it("(menu-rebuild-budget) one build reads the layout emulation settings once", function()
		local Preferences = require("layouts.engine.registry.emulation_preferences")
		local real_snapshot = Preferences.snapshot
		local reads = 0
		Preferences.snapshot = function(...) reads = reads + 1; return real_snapshot(...) end
		local ok, err = pcall(build, fake_updater("dev"))
		Preferences.snapshot = real_snapshot
		if not ok then error(err, 0) end
		helpers.assert_eq(reads, 1, "the Layout submenu reads config.toml once per build")
	end)
end)

helpers.describe("tray (linux): the About submenu owns the updater rows", function()

	helpers.it("restores exact click owners after the controlled action raises", function()
		local Installation = require("core.lifecycle.engine.installation")
		local original_owner = Installation.is_source_run
		local original_progress = package.loaded["updater.ui.download_window.bridge"]
		local original_webview = package.loaded["core.ui.ui.webview_manager"]
		local original_lgi = package.loaded["lgi"]
		local original_preload = package.preload["lgi"]
		local rows = bind_action_owners({ { fn = function()
			local Webview = require("core.ui.ui.webview_manager")
			helpers.assert_true(Webview ~= original_webview, "the click must own a fresh actual page manager")
			helpers.assert_eq(Webview._create_gtk_window("update_check", "unused", nil), false,
				"the click must refuse the exact unavailable native acquisition")
			error("Controlled tray action refusal", 0)
		end } }, false)
		local ok, err = pcall(rows[1].fn)
		helpers.assert_eq(ok, false, "the action refusal must reach its caller")
		helpers.assert_eq(err, "Controlled tray action refusal", "preserve the action failure")
		helpers.assert_eq(Installation.is_source_run, original_owner, "restore the exact installation owner")
		helpers.assert_eq(package.loaded["updater.ui.download_window.bridge"], original_progress, "restore the exact progress owner")
		helpers.assert_eq(package.loaded["core.ui.ui.webview_manager"], original_webview, "restore the exact page owner")
		helpers.assert_eq(package.loaded["lgi"], original_lgi, "restore the exact native SDK cache")
		helpers.assert_eq(package.preload["lgi"], original_preload, "restore the exact native SDK loader")
	end)
	helpers.it("has no separate top-level Updates submenu", function()
		local up = fake_updater("dev")
		for _, item in ipairs(build(up)) do
			helpers.assert_true(item.title ~= "🔄 Updates" and item.title ~= "🔄 Mises à jour",
				"the Updates submenu folded into About")
		end
	end)

	helpers.it("one channel submenu, titled with the subscribed channel, right before the check row", function()
		local i18n = require("core.i18n.engine.i18n")
		local template = i18n.get("menu.about.channel_menu")
		helpers.assert_true(template:find("{channel}", 1, true) ~= nil,
			"the title template must carry its placeholder, got '" .. template .. "'")
		local ids = fake_updater("dev").CHANNELS.ids()
		helpers.assert_true(#ids >= 2, "the registry must declare the channels")
		for _, subscribed in ipairs(ids) do
			local up = fake_updater(subscribed)
			local rows = submenu_of(build(up), "menu.about.title")
			helpers.assert_true(rows ~= nil, "the About submenu must be drawn")
			helpers.assert_true(rows[1].title:find("0.0.0-dev.140", 1, true) ~= nil
				and rows[1].title:find("c3005e0b9", 1, true) ~= nil, "the version row comes first")
			helpers.assert_eq(rows[2].title, "-", "a separator follows the version")
			local picker = rows[CHANNEL_AT]
			helpers.assert_eq(picker.title,
				(template:gsub("{channel}", i18n.get(up.CHANNELS.channel(subscribed).label_key))),
				"the title names the subscribed channel " .. subscribed)
			helpers.assert_eq(#picker.menu, #ids, "one row per registry channel")
			local ticked = 0
			for index, id in ipairs(ids) do
				helpers.assert_eq(picker.menu[index].title, i18n.get(up.CHANNELS.channel(id).menu_label_key),
					"channel row " .. index .. " reads its registry label, in registry order")
				if picker.menu[index].checked == true then
					ticked = ticked + 1
					helpers.assert_eq(id, subscribed, "only the subscribed channel is ticked")
				end
			end
			helpers.assert_eq(ticked, 1, "exactly one channel is ticked")
			helpers.assert_eq(rows[CHANNEL_AT + 1].title, i18n.get("menu.about.check_for_updates"),
				"the check row comes right after the channel submenu")
			helpers.assert_eq(#rows[MODE_AT].menu, 2, "the two update modes follow the check row")
			helpers.assert_true(type(rows[FREQUENCY_AT].menu) == "table" and #rows[FREQUENCY_AT].menu > 0,
				"the check-frequency picker follows the update mode")
		end
	end)

	helpers.it("a local version greys the channel submenu with its reason", function()
		local i18n = require("core.i18n.engine.i18n")
		local rows = submenu_of(build(fake_updater("dev"), nil, true), "menu.about.title")
		helpers.assert_true(rows ~= nil, "the About submenu must be drawn")
		local picker = rows[CHANNEL_AT]
		local reason = i18n.get("menu.about.source_run_reason")
		local head = reason:match("^(.-)%s*[:：]") or reason
		helpers.assert_true(picker.title:find(" — " .. head, 1, true) ~= nil,
			"the channel row says why it is greyed: " .. tostring(picker.title))
		helpers.assert_eq(picker.disabled, true, "the channel row is greyed")
		helpers.assert_nil(picker.menu, "a local version installs nothing, so no channel can be chosen")
	end)

	helpers.it("no channel is a flat row of the About submenu any more", function()
		local up = fake_updater("dev")
		local rows = submenu_of(build(up), "menu.about.title")
		local i18n = require("core.i18n.engine.i18n")
		for _, row in ipairs(rows) do
			for _, id in ipairs(up.CHANNELS.ids()) do
				helpers.assert_true(row.title ~= i18n.get(up.CHANNELS.channel(id).menu_label_key),
					"the channel " .. id .. " must be listed inside the channel submenu only")
			end
		end
	end)

	helpers.it("a channel row subscribes to its own channel, redraws the tray and retitles it", function()
		local up, calls = fake_updater("dev")
		local changed = { count = 0 }
		local ids = up.CHANNELS.ids()
		for index = 1, #ids do
			submenu_of(build(up, changed), "menu.about.title")[CHANNEL_AT].menu[index].fn()
		end
		helpers.assert_eq(calls.set, ids, "each row must subscribe to its own channel, in registry order")
		helpers.assert_eq(changed.count, #ids, "the tray is redrawn so the tick follows the channel")
		local i18n = require("core.i18n.engine.i18n")
		local rows = submenu_of(build(up), "menu.about.title")
		helpers.assert_eq(rows[CHANNEL_AT].title, (i18n.get("menu.about.channel_menu"):gsub("{channel}",
			i18n.get(up.CHANNELS.channel(ids[#ids]).label_key))),
			"the redrawn title names the channel chosen last")
	end)

	helpers.it("keeps checking separate from consent to the displayed release", function()
		local up, calls = fake_updater("dev")
		local release = { tag = "v9.9.9", download_url = "https://example.invalid/displayed.tar.gz" }
		local downloads = {}
		up.get_state = function() return "available" end
		up.get_cached_release = function() return release end
		up.download_update = function(url) downloads[#downloads + 1] = url return true end
		local rows = submenu_of(build(up), "menu.about.title")
		local check_index = CHANNEL_AT + 1
		rows[check_index].fn()
		helpers.assert_eq(calls.checks, 1, "checking must still check after a release was found")
		helpers.assert_eq(#downloads, 0, "checking never authorizes a download")
		helpers.assert_true(rows[check_index + 1].title:find(release.tag, 1, true) ~= nil,
			"the separate install row must name the release it offers")
		rows[check_index + 1].fn()
		helpers.assert_eq(downloads, { release.download_url },
			"consent must retain the displayed URL so the manager can reject stale offers")
	end)

	-- A Versions install whose daemon restart was refused had no completing
	-- action in the tray (MUR-001).
	helpers.it("a release waiting for its restart turns the check row into its completion (release-restart-pending)", function()
		local up, calls = fake_updater("dev")
		local previous = package.loaded["updater.ui.changelog.bridge"]
		local completions, observer = 0, nil
		package.loaded["updater.ui.changelog.bridge"] = {
			pending_install = function() return { tag = "v0.0.0-dev.139" } end,
			complete_pending_install = function() completions = completions + 1; return true end,
			set_pending_install_observer = function(fn) observer = fn end,
		}
		local changed = { count = 0 }
		local ok, err = pcall(function()
			local rows = submenu_of(build(up, changed), "menu.about.title")
			local row = rows[CHANNEL_AT + 1]
			local wording = require("core.i18n.engine.i18n").get("menu.about.restart_to_finish_install"):gsub("{tag}.*$", "")
			helpers.assert_true(row.title:find(wording, 1, true) == 1, row.title)
			helpers.assert_true(row.title:find("v0.0.0-dev.139", 1, true) ~= nil, row.title)
			row.fn()
			helpers.assert_eq(completions, 1, "the click asks for the completing restart")
			helpers.assert_eq(calls.checks, 0, "no check runs over a waiting release")
			helpers.assert_eq(type(observer), "function", "the tray redraws when the wait changes")
			observer()
			helpers.assert_eq(changed.count, 1)
		end)
		package.loaded["updater.ui.changelog.bridge"] = previous
		if not ok then error(err, 0) end
	end)

	-- The picker lists the shared presets (defaults.json, never last), and its
	-- parent row names the preset in force in words. A value outside the presets
	-- read as raw seconds ("Check frequency: 600") with no ticked row.
	helpers.it("the frequency picker lists the shared presets with translated labels", function()
		local Json = require("core.text.engine.json")
		local handle = assert(io.open(helpers.driver_root() .. "/../_shared/updater/data/defaults.json", "rb"))
		local presets = Json.decode(handle:read("*a")).timing.check_interval_presets
		handle:close()
		helpers.assert_true(#presets >= 5, "the shared presets must be present")
		local i18n = require("core.i18n.engine.i18n")
		for _, pair in ipairs({ { 86400, "1d" }, { 600, "5m" }, { 0, "never" } }) do
			local up = fake_updater("dev")
			up.get_check_interval = function() return pair[1] end
			local rows = submenu_of(build(up), "menu.about.title")
			local picker = rows[FREQUENCY_AT]
			helpers.assert_eq(picker.title,
				require("core.i18n.engine.label_value").compose(i18n.get, i18n.get("menu.about.frequency_menu"), i18n.get("menu.about.frequency." .. pair[2])),
				"the parent row names the preset in force for " .. pair[1] .. " s")
			helpers.assert_eq(#picker.menu, #presets, "one row per shared preset")
			local ticked = 0
			for index, preset in ipairs(presets) do
				helpers.assert_eq(picker.menu[index].title, i18n.get("menu.about.frequency." .. preset.code),
					"preset row " .. index .. " reads its translated label")
				if picker.menu[index].checked == true then
					ticked = ticked + 1
					helpers.assert_eq(preset.code, pair[2], "the preset in force is the ticked row")
				end
			end
			helpers.assert_eq(ticked, 1, "exactly one preset row is ticked for " .. pair[1] .. " s")
		end
	end)

	-- A local version has no installation to update. Its check row and its
	-- frequency row stay in the menu, greyed with the reason, and run nothing:
	-- left live, they offered a check whose result could not be installed, and
	-- left out (as on Windows and macOS) nobody could tell the feature existed.
	helpers.it("(update-rows-greyed-on-local-2026-10-01) a local version draws the update rows greyed with their reason", function()
		local i18n = require("core.i18n.engine.i18n")
		local up, calls = fake_updater("dev")
		local rows = submenu_of(build(up, nil, true), "menu.about.title")
		local reason = i18n.get("menu.about.source_run_reason")
		local head = reason:match("^(.-)%s*[:：]") or reason
		local first = up.INTERVAL_PRESETS[1].code
		local expected = {
			i18n.get("menu.about.check_for_updates"),
			require("core.i18n.engine.label_value").compose(i18n.get, i18n.get("menu.about.frequency_menu"), i18n.get("menu.about.frequency." .. first)),
		}
		local found = {}
		for index, row in ipairs(rows) do
			for at, label in ipairs(expected) do
				if type(row.title) == "string" and row.title:find(label, 1, true) == 1 then found[at] = index end
			end
		end
		helpers.assert_true(found[1] ~= nil and found[2] ~= nil, "both update rows are drawn on a local version")
		helpers.assert_true(found[2] > found[1], "the frequency row follows the check row")
		for at, label in ipairs(expected) do
			local row = rows[found[at]]
			helpers.assert_eq(row.title, label .. " — " .. head, "the row says why it is greyed")
			helpers.assert_eq(row.disabled, true, label .. " is greyed")
			helpers.assert_nil(row.fn, label .. " runs nothing")
			helpers.assert_nil(row.menu, label .. " opens nothing")
		end
		helpers.assert_eq(calls.checks, 0, "a local version checks for nothing")
		for _, row in ipairs(submenu_of(build(fake_updater("dev")), "menu.about.title")) do
			helpers.assert_true(type(row.title) ~= "string" or row.title:find(head, 1, true) == nil,
				"an installed build greys no row for this reason: " .. tostring(row.title))
		end
	end)

	-- A system package is updated by its package manager and the updater refuses
	-- to replace it: the frequency row is greyed with that reason (no background
	-- check runs) and an available release offers no live Update row.
	helpers.it("a system package greys the frequency and update rows with the package reason", function()
		local i18n = require("core.i18n.engine.i18n")
		local up, calls = fake_updater("dev")
		up.installation_kind = function() return "package" end
		up.get_state = function() return "available" end
		local release = { tag = "v9.9.9" }
		up.get_cached_release = function() return release end
		local rows = submenu_of(build(up), "menu.about.title")
		local reason = i18n.get("changelog_window.install_blocked_package")
		local head = reason:match("^(.-)%s*[:：]") or reason
		local frequency = i18n.get("menu.about.frequency_menu")
		local update_now = i18n.get("menu.about.update_now"):gsub("{tag}", "v9.9.9")
		local seen = 0
		for _, row in ipairs(rows) do
			if type(row.title) == "string" and (row.title:find(frequency, 1, true) == 1
				or row.title:find(update_now, 1, true) == 1) then
				seen = seen + 1
				helpers.assert_eq(row.disabled, true, row.title .. " is greyed")
				helpers.assert_true(row.title:find(head, 1, true) ~= nil, "it names the package reason: " .. row.title)
				helpers.assert_nil(row.fn, "and runs nothing")
			end
		end
		helpers.assert_eq(seen, 2, "both the frequency row and the update row are drawn greyed")
		helpers.assert_eq(calls.checks, 0, "no check ran")
	end)

	-- A Flatpak is no system package: its greyed rows name its own updater, and a
	-- standalone install greys nothing (install-origin-*). An AppImage keeps its
	-- frequency, since its checks announce releases (appimage-update-announced).
	helpers.it("a Flatpak greys the frequency row with its own origin's reason, an AppImage keeps it", function()
		local i18n = require("core.i18n.engine.i18n")
		local frequency = i18n.get("menu.about.frequency_menu")
		for kind, key in pairs({ appimage = false,
			flatpak = "changelog_window.install_blocked_flatpak", standalone = false }) do
			local up = fake_updater("dev")
			up.installation_kind = function() return kind end
			local found
			for _, row in ipairs(submenu_of(build(up), "menu.about.title")) do
				if type(row.title) == "string" and row.title:find(frequency, 1, true) == 1 then found = row end
			end
			helpers.assert_type(found, "table", kind .. " draws the frequency row")
			local package_head = i18n.get("changelog_window.install_blocked_package"):match("^(.-)%s*[:：]")
			helpers.assert_nil(found.title:find(package_head, 1, true), kind .. " is no system package: " .. found.title)
			if key then
				helpers.assert_eq(found.disabled, true, kind .. " greys the frequency row")
				local head = i18n.get(key):match("^(.-)%s*[,:：]") or i18n.get(key)
				helpers.assert_true(found.title:find(head, 1, true) ~= nil, kind .. " names its reason: " .. found.title)
			else
				helpers.assert_true(found.disabled ~= true, kind .. " keeps its update frequency")
			end
		end
	end)

	-- A release found through the public feed (the API was blocked) names no asset
	-- and no digest: its Update row is greyed with the check-only reason and the
	-- bridge starts no download for it.
	helpers.it("check-only: a feed-only release greys the update row and starts no download", function()
		local i18n = require("core.i18n.engine.i18n")
		local up = fake_updater("dev")
		up.get_state = function() return "available" end
		local release = { tag = "v9.9.9", notes = "", download_url = "", checksum_url = "", check_only = true }
		up.get_cached_release = function() return release end
		local rows = submenu_of(build(up), "menu.about.title")
		local reason = i18n.get("update_check.check_only")
		local head = reason:match("^(.-)%s*[:：]") or reason
		local update_now = i18n.get("menu.about.update_now"):gsub("{tag}", "v9.9.9")
		local found = nil
		for _, row in ipairs(rows) do
			if type(row.title) == "string" and row.title:find(update_now, 1, true) == 1 then found = row end
		end
		helpers.assert_true(found ~= nil, "the update row is drawn")
		helpers.assert_eq(found.disabled, true)
		helpers.assert_true(found.title:find(head, 1, true) ~= nil, "it names the check-only reason: " .. found.title)
		helpers.assert_nil(found.fn, "and runs nothing")

		local touched = 0
		local manager = {
			get_cached_release = function() return release end,
			get_state = function() return "available" end,
			get_channel = function() return "dev" end,
			download_update = function() touched = touched + 1 return true end,
			install_update_async = function() touched = touched + 1 return true end,
		}
		local Installation = require("core.lifecycle.engine.installation")
		local real_is_source_run = Installation.is_source_run
		Installation.is_source_run = function() return false end
		local ok, started = pcall(function()
			return helpers.load_module("updater.ui.update_check").download_offered(manager, release, {})
		end)
		Installation.is_source_run = real_is_source_run
		helpers.assert_true(ok, tostring(started))
		helpers.assert_eq(started, false)
		helpers.assert_eq(touched, 0, "nothing was downloaded")
	end)

	helpers.it("a system package is offered no download by the update-check bridge", function()
		local Installation = require("core.lifecycle.engine.installation")
		local real_is_source_run = Installation.is_source_run
		Installation.is_source_run = function() return false end
		local release = { tag = "v9.9.9", download_url = "https://release/archive", checksum_url = "https://release/sum" }
		local touched = 0
		local manager = {
			installation_kind = function() return "package" end,
			get_cached_release = function() return release end,
			get_state = function() return "idle" end,
			get_channel = function() return "main" end,
			download_update = function() touched = touched + 1 return true end,
			install_update_async = function() touched = touched + 1 return true end,
		}
		local ok, started = pcall(function()
			return helpers.load_module("updater.ui.update_check").download_offered(manager, release, {})
		end)
		Installation.is_source_run = real_is_source_run
		helpers.assert_true(ok, "the bridge must answer: " .. tostring(started))
		helpers.assert_eq(started, false, "the install would be refused afterwards with an ERROR")
		helpers.assert_eq(touched, 0, "and nothing was downloaded")
	end)

	-- A menu change used to leave an open Versions page offering the channel the
	-- user had just picked.
	helpers.it("a channel row tells an open Versions page", function()
		local up = fake_updater("dev")
		local Bridge = require("updater.ui.changelog.bridge")
		local previous_push = Bridge._push
		local pushed = {}
		Bridge._push = function(payload) pushed[#pushed + 1] = payload; return true end
		local ok, err = pcall(function()
			local rows = submenu_of(build(up), "menu.about.title")
			local ids = up.CHANNELS.ids()
			rows[CHANNEL_AT].menu[1].fn()
			helpers.assert_eq(#pushed, 1, "the page must hear of the change once")
			helpers.assert_eq(pushed[1].action, "channel_changed")
			helpers.assert_eq(pushed[1].channel, ids[1])
		end)
		Bridge._push = previous_push
		if not ok then error(err, 0) end
	end)
end)


--- Independent presentation captured before replacing the native picker.
local function channel_corpus()
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/menus/update_channel_rows.json", "rb"))
	local raw = handle:read("*a")
	handle:close()
	return assert(require("core.text.engine.json").decode(raw))
end

helpers.describe("tray (linux): published About channel choices", function()
	helpers.it("retains the captured two states through the actual About provider", function()
		local corpus = channel_corpus()
		local i18n = require("core.i18n.engine.i18n")
		local prior = i18n.get
		local ok, detail = pcall(function()
			for _, locale in ipairs({ "en", "fr" }) do
				local handle = assert(io.open(helpers.driver_root() .. "/../_shared/core/i18n/data/locales/" .. locale .. ".json", "rb"))
				local labels = assert(require("core.text.engine.json").decode(handle:read("*a")))
				handle:close()
				i18n.get = function(key) return labels[key] or key end
				for index, state in ipairs(corpus.states) do
					local rows = submenu_of(build((fake_updater(state.selected))), "menu.about.title")
					local row = rows[CHANNEL_AT]
					helpers.assert_eq(row.title, corpus.locales[locale].captions[index])
					helpers.assert_eq(#row.menu, 2)
					for at, leaf in ipairs(row.menu) do
						helpers.assert_eq(leaf.title, corpus.locales[locale].leaf_labels[at])
						helpers.assert_eq(leaf.checked, state.checked[at])
					end
				end
			end
		end)
		i18n.get = prior
		if not ok then error(detail, 0) end
	end)

	helpers.it("consumes alternate published order instead of a private registry loop", function()
		local renderer = require("menu.engine.manifest_menu")
		local root = renderer.get_root()
		local previous = root.about_update_channel_menu
		local corpus, choices = channel_corpus(), {}
		for _, value in ipairs(corpus.reordered_values) do
			for _, choice in ipairs(corpus.choices) do
				if choice.value == value then choices[#choices + 1] = choice end
			end
		end
		root.about_update_channel_menu = { {
			type = "choice", id = "update_channel", path = "updater.channel",
			i18n = "menu.about.channel_menu", show_current_choice = true,
			current_choice_placeholder = "{channel}", choices = choices,
		} }
		local ok, detail = pcall(function()
			local up, requests = fake_updater("main")
			local row = submenu_of(build(up), "menu.about.title")[CHANNEL_AT]
			helpers.assert_eq(#row.menu, 2)
			for index, choice in ipairs(choices) do
				helpers.assert_eq(row.menu[index].title, require("core.i18n.engine.i18n").get(choice.i18n))
				row.menu[index].fn()
			end
			helpers.assert_eq(requests.set, corpus.reordered_values)
		end)
		root.about_update_channel_menu = previous
		if not ok then error(detail, 0) end
	end)

	helpers.it("does not redraw or update Versions after refused preference writes", function()
		local previous_bridge = package.loaded["updater.ui.changelog.bridge"]
		local pushed = {}
		package.loaded["updater.ui.changelog.bridge"] = { push_subscribed_channel = function(id) pushed[#pushed + 1] = id end,
			pending_install = function() return nil end, set_pending_install_observer = function() end }
		local ok, detail = pcall(function()
			for _, refusal in ipairs(channel_corpus().refusals) do
				local up, requests = fake_updater("main")
				up.set_channel = function(id)
					requests.set[#requests.set + 1] = id
					if refusal == "throw" then error("refused channel write") end
					if refusal == "false" then return false end
					return nil
				end
				local changed = { count = 0 }
				local row = submenu_of(build(up, changed), "menu.about.title")[CHANNEL_AT]
				local accepted, result = pcall(row.menu[2].fn)
				helpers.assert_eq(accepted, true, "the native owner exception is a refused callback")
				helpers.assert_eq(result, false, "the native receipt must be exact true")
				helpers.assert_eq(requests.set, { "dev" })
				helpers.assert_eq(up.get_channel(), "main")
				helpers.assert_eq(changed.count, 0)
				helpers.assert_eq(#pushed, 0)
			end
		end)
		package.loaded["updater.ui.changelog.bridge"] = previous_bridge
		if not ok then error(detail, 0) end
	end)
end)


--- Reads independent numeric values and snapped caption expectations.
local function frequency_corpus()
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/menus/update_check_frequency.json", "rb"))
	local raw = assert(handle:read("*a"))
	assert(handle:close())
	return assert(require("core.text.engine.json").decode(raw))
end

--- Exercises the actual manager and menu around durable writer and timer ports.
local function with_frequency_owner(refusal, body)
	local names = {"core.events.timer_scheduler", "core.fs.adapters.storage", "updater.engine.manager"}
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local writer = require("core.text.engine.toml_codec.writer")
	local previous_write = writer.batch_write
	local Installation = require("core.lifecycle.engine.installation")
	local previous_source_run = Installation.is_source_run
	Installation.is_source_run = function() return false end
	local obs = {timers = {}, cancels = 0, writes = 0, redraws = {count = 0}, requests = 0}
	local path = os.tmpname()
	local original = "[updater]\ncheck_interval_seconds = 3600\nfuture_interval_option = 42\n"
	local file = assert(io.open(path, "wb"))
	assert(file:write(original)); assert(file:close())
	package.loaded["core.events.timer_scheduler"] = {
		HAS_ASYNC = true,
		after = function(delay, fn)
			local handle = {delay = delay, fn = fn, armed = true}
			obs.timers[#obs.timers + 1] = handle
			return handle
		end,
		cancel = function(handle) obs.cancels = obs.cancels + 1; handle.armed = false; return true end,
	}
	package.loaded["core.fs.adapters.storage"] = require("tests.fakes").storage({initial = {}})
	package.loaded["updater.engine.manager"] = nil
	local up = require("updater.engine.manager")
	up._now = function() return 1700000000 end
	up.current_version = function() return "1.0.0" end
	up.check_for_updates = function() obs.requests = obs.requests + 1; return false end
	local ok, detail = pcall(function()
		up.init({config_path = path, is_paused = function() return false end})
		writer.batch_write = function(...)
			obs.writes = obs.writes + 1
			if refusal == "throw" then error("The cadence writer refused.") end
			if refusal == "false" then return false end
			if refusal == "nil" then return nil end
			return previous_write(...)
		end
		body(up, obs, path, original)
	end)
	up.stop_background_checks()
	writer.batch_write = previous_write
	Installation.is_source_run = previous_source_run
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	os.remove(path)
	if not ok then error(detail, 0) end
end

helpers.describe("shared updater frequency choices (Linux)", function()
	helpers.it("projects independent presets and actual snap values into real menu rows (shared-update-frequency)", function()
		local corpus = frequency_corpus()
		helpers.assert_eq(#corpus.choices, 10)
		for _, expected in ipairs(corpus.snapped_states) do
			local up = fake_updater("dev")
			up.get_check_interval = function() return expected.stored end
			local row = submenu_of(build(up), "menu.about.title")[FREQUENCY_AT]
			local i18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(row.title, require("core.i18n.engine.label_value").compose(i18n.get, i18n.get(corpus.i18n), i18n.get("menu.about.frequency." .. expected.code)))
			helpers.assert_eq(#row.menu, #corpus.choices)
			for index, choice in ipairs(corpus.choices) do
				helpers.assert_eq(row.menu[index].title, i18n.get(choice.i18n))
				helpers.assert_eq(row.menu[index].checked, choice.value == expected.value)
			end
		end
	end)

	helpers.it("the update mode writes the interval the frequency row reads (update-mode)", function()
		local i18n = require("core.i18n.engine.i18n")
		local compose = require("core.i18n.engine.label_value").compose
		with_frequency_owner(nil, function(up, obs, path)
			local function rows() return submenu_of(build(up, obs.redraws), "menu.about.title") end
			local function captions()
				local drawn = rows()
				return { drawn[MODE_AT].title, drawn[FREQUENCY_AT].title }
			end
			local function expected(mode, code)
				return { compose(i18n.get, i18n.get("menu.about.update_mode_menu"), i18n.get("menu.about.update_mode." .. mode)),
					compose(i18n.get, i18n.get("menu.about.frequency_menu"), i18n.get("menu.about.frequency." .. code)) }
			end
			helpers.assert_eq(captions(), expected("notify", "1h"))
			helpers.assert_eq(rows()[MODE_AT].menu[1].fn(), true)
			helpers.assert_eq(up.get_check_interval(), 3600, "a notice already on keeps the chosen frequency")
			helpers.assert_eq(rows()[MODE_AT].menu[2].fn(), true)
			local file = assert(io.open(path, "rb"))
			local bytes = file:read("*a"); file:close()
			helpers.assert_true(bytes:find("check_interval_seconds = 0", 1, true) ~= nil, "off is saved")
			helpers.assert_true(not obs.timers[#obs.timers].armed, "off arms no check")
			helpers.assert_eq(captions(), expected("off", "never"))
			helpers.assert_eq(rows()[MODE_AT].menu[1].fn(), true)
			helpers.assert_eq(captions(), expected("notify", "1d"), "back on, checks start at the default frequency")
			helpers.assert_eq(obs.requests, 0, "choosing a mode checks, downloads and installs nothing by itself")
		end)
	end)

	helpers.it("keeps durable bytes runtime cadence timer and redraw on actual writer refusal (shared-update-frequency)", function()
		for _, refusal in ipairs({"false", "nil", "throw"}) do
			with_frequency_owner(refusal, function(up, obs, path, original)
				local row = submenu_of(build(up, obs.redraws), "menu.about.title")[FREQUENCY_AT]
				local timers, cancels = #obs.timers, obs.cancels
				local current_timer = obs.timers[#obs.timers]
				helpers.assert_true(current_timer ~= nil and current_timer.armed, "the native schedule must be owned before refusal")
				local result = row.menu[1].fn()
				helpers.assert_eq(up.get_check_interval(), 3600)
				local file = assert(io.open(path, "rb"))
				local bytes = assert(file:read("*a")); assert(file:close())
				helpers.assert_eq(bytes, original)
				helpers.assert_eq(obs.writes, 1)
				helpers.assert_true(current_timer.armed, "a refused preference cannot retire the owned timer")
				helpers.assert_eq(obs.cancels, cancels, "a refused write cannot release the current timer")
				helpers.assert_eq(#obs.timers, timers, "a refused write cannot restart the background schedule")
				helpers.assert_eq(obs.redraws.count, 0)
				helpers.assert_eq(result, false)
			end)
		end
	end)

	for _, refusal in ipairs({"false", "nil", "text"}) do
		helpers.it("refuses cadence publication when the owned timer cannot stop: " .. refusal .. " (update-frequency-timer-receipt)", function()
			with_frequency_owner(nil, function(up, obs, path)
				local row = submenu_of(build(up, obs.redraws), "menu.about.title")[FREQUENCY_AT]
				local timer = package.loaded["core.events.timer_scheduler"]
				local previous_cancel = timer.cancel
				local current_timer, timer_count = obs.timers[#obs.timers], #obs.timers
				timer.cancel = function()
					obs.cancels = obs.cancels + 1
					if refusal == "false" then return false end
					if refusal == "text" then return "refused" end
					return nil
				end
				local result = row.menu[1].fn()
				timer.cancel = previous_cancel
				helpers.assert_eq(result, false, "the row must expose the schedule owner's refusal")
				helpers.assert_eq(obs.redraws.count, 0, "a refused restart cannot publish success")
				helpers.assert_eq(obs.cancels, 1, "the schedule owner alone attempts retirement")
				helpers.assert_eq(#obs.timers, timer_count, "retained cleanup refuses a successor")
				helpers.assert_true(current_timer.armed, "the exact previous timer remains retained")
				helpers.assert_eq(up.get_check_interval(), frequency_corpus().choices[1].value,
					"the acknowledged durable preference belongs to its writer")
				local file = assert(io.open(path, "rb"))
				local bytes = assert(file:read("*a")); assert(file:close())
				helpers.assert_true(bytes:find("future_interval_option = 42", 1, true) ~= nil)
				helpers.assert_true(bytes:find("check_interval_seconds = " .. up.get_check_interval(), 1, true) ~= nil)
			end)
		end)
	end

	helpers.it("refuses cadence publication when a replacement timer is not armed (update-frequency-timer-receipt)", function()
		with_frequency_owner(nil, function(up, obs)
			local row = submenu_of(build(up, obs.redraws), "menu.about.title")[FREQUENCY_AT]
			local timer = package.loaded["core.events.timer_scheduler"]
			local previous_after, attempts = timer.after, 0
			local current_timer, timer_count = obs.timers[#obs.timers], #obs.timers
			timer.after = function()
				attempts = attempts + 1
				return {armed = false}
			end
			local result = row.menu[1].fn()
			timer.after = previous_after
			helpers.assert_eq(result, false, "allocation refusal must reach the native row")
			helpers.assert_eq(obs.redraws.count, 0)
			helpers.assert_eq(obs.cancels, 1)
			helpers.assert_eq(attempts, 1)
			helpers.assert_eq(#obs.timers, timer_count)
			helpers.assert_eq(current_timer.armed, false, "the predecessor acknowledged retirement")
			helpers.assert_eq(up.get_check_interval(), frequency_corpus().choices[1].value)
		end)
	end)

	helpers.it("returns acknowledged writes preserves unknown preferences and replays absolute held selections (shared-update-frequency)", function()
		with_frequency_owner(nil, function(up, obs, path)
			local row = submenu_of(build(up, obs.redraws), "menu.about.title")[FREQUENCY_AT]
			local selected = frequency_corpus().choices[1].value
			local held = row.menu[1].fn
			local result = held()
			helpers.assert_eq(up.get_check_interval(), selected)
			helpers.assert_eq(obs.writes, 1)
			helpers.assert_eq(obs.redraws.count, 1)
			local file = assert(io.open(path, "rb"))
			local bytes = assert(file:read("*a")); assert(file:close())
			helpers.assert_true(bytes:find("future_interval_option = 42", 1, true) ~= nil)
			helpers.assert_true(bytes:find("check_interval_seconds = " .. selected, 1, true) ~= nil)
			helpers.assert_eq(result, true)
			helpers.assert_eq(held(), true)
			helpers.assert_eq(obs.writes, 1, "an acknowledged absolute selection does not need another write")
		end)
	end)

	helpers.it("consumes the published labels order and numeric mutation values (shared-update-frequency)", function()
		local renderer = require("menu.engine.manifest_menu")
		local root = renderer.get_root()
		local previous = root.about_update_frequency_menu
		local corpus, choices = frequency_corpus(), {}
		for index = #corpus.choices, 1, -1 do
			local source = corpus.choices[index]
			choices[#choices + 1] = {value = source.value, i18n = source.i18n}
		end
		choices[1].i18n = corpus.alternate_i18n
		root.about_update_frequency_menu = {{type = "choice", id = corpus.id, path = corpus.path,
			i18n = corpus.i18n, show_current_choice = true, current_choice_label_value = corpus.label_value,
			choices = choices}}
		local ok, detail = pcall(function()
			local up, calls = fake_updater("dev"), {}
			up.set_check_interval = function(value) calls[#calls + 1] = value; return true end
			up.stop_background_checks = function() return true end
			up.start_background_checks = function() return true end
			local row = submenu_of(build(up), "menu.about.title")[FREQUENCY_AT]
			helpers.assert_eq(#row.menu, #choices)
			for index, choice in ipairs(choices) do
				helpers.assert_eq(row.menu[index].title, require("core.i18n.engine.i18n").get(choice.i18n))
				row.menu[index].fn()
				helpers.assert_eq(calls[index], choice.value)
			end
		end)
		root.about_update_frequency_menu = previous
		if not ok then error(detail, 0) end
	end)
end)


--- Exercises the real About provider with unrelated tray surfaces isolated.
--- @param alternative boolean True to independently replace the declaration's label and reason.
local function with_source_command(alternative, callback)
	local names = { "menu.ui.builder.builder", "menu.engine.manifest_menu", "core.fs.engine.paths", "core.i18n.engine.i18n",
		"core.ui.engine.window_titles", "shortcuts.engine.actions.parameter_label", "hotstrings.engine.extensions", "hotstrings.engine.languages",
		"_generated.locale_table", "hotstrings.engine.magic_key",
		"hotstrings.engine.preview_settings", "hotstrings.engine.repeat_key", "core.ui.ui.modal", "core.ui.ui.text_prompt",
		"ai.engine.policy.trigger_policy", "updater.engine.version", "core.lifecycle.engine.installation", "onboarding.ui.menu_start_at_login" }
	local saved, restore_source = {}, nil
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = {} end
	local ok, err = xpcall(function()
		local seen = { effects = 0 }
		local function effect() seen.effects = seen.effects + 1; return false end
		local labels = { ["menu.about.source_run_reason"] = "Source checkout: use an installed release.",
			["common.restore_recommended"] = "Canonical alternate label",
			["common.clear_to_system"] = "Canonical alternate reason: inert control." }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return labels[key] or key end,
			section = function(key) return labels[key] or key end }
		local source = debug.getinfo(1, "S").source:gsub("^@", "")
		local driver = assert(source:match("^(.*)/tests/unit/"))
		-- Supply only the unrelated header prerequisite from the shipped English catalogue.
		local header_file = assert(io.open(driver .. "/../_shared/core/i18n/data/locales/en.json", "rb"))
		local header_raw = header_file:read("*a")
		assert(header_file:close())
		local header_labels = assert(require("core.text.engine.json").decode(assert(header_raw)))
		local header_brand = assert(header_labels["menu.builder.active_brand"])
		assert(type(header_brand) == "string" and header_brand ~= "" and header_brand ~= "menu.builder.active_brand")
		labels["menu.builder.active_brand"] = header_brand
		package.loaded["core.fs.engine.paths"] = { shared = function(relative) return driver .. "/../_shared/" .. relative end }
		package.loaded["updater.engine.version"] = { identity = function()
			return {kind = "local", version = "", commit = "known"}
		end }
		package.loaded["core.lifecycle.engine.installation"] = { is_source_run = function() return true end }
		package.loaded["onboarding.ui.menu_start_at_login"] = {
			command_available = function() return true end,
			enabled = function() return false end,
			snapshot = function() return { command_available = true, enabled = false } end,
		}
		package.loaded["menu.engine.manifest_menu"] = nil
		local renderer = require("menu.engine.manifest_menu")
		local root, parent = renderer.get_root(), nil
		for _, row in ipairs(root.top_level) do
			if row.id == "about" then parent = row end
		end
		helpers.assert_type(parent, "table", "the fixture retains the actual canonical About owner")
		helpers.assert_eq(parent.type, "group", "the completed native child belongs to the declared group")
		local declaration = renderer.get_array("about_source_menu")
		helpers.assert_eq(#declaration, 1)
		local original_top = root.top_level
		local original_label, original_reason = declaration[1].i18n, declaration[1].disabled_reason_key
		restore_source = function()
			root.top_level = original_top
			declaration[1].i18n, declaration[1].disabled_reason_key = original_label, original_reason
		end
		-- Isolate unrelated tray surfaces through the original source record, never
		-- a facade that hides the genuine renderer methods or invents a parent.
		root.top_level = {parent}
		if alternative then
			declaration[1].i18n = "common.restore_recommended"
			declaration[1].disabled_reason_key = "common.clear_to_system"
		end
		local handle = assert(io.open(driver .. "/../_shared/updater/data/defaults.json", "rb"))
		local timing = require("core.text.engine.json").decode(assert(handle:read("*a"))).timing
		assert(handle:close())
		local up = { get_channel = function() return "dev" end, set_channel = effect,
			get_check_interval = function() return timing.default_check_interval_sec end,
			TIMING = timing, get_menu_label = function() error("A source checkout has no live update label.") end,
			get_state = function() return "idle" end,
			check_for_updates = effect, install = effect, get_cached_release = function() return nil end }
		package.loaded["menu.ui.builder.builder"] = nil
		local rows = require("menu.ui.builder.builder").build({ updater = up, on_quit = effect,
			on_menu_changed = effect, webview = { show = effect } })
		local title = alternative and labels["common.restore_recommended"] or "menu.about.check_for_updates"
		local reason = alternative and "Canonical alternate reason" or "Source checkout"
		local function find(items)
			for _, row in ipairs(items or {}) do
				if row.title == title .. " — " .. reason then return row end
				local nested = find(row.menu)
				if nested then return nested end
			end
		end
		callback(find(rows), seen)
	end, debug.traceback)
	if restore_source then restore_source() end
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("About source check shared command", function()
	helpers.it("keeps the original disabled reason without native update window install or redraw effects (about-source-command)", function()
		with_source_command(false, function(row, seen)
			helpers.assert_type(row, "table")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.fn)
			helpers.assert_nil(row.menu)
			helpers.assert_nil(row.checked)
			helpers.assert_eq(seen.effects, 0)
		end)
	end)

	helpers.it("uses the actual declared label and reason instead of native source-only literals (about-source-command)", function()
		with_source_command(true, function(row, seen)
			helpers.assert_type(row, "table")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.fn)
			helpers.assert_nil(row.menu)
			helpers.assert_nil(row.checked)
			helpers.assert_eq(seen.effects, 0)
		end)
	end)
end)


helpers.describe("Linux About channel durable receipts", function()
	for _, outcome in ipairs({"false", "nil", "number", "throw", "true"}) do
		helpers.it("publishes menu and Versions effects only after exact native ACK (channel-ack " .. outcome .. ")", function()
			local previous_bridge = package.loaded["updater.ui.changelog.bridge"]
			local pushes, calls = 0, 0
			package.loaded["updater.ui.changelog.bridge"] = {push_subscribed_channel = function() pushes = pushes + 1 end,
				pending_install = function() return nil end, set_pending_install_observer = function() end}
			local ok, detail = xpcall(function()
				local up = fake_updater("main")
				up.set_channel = function()
					calls = calls + 1
					if outcome == "throw" then error("The native owner refused.") end
					if outcome == "number" then return 2 end
					if outcome == "nil" then return nil end
					return outcome == "true"
				end
				local changed = {count = 0}
				local held = submenu_of(build(up, changed), "menu.about.title")[CHANNEL_AT].menu[2].fn
				local protected, accepted = pcall(held)
				helpers.assert_eq(protected, true)
				helpers.assert_eq(accepted, outcome == "true")
				helpers.assert_eq(calls, 1)
				helpers.assert_eq(changed.count, outcome == "true" and 1 or 0)
				helpers.assert_eq(pushes, outcome == "true" and 1 or 0)
			end, debug.traceback)
			package.loaded["updater.ui.changelog.bridge"] = previous_bridge
			if not ok then error(detail, 0) end
		end)
	end

	for _, outcome in ipairs({"false", "nil", "number", "throw"}) do
		helpers.it("retries actual updater persistence after refusal without changing canonical bytes (channel-ack durable " .. outcome .. ")", function()
			with_frequency_owner(nil, function(up, obs, path, original)
				local writer = require("core.text.engine.toml_codec.writer")
				local previous_write = writer.batch_write
				local refusing, writes = true, 0
				writer.batch_write = function(...)
					writes = writes + 1
					if refusing then
						if outcome == "throw" then error("The canonical writer refused.") end
						if outcome == "number" then return 2 end
						if outcome == "false" then return false end
						return nil
					end
					return previous_write(...)
				end
				local initial = up.get_channel()
				local row = submenu_of(build(up, obs.redraws), "menu.about.title")[CHANNEL_AT]
				local target = initial == "main" and "dev" or "main"
				local held = row.menu[target == "main" and 1 or 2].fn
				local accepted = held()
				local file = assert(io.open(path, "rb")); local bytes = file:read("*a"); assert(file:close())
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(bytes, original)
				helpers.assert_eq(up.get_channel(), initial)
				helpers.assert_eq(obs.redraws.count, 0)
				helpers.assert_eq(writes, 1)
				refusing = false
				helpers.assert_eq(held(), true)
				local saved = assert(io.open(path, "rb")); local committed = saved:read("*a"); assert(saved:close())
				helpers.assert_true(committed:find('channel = "' .. target .. '"', 1, true) ~= nil)
				helpers.assert_true(committed:find("future_interval_option = 42", 1, true) ~= nil)
				helpers.assert_eq(up.get_channel(), target)
				helpers.assert_eq(obs.redraws.count, 1)
				helpers.assert_eq(writes, 2)
				helpers.assert_eq(held(), true)
				helpers.assert_eq(writes, 2)
			end)
		end)
	end
end)


local function with_version_fragment(rows, body)
	local root = require("menu.engine.manifest_menu").get_root()
	local previous = root.about_version_separator
	root.about_version_separator = rows
	local ok, detail = xpcall(body, debug.traceback)
	root.about_version_separator = previous
	if not ok then error(detail, 0) end
end

helpers.describe("About version separator shared fragment (Linux)", function()
	helpers.it("retains actual rendered version-separator-channel order", function()
		local handle = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/menus/about_version_separator.json", "rb"))
		local expected = assert(require("core.text.engine.json").decode(handle:read("*a"))); assert(handle:close())
		helpers.assert_eq(require("menu.engine.manifest_menu").get_root()[expected.section], expected.rows)
		local rows = submenu_of(build((fake_updater("dev"))), "menu.about.title")
		helpers.assert_not_nil(rows[expected.version_index])
		helpers.assert_eq(rows[expected.separator_index].title, "-")
		helpers.assert_not_nil(rows[expected.channel_index].menu)
	end)
	helpers.it("consumes alternate presentation and platform hiding in the actual provider", function()
		with_version_fragment({{type = "label", id = "version_fragment_probe", i18n = "menu.about.title"}}, function()
			local rows = submenu_of(build((fake_updater("dev"))), "menu.about.title")
			helpers.assert_eq(rows[2].title, require("core.i18n.engine.i18n").get("menu.about.title"))
			helpers.assert_eq(rows[2].disabled, true)
			helpers.assert_eq(rows[2].fn, nil)
		end)
		with_version_fragment({{type = "---", platforms = {"hs"}, unavailable = "hide"}}, function()
			local rows = submenu_of(build((fake_updater("dev"))), "menu.about.title")
			helpers.assert_not_nil(rows[2].menu, "only the unavailable fragment is hidden")
		end)
	end)
	helpers.it("refuses the actual updater block when its required fragment is missing", function()
		with_version_fragment(nil, function()
			local up, calls = fake_updater("dev")
			local actual = helpers.load_module("menu.ui.builder.builder")._about_update_rows({updater = up})
			helpers.assert_eq(actual, {})
			helpers.assert_eq(#calls.set, 0)
			helpers.assert_eq(calls.checks, 0)
		end)
	end)
end)
