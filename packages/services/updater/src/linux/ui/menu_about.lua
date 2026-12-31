--- updater/ui/menu_about.lua

--- ==============================================================================
--- MODULE: Linux Menu About Submenu
--- DESCRIPTION:
--- Builds the tray's About submenu from the shared manifest section: the
--- version, the update channel and frequency pickers, the update check and the
--- uninstall command with its confirmation and captions.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ParentSource = require("menu.engine.frames.parent_source")
local Version = require("updater.engine.version")
local Installation = require("core.lifecycle.engine.installation")
local VersionLabel = require("updater.engine.version_label")
local Schedule = require("updater.engine.schedule")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end
local separator_modules = package.loaded
local uninstall_caption_factory = type(ManifestMenu) == "table" and rawget(ManifestMenu, "command_caption_receiver")
local uninstall_caption_i18n = rawget(separator_modules, "core.i18n.engine.i18n")
local uninstall_caption_get = type(uninstall_caption_i18n) == "table" and rawget(uninstall_caption_i18n, "get")

local _fill = require("menu.ui.builder.dialogs")._fill
local shell_quote = require("menu.ui.builder.dialogs").shell_quote
local show_error = require("menu.ui.builder.dialogs").show_error
local plain_markup = require("menu.ui.builder.dialogs").plain_markup
local ask_yes_no = require("menu.ui.builder.dialogs").ask_yes_no

local LOG = "updater.ui.menu_about"

--- Retains only the actual caption facade and translator used by removal options.
--- @return boolean current
local function uninstall_caption_facade_current()
	return type(ManifestMenu) == "table" and getmetatable(ManifestMenu) == nil
		and rawget(package, "loaded") == separator_modules
		and rawget(separator_modules, "menu.engine.manifest_menu") == ManifestMenu
		and type(uninstall_caption_factory) == "function" and rawget(ManifestMenu, "command_caption_receiver") == uninstall_caption_factory
		and type(uninstall_caption_i18n) == "table" and getmetatable(uninstall_caption_i18n) == nil
		and rawget(separator_modules, "core.i18n.engine.i18n") == uninstall_caption_i18n
		and type(uninstall_caption_get) == "function" and rawget(uninstall_caption_i18n, "get") == uninstall_caption_get
end

--- The channel picker of the About submenu: one submenu titled with the
--- subscribed channel's registry name, one row per registry channel in registry
--- order, ticked on the subscribed one. A click subscribes through the updater,
--- which persists the choice; the redraw it asks for retitles the picker.
--- @param ctx table Menu context.
--- @param up table The updater module.
--- @return table row A provider row with its items.
local function _channel_picker(ctx, up)
	return ManifestMenu.choice_row("about_update_channel_menu", require("settings._generated.keys").COMMAND.UPDATE_CHANNEL, {
		update_channel = function(id)
			local ok, committed = pcall(up.set_channel, id)
			if not ok or committed ~= true then return false end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			-- An open Versions page follows only an acknowledged subscription.
			local ok_bridge, Changelog = pcall(require, "updater.ui.changelog.bridge")
			if ok_bridge then
				Changelog.push_subscribed_channel(id)
			else
				Logger.error(LOG, "The Versions page bridge is unavailable: %s.", tostring(Changelog))
			end
			return true
		end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHANNEL] = function() return up.get_channel() end,
		installed_build = function() return not Installation.is_source_run() end,
	})
end

--- Opens the release notes window (the Versions row and the version row).
--- @param ctx table Menu context.
local function _open_release_notes(ctx)
	if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
		Logger.error(LOG, "No webview manager — the release notes cannot open.")
		return
	end
	ctx.webview.show("changelog")
end

--- Stores a check interval, restarts the checks on it and redraws the menu.
--- @param ctx table Menu context.
--- @param up table Native updater owner.
--- @param seconds number The interval, 0 for never.
--- @return boolean stored
local function _set_interval(ctx, up, seconds)
	if up.set_check_interval(seconds) ~= true then return false end
	if up.start_background_checks() ~= true then return false end
	if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	return true
end

--- Supplies the registered cadence choice to the existing updater owner.
--- @param ctx table Menu context.
--- @param up table Native updater owner.
--- @return table row Shared choice provider data.
local function _frequency_picker(ctx, up)
	return ManifestMenu.choice_row("about_update_frequency_menu", require("settings._generated.keys").COMMAND.UPDATE_CHECK_INTERVAL, {
		update_check_interval = function(seconds) return _set_interval(ctx, up, seconds) end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHECK_INTERVAL_SECONDS] = function()
			return Schedule.snap_interval(up.get_check_interval(), up.TIMING)
		end,
		installed_build = function() return not Installation.is_source_run() end,
	})
end

--- The « New versions » choice over the same interval owner.
--- @param ctx table Menu context.
--- @param up table Native updater owner.
--- @return table row Shared choice provider data.
local function _mode_picker(ctx, up)
	return ManifestMenu.choice_row("about_update_mode_menu", require("settings._generated.keys").COMMAND.UPDATE_MODE, {
		update_mode = function(choice)
			return _set_interval(ctx, up, Schedule.interval_for_mode(choice, up.get_check_interval()))
		end,
	}, {
		[require("settings._generated.keys").KEY.UPDATER_CHECK_INTERVAL_SECONDS] = function()
			return Schedule.mode_choice(up.get_check_interval(), up.TIMING)
		end,
		installed_build = function() return not Installation.is_source_run() end,
	})
end

--- The updater block of the About submenu, as provider DATA: the version, the
--- channel picker right before the check row, then the check-frequency picker.
--- It used to be a Linux-only top-level "Updates" submenu with its own
--- 'stable'/'dev' rows.
--- @param ctx table Menu context.
--- @return table rows
local function _about_update_rows(ctx)
	local up = ctx.updater
	-- The build and the commit it was built from, in the shared wording:
	-- « Version 0.0.0-dev.144 (c3005e0b9) » for a release, « Version locale
	-- (c3005e0b9) » for a source run. The identity is resolved once per daemon
	-- by updater/engine/version.lua, so a rebuild reads no file.
	local identity = Version.identity()
	-- The release a check found is named on the same line.
	local cached = up and type(up.get_cached_release) == "function" and up.get_cached_release() or nil
	local pending_tag = type(cached) == "table" and cached.tag or nil
	local out = {
		{
			label = VersionLabel.with_pending(
				VersionLabel.format(identity.kind, identity.version, identity.commit, i18n_safe), pending_tag, i18n_safe),
			-- A click opens the release notes, as the Versions row does: the
			-- version names a build, and its notes are what the user wants to
			-- read next (Circut-inspired).
			action = function() _open_release_notes(ctx) end,
		},
	}
	local separator_rows = ManifestMenu.template_rows("about_version_separator")
	if not separator_rows then return {} end
	for _, row in ipairs(separator_rows) do out[#out + 1] = row end
	if not up then
		Logger.error(LOG, "No updater module — the About menu shows no channel or check row.")
		return out
	end

	out[#out + 1] = _channel_picker(ctx, up)

	-- A local version has no installation to update, so it checks for nothing
	-- (the updater starts no background check for it). Its channel, check and
	-- frequency rows are still drawn, grayed with the reason: left out, nobody
	-- could tell whether the automatic update exists. The manifest's
	-- `disabled_when = ["installed_build"]` grays the two choices.
	local source_run = Installation.is_source_run()
	-- A system package, an AppImage or a Flatpak never self-updates either, so it
	-- gets the same grayed rows with its own origin's reason (the key the Versions
	-- window already shows).
	local update_blocked_reason = source_run and "menu.about.source_run_reason" or nil
	if not source_run and type(up.installation_kind) == "function" then
		update_blocked_reason = require("updater.engine.install_origin").update_blocked_key(up.installation_kind(),
			type(up.installation_refusal) == "function" and up.installation_refusal() or nil)
	end
	local mode_row, frequency_row = _mode_picker(ctx, up), _frequency_picker(ctx, up)

	-- An installed release whose daemon restart was refused waits for one: the
	-- row completes it rather than checking for another release.
	local Versions = require("updater.ui.changelog.bridge")
	if type(ctx.on_menu_changed) == "function" then Versions.set_pending_install_observer(ctx.on_menu_changed) end
	local pending = not source_run and Versions.pending_install() or nil

	-- A check discovers releases; installation needs the separately named row.
	if pending then
		out[#out + 1] = {
			label = _fill(i18n_safe("menu.about.restart_to_finish_install"), "{tag}", pending.tag),
			action = function()
				Logger.info(LOG, "User asked to restart on installed release %s.", pending.tag)
				Versions.complete_pending_install()
			end,
		}
	elseif source_run then
		local source_row = ManifestMenu.command_row("about_source_menu", require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK, {
			[require("settings._generated.keys").COMMAND.ABOUT_SOURCE_CHECK] = function() return false end,
		}, { ["about_source_release_ready"] = function() return not source_run end })
		if source_row then out[#out + 1] = source_row end
	else
		out[#out + 1] = {
		label = up.get_menu_label(),
		disabled = up.get_state() == "checking" or up.get_state() == "downloading"
			or up.get_state() == "installing",
		action = function()
			-- The answer is shown in the shared update-check window, with Update
			-- and the other channels' newer releases
			local opened = require("updater.ui.update_check").open({
				updater            = up,
				on_menu_changed    = ctx.on_menu_changed,
				on_update_finished = ctx.on_update_finished,
				on_open_today_log  = ctx.on_open_today_log,
			})
			if opened then return end
			-- Without a window (no WebKitGTK, no display) the answer is announced
			-- by a notification instead
			Logger.warn(LOG, "The update-check window could not open; the answer is notified instead.")
			up.check_for_updates(nil, function(_, _, err, result)
				if err then Logger.warn(LOG, "Update check failed: %s.", tostring(err)) end
				Logger.info(LOG, "Update check answered: %s (current: %s).",
					tostring(type(result) == "table" and result.state), up.current_version())
				-- The structured answer the window would show: each outcome keeps its
				-- own sentence (common/updater/engine/check_notice.lua).
				if type(ctx.on_update_checked) == "function" then
					ctx.on_update_checked(result)
				end
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			end)
		end,
	}
	end

	-- Only once there is something to install: a permanently visible
	-- "download" row that does nothing is indistinguishable from a broken one.
	if up.get_state() == "available" then
		local rel = up.get_cached_release()
		if rel and rel.check_only == true then
			-- Read from the public feed because the API was unreachable: announced, not installable.
			out[#out + 1] = {
				label = _fill(i18n_safe("menu.about.update_now"), "{tag}", rel.tag),
				disabled = true,
				disabled_reason_key = "update_check.check_only",
			}
		elseif rel and update_blocked_reason then
			-- A source run offers the latest release to look at, but has no
			-- installation to replace; a system package is updated by its
			-- package manager: the row stays, grayed, and the renderer names why
			-- as on every grayed row with a reason, with no action a click could
			-- start.
			out[#out + 1] = {
				label = _fill(i18n_safe("menu.about.update_now"), "{tag}", rel.tag),
				disabled = true,
				disabled_reason_key = update_blocked_reason,
			}
		elseif rel then
			out[#out + 1] = {
				label = _fill(i18n_safe("menu.about.update_now"), "{tag}", rel.tag),
				action = function()
					-- Consent names the release this row shows: the manager refuses
					-- it if a background check replaced the cached release since.
					require("updater.ui.update_check").download_offered(up, rel, ctx)
				end,
			}
		end
	end


	-- A system package is an installed build, so only its own reason is applied
	-- here. An AppImage keeps its frequency: its checks still announce releases.
	if update_blocked_reason and not source_run
		and not require("updater.engine.install_origin").checks_for_releases(up.installation_kind()) then
		for _, row in ipairs({ mode_row, frequency_row }) do
			row.items = nil
			row.disabled = true
			row.disabled_reason_key = update_blocked_reason
		end
	end

	out[#out + 1] = mode_row
	out[#out + 1] = frequency_row
	-- When the automatic check last ran, on every build: a local version runs none.
	out[#out + 1] = {
		label = require("updater.engine.last_check").format(
			not source_run and type(up.check_record) == "function" and up.check_record() or nil,
			function(at) return os.date("*t", at) end, i18n_safe),
		disabled = true,
	}
	return out
end


--- The action of the Uninstall row: the confirmed removal transaction of
--- menu/ui/transactions/uninstall.lua, which quits the daemon through ctx.on_quit once the
--- removal worker owns the files.
--- @param ctx table Menu context.
--- @return function
local function _uninstall_command(ctx)
	local receive, current
	if uninstall_caption_facade_current() then receive, current = uninstall_caption_factory("about_menu", "uninstall") end
	return function()
		if not uninstall_caption_facade_current() or type(receive) ~= "function" or type(current) ~= "function" or not current() then return false end
		local run = require("menu.ui.transactions.uninstall").run
		local title = receive()
		if title == nil or not uninstall_caption_facade_current() or not current() then return false end
		local confirmation = i18n_safe("dialog.uninstall.confirm_with_locations")
		if not uninstall_caption_facade_current() or not current() then return false end
		local failure = i18n_safe("dialog.uninstall.failed")
		if not uninstall_caption_facade_current() or not current() then return false end
		local missing_program = i18n_safe("dialog.uninstall.missing_program")
		if not uninstall_caption_facade_current() or not current() then return false end
		local options = {
			title = title,
			confirmation = confirmation,
			failure = failure,
			missing_program = missing_program,
			confirm = function(title, text)
				return ask_yes_no(title, plain_markup(text),
					i18n_safe("button.remove"), i18n_safe("button.cancel"))
			end,
			fail = function(text) show_error(plain_markup(text), i18n_safe("menu.global.uninstall")) end,
			quit = function()
				if type(ctx.on_quit) ~= "function" then
					Logger.error(LOG, "Uninstall: ctx.on_quit is absent — the daemon cannot quit.")
					return
				end
				ctx.on_quit()
			end,
		}
		if not uninstall_caption_facade_current() or not current() then return false end
		run(options)
	end
end

--- Delegates the raw dense-array check to the shared section admission.
--- @param value table Source array.
--- @param records boolean Whether its values must be plain records.
--- @return boolean
local function about_dense(value, records)
	return ParentSource.dense(value, records)
end

--- Delegates the actual About source admission to the shared section admission.
--- @param renderer table|nil Actual manifest renderer.
--- @param platform string Native platform token.
--- @return table|nil root, table|nil top, table|nil children, table|nil parent, table|nil fields
local function about_source(renderer, platform)
	return ParentSource.read(renderer, platform, "about")
end

--- Delegates the direct parent recheck to the shared section admission.
--- @param parent table Actual direct source row.
--- @param fields table Captured raw field references and scalar values.
--- @return boolean
local function about_parent_unchanged(parent, fields)
	return ParentSource.unchanged(parent, fields)
end

--- Builds the about item: the updater block, Versions and its GitHub page, then
--- startup and Uninstall after a separator. Uninstall sat at the bottom of
--- Configuration until 2026-09, where it read as one more setting.
local function _build_about(ctx)
	local root, top, section, parent, fields = about_source(ManifestMenu, "linux")
	if root == nil then return nil end
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.commands = {
		[require("settings._generated.keys").COMMAND.START_AT_LOGIN] = function()
			if not require("onboarding.ui.menu_start_at_login").toggle() then
				show_error(i18n_safe("dialog.start_at_login.failed"), i18n_safe("menu.global.start_at_login"))
			end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end,
		["uninstall"] = _uninstall_command(ctx),
		-- Opens the release notes. It used to log one line to a file the user
		-- never sees and call that an About box — while updater/ui/changelog/ was written,
		-- registered in webview_manager's bridge table and given a window title,
		-- with no caller anywhere. The page existed and nothing could reach it.
		[require("settings._generated.keys").COMMAND.ABOUT_CHANGELOG] = function() _open_release_notes(ctx) end,
		[require("settings._generated.keys").COMMAND.ABOUT_RELEASES_PAGE] = function()
			if type(ctx.updater) ~= "table" then
				Logger.error(LOG, "No updater module — the releases page URL is unknown.")
				return
			end
			local url = ctx.updater.releases_page_url()
			Logger.info(LOG, "Opening releases page: %s", url)
			pcall(function() os.execute(require("core.process.engine.system_commands").path("xdg-open") .. " " .. shell_quote(url) .. " 2>/dev/null &") end)
		end,
	}

	-- A local version run from source has nothing to uninstall: the row stays,
	-- grayed, and says why (the manifest's disabled_reason_key).
	local getters = {}
	for key, getter in pairs(type(render_ctx.state_getters) == "table" and render_ctx.state_getters or {}) do
		getters[key] = getter
	end
	getters["installed_build"] = function() return not Installation.is_source_run() end
	-- One helper run per build answers both getters (start_at_login.snapshot).
	local startup = nil
	local function startup_state()
		startup = startup or require("onboarding.ui.menu_start_at_login").snapshot()
		return startup
	end
	getters["startup_command_available"] = function()
		return startup_state().command_available ~= false
	end
	getters["start_at_login_enabled"] = function()
		return startup_state().enabled == true
	end
	render_ctx.state_getters = getters

	local rows = ManifestMenu
		and ManifestMenu.build("about_menu", "About", nil, nil, render_ctx, {
			["about_updates"] = function() return _about_update_rows(ctx) end,
		})
		or {}
	if not about_dense(rows, true) then return nil end
	local current_root, current_top, current_section, current_parent = about_source(ManifestMenu, "linux")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not about_parent_unchanged(parent, fields) then return nil end
	return ManifestMenu.group_row("top_level", "about", rows, render_ctx.state_getters)
end

M._about_update_rows = _about_update_rows
M.build = _build_about

return M
