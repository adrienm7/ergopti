--- updater/ui/menu_about.lua

--- ==============================================================================
--- MODULE: Menu About / Update
--- DESCRIPTION:
--- Builds the "About / Update" sub-menu for the macOS menubar. The automatic
--- checks are the Lua driver's (updater/engine/auto_check.lua); "Check for
--- updates" opens the shared update-check window (updater/ui/update_check.lua), and only an
--- install crosses the narrow launcher adapter, so Sparkle verifies, downloads,
--- installs and relaunches the outer application bundle when the user asks.
---
--- FEATURES & RATIONALE:
--- 1. Native ownership: Sparkle's standard controller provides authenticated
---    download progress and replaces the actual outer bundle.
--- 1b. Lua cadence: the frequency picker lists the shared presets and persists
---    through the menu session's automatic-check owner (ctx.update_checks); the
---    check row names a release that owner found.
--- 2. One channel owner: one submenu, titled with the subscribed channel, lists
---    every channel of the shared registry and subscribes through the menu
---    session's channel owner (ctx.channel_owner, updater/engine/channel.lua),
---    which persists the choice and tells the launcher which feed Sparkle
---    reads; the check names the same channel, so the menu cannot diverge from
---    Sparkle's feed.
--- 3. Build identity: the version row names the running build and the commit
---    it was built from through the shared formatter (updater.version_label),
---    so a source run reads « Version locale (<commit>) », never a bare
---    "local", and an unknown commit is said, never guessed.
--- ==============================================================================

local M = {}
local hs        = hs
local Logger    = require("core.logger.engine.logger")
local i18n      = require("core.i18n.engine.i18n")
local changelog = require("updater.ui.changelog")
local Updater   = require("updater.engine")
local VersionLabel = require("updater.engine.version_label")
local ManifestMenu = require("menu.engine.manifest_menu")
local UpdateLauncher = require("updater.adapters.update_launcher")
local CheckNotice = require("updater.engine.check_notice")
local Notifications = require("core.ui.engine.notifications")
local LOG       = "menu_about"






-- ======================================
-- ======================================
-- ======= 1/ Constants & helpers =======
-- ======================================
-- ======================================

local function is_local_source()
	return Updater.is_local_source()
end

local function releases_page_url()
	return Updater.releases_page_url()
end




-- ================================
-- ================================
-- ======= 2/ Changelog ============
-- ================================
-- ================================


--- Opens the dedicated changelog window for the given channel.
--- Delegates to ui.changelog which shows a webview with the full release list
--- and markdown-rendered notes instead of a plain text dialog. Its banner
--- subscribes through the same channel owner as the rows below.
--- @param channel string Registry channel shown first (the subscribed one).
--- @param owner table|nil The menu session's update-channel owner.
local function show_changelog(channel, owner)
	Logger.info(LOG, "Opening changelog window (channel=%s).", channel)
	changelog.open({ channel = channel, channel_owner = owner })
end




--- Fills one named placeholder by plain substitution: the value is outside data
--- (a release tag, a translated channel name), and a "%" in it would be read as
--- a capture reference in a gsub replacement.
--- @param template string Translated template.
--- @param placeholder string Placeholder such as "{tag}".
--- @param value string Value to put in its place.
--- @return string label
local function fill(template, placeholder, value)
	local at = template:find(placeholder, 1, true)
	if not at then return template .. " " .. value end
	return template:sub(1, at - 1) .. value .. template:sub(at + #placeholder)
end

--- "Update to {tag}".
--- @param tag string Release tag.
--- @return string label
local function update_now_label(tag)
	return fill(i18n.get("menu.about.update_now"), "{tag}", tag)
end

--- The channel picker: one submenu titled with the subscribed channel's name,
--- one row per registry channel in registry order, ticked on the subscribed
--- one. A click subscribes through the owner, which persists the choice and
--- redraws the menu, so the title follows.
--- @param owner table The menu session's update-channel owner.
--- @param subscribed string Registry id of the subscribed channel.
--- @return table row A provider row with its items.
--- Runs the check a click asked for when the update-check window cannot open,
--- and notifies its answer in the sentence the window would show.
--- @param checks table|nil The automatic-check owner (check_now).
--- @param owner table|nil The menu session's channel owner.
--- @param on_change function|nil Menu refresh after the answer.
--- @return boolean dispatched
local function notify_check_without_window(checks, owner, on_change)
	Logger.warn(LOG, "The update-check window could not open; the answer is notified instead.")
	if type(checks) ~= "table" or type(checks.check_now) ~= "function"
		or type(owner) ~= "table" or type(owner.get) ~= "function" then
		Logger.error(LOG, "No automatic-check owner: the update check cannot run without its window.")
		return false
	end
	return checks.check_now(owner.get(), function(result)
		local body = CheckNotice.body(result, i18n.get, function(id)
			local entry = Updater.channels().channel(id)
			return entry and i18n.get(entry.label_key) or tostring(id)
		end)
		local notified, err = Notifications.notify(i18n.get("updater.window_title"), body,
			result.state == "error" and "warning" or "info")
		if notified ~= true then
			Logger.error(LOG, "The update-check answer could not be notified: %s.", tostring(err))
		end
		if type(on_change) == "function" then on_change() end
	end) == true
end

local function channel_picker(owner, subscribed)
	return ManifestMenu.choice_row("about_update_channel_menu", require("settings._generated.keys").COMMAND.UPDATE_CHANNEL, {
		update_channel = function(id)
			Logger.info(LOG, "User chose the update channel '%s'.", id)
			local ok, committed = pcall(owner.set, id)
			return ok and committed == true
		end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHANNEL] = function() return subscribed end,
		installed_build = function() return not is_local_source() end,
	})
end

--- The « New versions » choice over the same interval owner.
--- @param checks table|nil The menu session's automatic-check owner.
--- @param stored_seconds number|nil A source run's snapped interval, without an owner.
--- @return table row A provider row with its items.
local function mode_picker(checks, stored_seconds)
	local Schedule = require("updater.engine.schedule")
	local function interval() return stored_seconds ~= nil and stored_seconds or checks.interval() end
	return ManifestMenu.choice_row("about_update_mode_menu", require("settings._generated.keys").COMMAND.UPDATE_MODE, {
		update_mode = function(choice)
			if type(checks) ~= "table" then return false end
			Logger.info(LOG, "User chose %s.", choice == 0 and "no update check" or "a notice of new versions")
			return checks.set_interval(Schedule.interval_for_mode(choice, interval())) == true
		end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHECK_INTERVAL_SECONDS] = function()
			return Schedule.mode_choice(interval(), require("updater.engine.auto_check").load_config().timing)
		end,
		installed_build = function() return not is_local_source() end,
	})
end

--- The check-frequency picker: one row per shared preset, ticked on the
--- interval in force, whose click persists through the automatic-check owner.
--- @param checks table|nil The menu session's automatic-check owner.
--- @param stored_seconds number|nil A source run's snapped interval, without an owner.
--- @return table row A provider row with its items.
local function frequency_picker(checks, stored_seconds)
	return ManifestMenu.choice_row("about_update_frequency_menu", require("settings._generated.keys").COMMAND.UPDATE_CHECK_INTERVAL, {
		update_check_interval = function(seconds)
			if type(checks) ~= "table" then return false end
			Logger.info(LOG, "User chose the check interval %ds.", seconds)
			return checks.set_interval(seconds) == true
		end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHECK_INTERVAL_SECONDS] = function()
			if stored_seconds ~= nil then return stored_seconds end
			return checks.interval()
		end,
		installed_build = function() return not is_local_source() end,
	})
end




-- ================================
-- ================================
-- ======= 3/ Menu builder =========
-- ================================
-- ================================

--- Builds the About / Update sub-menu item.
--- @param ctx table Menu context.
--- @param actions table|nil The menu session's actions; its uninstall runs the
---   row that closes the submenu.
--- @return table Menu item table for insertion into the parent menu.
function M.build(ctx, actions)
	local owner = type(ctx) == "table" and ctx.channel_owner or nil
	if type(owner) ~= "table" then
		Logger.error(LOG, "No update channel owner in the menu context — the channel rows are left out.")
	end
	local channel = owner and owner.get() or Updater.installed_channel()
	local ver_label = i18n.get("menu.about.title")

	local local_src = is_local_source()

	-- The build and the commit it was built from, in the shared wording:
	-- « Version 0.0.0-dev.144 (c3005e0b9) » for a release, « Version locale
	-- (c3005e0b9) » for a source run. The identity is resolved once per Lua
	-- state by the updater facade, so a rebuild reads no file.
	local identity = Updater.build_identity()
	-- The release a check found is named on the same line.
	local version_checks = type(ctx) == "table" and type(ctx.update_checks) == "table" and ctx.update_checks or nil
	local found = version_checks and version_checks.latest() or nil
	local ver_display = VersionLabel.with_pending(
		VersionLabel.format(identity.kind, identity.version, identity.commit, i18n.get),
		type(found) == "table" and found.tag or nil, i18n.get)

	local menu_items = {}

	-- Version header — always the first item. A click opens the release notes,
	-- as the Versions row does: the version names a build, and its notes are
	-- what the user wants to read next (Circut-inspired).
	--
	-- `label`, not `title`. This array is what the `about_updates` list provider
	-- returns, so the renderer reads it as provider DATA: a row keyed `title` has
	-- no label, and the renderer drops it with one warning. This row was invisible
	-- in the About submenu until 2026-08-07.
	table.insert(menu_items, {
		label = ver_display,
		action = function()
			Logger.info(LOG, "User opened changelog from the version row (channel: %s).", channel)
			show_changelog(channel, owner)
		end,
	})

	local separator_rows = ManifestMenu.template_rows("about_version_separator")
	if not separator_rows then return nil end
	for _, row in ipairs(separator_rows) do table.insert(menu_items, row) end

	-- The channel picker, right before the check row. Without an owner nothing
	-- could persist a choice, so the picker is left out rather than drawn dead.
	if owner then table.insert(menu_items, channel_picker(owner, channel)) end

	if not local_src then
		-- A packaged build hands the transaction to Sparkle on this click only;
		-- the automatic checks name the release they found here.
		local checks = type(ctx) == "table" and ctx.update_checks or nil
		local latest = type(checks) == "table" and checks.latest() or nil
		-- "Check for updates" asks the Lua driver and answers in the shared
		-- update-check window; a row that already names a release is the user's
		-- consent to install it, so Sparkle installs it with no prompt of its own.
		local check_action = function()
				Logger.info(LOG, "User asked for an update check (channel: %s).", channel)
				local on_change = type(ctx) == "table" and ctx.updateMenu or nil
				local opened = require("updater.ui.update_check").open({
					checks = checks,
					channel_owner = owner,
					on_change = on_change,
				})
				if opened == true then return true end
				-- Without its window the click showed nothing: the check runs and its
				-- answer is notified, as on Windows and Linux (UPX-001).
				return notify_check_without_window(checks, owner, on_change)
		end
		local offered_label
		if type(latest) == "table" and type(latest.tag) == "string" and latest.tag ~= ""
			and type(latest.channel) == "string" and latest.channel ~= "" then
			-- The label is consent to this offer, not to a later mutation of its table.
			local offered_tag, offered_channel = latest.tag, latest.channel
			offered_label = update_now_label(offered_tag)
			check_action = function()
				local ok, accepted = pcall(function()
					if type(owner) ~= "table" or type(owner.get) ~= "function"
						or type(checks) ~= "table" or type(checks.latest) ~= "function" then return false end
					local current_channel, current_offer = owner.get(), checks.latest()
					if current_channel ~= offered_channel or type(current_offer) ~= "table"
						or current_offer.tag ~= offered_tag or current_offer.channel ~= offered_channel then return false end
					Logger.info(LOG, "User triggered one-click update to %s (channel: %s).", offered_tag, offered_channel)
					-- The click is the decision: install, never a check that asks again.
					return UpdateLauncher.request_install(offered_channel, offered_tag) == true
				end)
				return ok and accepted == true
			end
		end
		-- An installed release whose quit was refused waits for a restart: the
		-- row completes it rather than checking for another release.
		local pending = changelog.pending_install()
		if type(pending) == "table" and type(pending.tag) == "string" then
			offered_label = fill(i18n.get("menu.about.restart_to_finish_install"), "{tag}", pending.tag)
			check_action = function()
				Logger.info(LOG, "User asked to restart on installed release %s.", pending.tag)
				return changelog.complete_pending_install()
			end
		end
		local check_row = ManifestMenu.command_row("about_source_menu", require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK, {
			[require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK] = check_action,
		}, { ["about_source_release_ready"] = function() return not local_src end })
		if check_row then
			if offered_label then check_row.label = offered_label end
			table.insert(menu_items, check_row)
		end
		if type(checks) == "table" then
			table.insert(menu_items, mode_picker(checks))
			table.insert(menu_items, frequency_picker(checks))
		else
			Logger.error(LOG, "No automatic update-check owner in the menu context — the frequency rows are left out.")
		end
	else
		-- A local version has no installation to update, so it checks for
		-- nothing. The two rows are still drawn, grayed with the reason: left
		-- out, nobody could tell whether the automatic update exists.
		local state = type(ctx) == "table" and type(ctx.state) == "table" and ctx.state or {}
		local seconds = require("updater.engine.auto_check").stored_interval(state)
		local source_row = ManifestMenu.command_row("about_source_menu", require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK, {
			[require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK] = function() return false end,
		}, { ["about_source_release_ready"] = function() return not local_src end })
		if source_row then table.insert(menu_items, source_row) end
		table.insert(menu_items, mode_picker(nil, seconds))
		table.insert(menu_items, frequency_picker(nil, seconds))
	end

	-- When the automatic check last ran, on every build: a local version runs none.
	table.insert(menu_items, {
		label = require("updater.engine.last_check").format(
			version_checks and type(version_checks.check_record) == "function" and version_checks.check_record() or nil,
			function(at) return os.date("*t", at) end, i18n.get),
		disabled = true,
	})

	-- The updater block above is the manifest's `about_updates` list; the rows
	-- below it are `command` declarations, set apart by `---` rows: Versions,
	-- its GitHub page, then startup and Uninstall, which closes the submenu.
	-- Until 2026-08-07 the whole submenu was assembled here and described nowhere, on all three
	-- drivers at once.
	local render_ctx = {}
	for key, value in pairs(ctx or {}) do render_ctx[key] = value end
	render_ctx.commands = {
		[require("settings._generated.keys").COMMAND.ABOUT_CHANGELOG] = function()
			Logger.info(LOG, "User opened changelog (channel: %s).", channel)
			show_changelog(channel, owner)
		end,
		[require("settings._generated.keys").COMMAND.ABOUT_RELEASES_PAGE] = function() hs.urlevent.openURL(releases_page_url()) end,
		-- The menu session's uninstall transaction; an unregistered command is
		-- reported by the renderer and draws no row that would do nothing.
		[require("settings._generated.keys").COMMAND.START_AT_LOGIN] = type(actions) == "table" and actions.start_at_login or nil,
		["uninstall"] = type(actions) == "table" and actions.uninstall or nil,
	}
	-- A local version run from source has nothing to uninstall: the row stays,
	-- grayed, and says why (the manifest's disabled_reason_key).
	local getters = {}
	for key, getter in pairs(type(render_ctx.state_getters) == "table" and render_ctx.state_getters or {}) do
		getters[key] = getter
	end
	getters["installed_build"] = function() return not is_local_source() end
	-- SMAppService.mainApp exposes no other registration destination. Keep
	-- owned status truthful; legacy cross-install conflict detection is unqualified.
	getters["startup_command_available"] = function() return true end
	getters["start_at_login_enabled"] = function()
		return require("onboarding.ui.menu_start_at_login").enabled()
	end
	render_ctx.state_getters = getters

	local rendered = ManifestMenu.build("about_menu", "About", nil, nil, render_ctx, {
		["about_updates"] = function() return menu_items end,
	})

	-- The submenu title uses the generic i18n label (e.g. "Version / Mise à jour")
	-- so the menubar entry stays compact; the version detail is inside the submenu.
	return { label = ver_label, submenu = rendered }
end

return M
