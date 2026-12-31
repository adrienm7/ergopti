--- settings/ui/menu/configuration.lua

--- ==============================================================================
--- MODULE: Linux Menu Configuration Submenu
--- DESCRIPTION:
--- Builds the tray's Configuration submenu from the shared manifest section:
--- the configuration folders, the global restore and reset commands and their
--- confirmations, and the « Anti-veille » submenu of the anti-sleep presets.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local COMMAND = require("settings._generated.keys").COMMAND
local ParentSource = require("menu.engine.frames.parent_source")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local _fill = require("menu.ui.builder.dialogs")._fill
local show_error = require("menu.ui.builder.dialogs").show_error

local LOG = "settings.ui.menu.configuration"

--- Delegates the raw dense-array check to the shared section admission.
--- @param value table Source array.
--- @param records boolean Whether its values must be plain records.
--- @return boolean
local function configuration_dense(value, records)
	return ParentSource.dense(value, records)
end

--- Delegates the actual Configuration source admission to the shared section admission.
--- @param renderer table|nil Actual manifest renderer.
--- @param platform string Native platform token.
--- @return table|nil root, table|nil top, table|nil children, table|nil parent, table|nil fields
local function configuration_source(renderer, platform)
	return ParentSource.read(renderer, platform, "configuration")
end

--- Delegates the direct parent recheck to the shared section admission.
--- @param parent table Actual direct source row.
--- @param fields table Captured raw field references and scalar values.
--- @return boolean
local function configuration_parent_unchanged(parent, fields)
	return ParentSource.unchanged(parent, fields)
end

--- Builds the Configuration submenu.
---
--- Everything about the configuration itself, never one feature: the
--- recommended values, the file, the folders editor and the setup wizard. It
--- replaced « Actions globales » and the two top-level rows that opened the
--- folder and the wizard, and the Applications submenu whose only row was
--- that same folder.
local function _build_configuration(ctx)
	local root, top, section, parent, fields = configuration_source(ManifestMenu, "linux")
	if root == nil then return nil end

	--- Calls one of the context's optional callbacks, saying so when it is absent.
	--- @param name string
	--- @return function
	local function call_ctx(name)
		return function()
			if type(ctx[name]) ~= "function" then
				Logger.error(LOG, "Configuration: ctx.%s is absent — the row does nothing.", name)
				return
			end
			ctx[name]()
		end
	end

	-- The global restore and clear compose every category's own scope owner,
	-- all of them or none of them, at once: each owner backs up first, so
	-- neither asks (the maintainer retired the clear's question on 2026-09-30).
	-- A pause does not refuse them: a pause stops typing, not configuration
	-- (EDD-1, maintainer decision 2026-11-12).
	local function apply_global_scope(mode)
		local GlobalScope = require("settings.engine.scope.global_scope")
		-- The layout category settles once the session holds its layout, after a
		-- child answers: the outcome is shown from the continuation.
		return GlobalScope.apply(mode, GlobalScope.participants(ctx), function(committed, report)
			-- The refusal names its typed failure point, as the Windows reset does:
			-- the generic « could not be saved, it has been reverted » claimed a
			-- revert for a pending rollback or finalization, where none took place.
			if not committed then
				local title, message = require("settings.engine.publication.reset_failure").message(report, i18n_safe)
				show_error(message, title)
			end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end)
	end

	-- Every row is `type = "command"` in the manifest, and so is the separator
	-- between them: labels, order and spacing declared once, with this driver
	-- supplying only what each row does.
	local Transfer = require("metrics.engine.transfer.host")
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.commands = {
		-- Every category through its own scope owner, hotstrings included: the
		-- recommended hotstrings, never the neutral state where every catalogue is
		-- off, and that neutral state for the clear.
		[require("settings._generated.keys").COMMAND.SCOPE_RESTORE] = function() return apply_global_scope("recommended") end,
		[require("settings._generated.keys").COMMAND.SCOPE_CLEAR] = function() return apply_global_scope("clear") end,
		-- The cleanup needs no daemon state: it reads config.toml itself and
		-- opens the shared review page through the driver's WebView owner.
		[require("settings._generated.keys").COMMAND.CLEAN_UNUSED_KEYS] = function()
			local ok_cleanup, Cleanup = pcall(require, "settings.ui.menu.unused_keys_cleanup")
			if not ok_cleanup or type(Cleanup) ~= "table" then
				Logger.error(LOG, "Unused-settings cleanup is unavailable: %s.", tostring(Cleanup))
				show_error(_fill(i18n_safe("dialog.unused_keys.failed"), "{1}",
					i18n_safe("dialog.unused_keys.reason.unreadable")),
					i18n_safe("dialog.unused_keys.title"))
				return
			end
			return Cleanup.run_from_menu()
		end,
		-- The folders editor, as on the other two drivers. This row used to open
		-- the hotstrings folder in the file manager, a second meaning for one
		-- label.
		[require("settings._generated.keys").COMMAND.CONFIG_FOLDER] = function()
			if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
				Logger.error(LOG, "No webview manager — the folders editor cannot open.")
				return
			end
			ctx.webview.show("paths_editor")
		end,
		[require("settings._generated.keys").COMMAND.SETUP_WIZARD] = call_ctx("on_show_setup_wizard"),
		-- Self-contained: the shared edit flow reads and writes its own setting.
		[require("settings._generated.keys").COMMAND.PROXY_OVERRIDE] = function() require("core.network.proxy_override").run() end,
		[require("settings._generated.keys").COMMAND.NETWORK_CONNECTIONS] = function()
			local url = require("updater.engine.manager").network_document_url()
			local Shell = require("core.process.adapters.shell_runner")
			if not Shell.has_command("xdg-open") then
				Logger.error(LOG, "No xdg-open: the list of network connections is at %s.", url)
				show_error(url, i18n_safe("menu.configuration.network_connections"))
				return
			end
			Logger.info(LOG, "Opening the list of network connections: %s", url)
			local SystemCommands = require("core.process.engine.system_commands")
			if Shell.run(SystemCommands.path("xdg-open") .. " " .. Shell.quote(url) .. " >/dev/null 2>&1 &") ~= true then
				Logger.error(LOG, "xdg-open could not be started for %s.", url)
				show_error(url, i18n_safe("menu.configuration.network_connections"))
			end
		end,
		[require("settings._generated.keys").LEAF.CONFIRM_QUIT] = call_ctx("on_toggle_confirm_quit"),
		[COMMAND.BACKUP_SAVE] = Transfer.backup_command("save"),
		[COMMAND.BACKUP_RESTORE] = Transfer.backup_command("restore"),
		[COMMAND.BACKUP_COPY] = Transfer.backup_command("keep_copy"),
	}

	render_ctx.state_getters = {
		confirm_quit_enabled = function()
			return require("core.lifecycle.engine.shutdown.quit_confirmation").get()
		end,
		daily_copy_enabled = Transfer.keeps_copy,
		keystats_enabled = function() return ctx.keystats ~= nil and ctx.keystats.is_enabled() == true end,
	}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	-- The reading choices of the windows: each row's command and its tick come
	-- from the choice's shared owner (core/ui/engine/webview/reading_preferences.lua).
	for _, command in ipairs({ COMMAND.READING_FONT, COMMAND.READING_SPACING }) do
		local preference = require("core.ui.engine.webview.reading_preferences").for_command(command)
		render_ctx.commands[command] = function(value)
			if type(ctx.on_set_reading_preference) ~= "function" then
				Logger.error(LOG, "Configuration: ctx.on_set_reading_preference is absent — the row does nothing.")
				return false
			end
			if ctx.on_set_reading_preference(preference.module, value) ~= true then return false end
			-- The open windows take the saved choice at once; the next ones are
			-- built with it (webkit_host.lua).
			if type(ctx.webview) == "table" and type(ctx.webview.push_reading_preferences) == "function" then
				ctx.webview.push_reading_preferences()
			end
			return true
		end
		render_ctx.state_getters[preference.path] = function() return require(preference.module).get() end
	end
	-- Configuration has no group: the « Anti-veille » submenu moved to the
	-- Shortcuts menu on 2026-12-20 (maintainer).
	local rows = ManifestMenu.build("configuration_menu", "Configuration", nil, nil, render_ctx)
	if not configuration_dense(rows, true) then return nil end
	local current_root, current_top, current_section, current_parent = configuration_source(ManifestMenu, "linux")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not configuration_parent_unchanged(parent, fields) then return nil end
	return ManifestMenu.group_row("top_level", "configuration", rows, render_ctx.state_getters)
end

M.build = _build_configuration

return M
