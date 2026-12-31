--- metrics/ui/menu/metrics.lua

--- ==============================================================================
--- MODULE: Linux Menu Metrics Submenu
--- DESCRIPTION:
--- Builds the tray's Metrics submenu from the shared manifest section:
--- collection suspend and reset, the statistics windows and the legacy-data
--- migration rows.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ParentSource = require("menu.engine.frames.parent_source")
local Minutes = require("metrics.engine.minutes")
local TextPrompt = require("core.ui.ui.text_prompt")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local plain_markup = require("menu.ui.builder.dialogs").plain_markup
local show_error = require("menu.ui.builder.dialogs").show_error

local LOG = "metrics.ui.menu.metrics"

--- Builds the metrics/keystats submenu.
--- Reports the at-rest migration and offers to stop it.
--- Sealing a year of stored rows after an update takes minutes, and without this
--- entry the menu would not say why the computer works.
---
--- PROVIDER data — the `metrics_migration` list declares the slot and the shared
--- renderer draws the row. A `list` and not a `command`, because the label IS the
--- progress: "n / total", which no static declaration can spell.
--- @param k table The keystats module.
--- @return table One provider row.
local function _migration_row(k)
	if type(k.get_migration_progress) ~= "function" then
		local rows = ManifestMenu.template_rows("metrics_migration_unavailable_rows")
		return rows and rows[1] or nil
	end
	local progress = k.get_migration_progress()
	if not progress.running then
		local rows = ManifestMenu.template_rows("metrics_migration_idle_rows")
		return rows and rows[1] or nil
	end
	return {
		label = string.format(i18n_safe("menu.metrics.migration_progress"),
			progress.scanned, progress.total),
		action = function()
			if type(k.cancel_migration) == "function" then k.cancel_migration() end
		end,
	}
end

--- The metrics this session cannot measure, one inert row each with its reason.
--- PROVIDER data for the `metrics_availability` list: a label naming the metric
--- and why, so an empty dashboard column reads as unmeasured, not as zero.
--- @param k table The keystats module.
--- @return table rows Possibly empty.
local function _availability_rows(k)
	local rows = {}
	local function add(name_key, availability)
		if type(availability) == "table" and availability.measured == false then
			-- The reason is the row's tooltip, which the Linux tray draws below the
			-- row: inline it made rows of 120 columns and more, cut by the panel.
			rows[#rows + 1] = {
				label = string.format(i18n_safe("menu.metrics.not_measured"), i18n_safe(name_key)),
				tooltip = i18n_safe(assert(availability.reason, "an unmeasured metric names its reason")),
				disabled = true,
			}
		end
	end
	if type(k.pointer_distance_availability) == "function" then
		add("menu.metrics.pointer_distance", k.pointer_distance_availability())
	end
	if type(k.tap_click_availability) == "function" then
		add("menu.metrics.touchpad_taps", k.tap_click_availability())
	end
	local ok, SystemMetrics = pcall(require, "metrics.engine.system.metrics")
	if ok and type(SystemMetrics.space_change_availability) == "function" then
		add("menu.metrics.space_changes", SystemMetrics.space_change_availability())
	end
	local loaded, TopologyMetrics = pcall(require, "metrics.engine.system.topology_metrics")
	if loaded and type(TopologyMetrics.window_topology_availability) == "function" then
		add("menu.metrics.window_topology", TopologyMetrics.window_topology_availability())
	end
	return rows
end

--- Renders the rows of the metrics submenu that the manifest describes.
---
--- Defined BEFORE its caller: a `local function` is not hoisted, so calling it
--- above its definition would bind the nil global
--- (project-lua-closure-before-local-nil-global).
--- @param ctx table Menu context; ctx.webview opens the two metrics windows.
--- @param k table The keystats module.
--- @return table Menu rows, empty when the renderer could not be bound.
local function _manifest_metrics_rows(ctx, k)
	if not ManifestMenu then
		Logger.warn(LOG, "Manifest renderer unavailable — the metrics submenu loses its declared rows.")
		return {}
	end

	--- Reads one flag out of the keystats's privacy state.
	--- @param key string
	--- @return function
	local function privacy(key)
		return function()
			if type(k.get_privacy_state) ~= "function" then return false end
			return k.get_privacy_state()[key] == true
		end
	end

	--- The floating WPM pill, loaded lazily so a driver whose GTK surface is
	--- missing still builds its menu — the row then reports the widget as off,
	--- which is what it is.
	--- @return table|nil
	local function wpm_widget()
		local ok, widget = pcall(require, "metrics.ui.wpm.widget")
		return ok and widget or nil
	end


	-- The canonical state keys the manifest's disabled_when / checked_when arrays
	-- name. A key declared there with no getter here is an ERROR in the renderer,
	-- not a silent always-enabled row — which is the whole point of resolving them
	-- declaratively instead of re-deriving the condition at each call site.
	local getters = {
		keystats_enabled      = function() return type(k.is_enabled) == "function" and k.is_enabled() end,
		metrics_filter_private = privacy(require("settings.engine.keys").LEAF.PRIVATE_FILTER_ENABLED),
		metrics_filter_secure  = privacy(require("settings.engine.keys").LEAF.SECURE_FILTER_ENABLED),
		metrics_filter_sysauth = privacy(require("settings.engine.keys").LEAF.SYSTEM_AUTH_FILTER_ENABLED),
		-- The manifest gates the color row on the widget being visible: choosing
		-- how to color something that is not on screen is a control with no
		-- subject. Without this getter the resolver logs an error and falls back to
		-- the safe answer, so the row would be permanently grayed — right by
		-- accident, and wrong the moment the widget is shown.
		wpm_widget_visible     = function()
			local widget = wpm_widget()
			return widget ~= nil and widget.is_running()
		end,
		metrics_widget_colors  = function()
			local widget = wpm_widget()
			return widget ~= nil and widget.uses_source_colors()
		end,
		metrics_widget_graph   = function()
			local widget = wpm_widget()
			return widget ~= nil and widget.uses_graph()
		end,
		-- Placing the widget by hand: the running widget's own runtime state.
		wpm_widget_editing     = function()
			local widget = wpm_widget()
			return widget ~= nil and type(widget.is_editing) == "function" and widget.is_editing() == true
		end,
		-- The tray readout: the Linux counterpart of the macOS menu bar one.
		metrics_menubar_wpm    = function()
			local ok, readout = pcall(require, "metrics.ui.wpm.tray_readout")
			return ok and readout.is_running() or false
		end,
		metrics_menubar_colors = function()
			local ok, readout = pcall(require, "metrics.ui.wpm.tray_readout")
			return ok and readout.uses_source_colors() or false
		end,
		wpm_menubar_visible    = function()
			local ok, readout = pcall(require, "metrics.ui.wpm.tray_readout")
			return ok and readout.is_running() or false
		end,
	}

	--- Opens one of the two metrics windows through the webview manager.
	--- @param app string Window id, e.g. "metrics_typing".
	--- @return function
	local function open_window(app)
		return function()
			if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
				Logger.error(LOG, "No webview manager in the menu context — cannot open '%s'.", app)
				return
			end
			ctx.webview.show(app)
		end
	end

	--- Flips one privacy flag.
	--- @param key string Privacy-state key.
	--- @param setter function|nil
	--- @return function
	local function toggle(key, setter)
		return function()
			if type(setter) ~= "function" then
				Logger.error(LOG, "No setter for privacy flag '%s' — the row does nothing.", key)
				return
			end
			local result = setter(not privacy(key)())
			-- Re-read the owner after either outcome; never publish an optimistic tick.
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			return result
		end
	end


	local function cmd_wpm_widget()
		local widget = wpm_widget()
		if not widget then
			Logger.error(LOG, "No WPM widget module — the row cannot toggle anything.")
			return false
		end
		local changed
		if widget.is_running() then
			changed = widget.stop()
		else
			changed = widget.start()
		end
		if changed == true and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return changed == true
	end

	local function cmd_widget_colors()
		local widget = wpm_widget()
		if not widget then
			Logger.error(LOG, "No WPM widget module — colors cannot change.")
			return false
		end
		local changed = widget.set_use_source_colors(not widget.uses_source_colors())
		if changed == true and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return changed == true
	end

	local function cmd_include_realtime()
		local widget = wpm_widget()
		if not widget then
			Logger.error(LOG, "No WPM widget module — graph cannot change.")
			return false
		end
		local changed = widget.set_graph(not widget.uses_graph())
		if changed == true and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return changed == true
	end

	local handlers = {}

	-- The declarative rows read their state and their behavior off the context:
	-- `state_getters` answers the manifest's checked_when / disabled_when keys,
	-- `commands` answers its `command` (defaulting to the row id). Passing them
	-- on a COPY of ctx keeps the caller's table untouched — the same ctx is
	-- handed to every other submenu builder in this file.
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	-- The restore alone: the maintainer retired the Metrics clear on 2026-09-30.
	-- The Configuration clear still composes the metrics scope owner.
	local function restore_metrics_scope()
		-- Runs while paused: a pause stops typing, not configuration (EDD-1).
		local committed = require("metrics.engine.scope").apply("recommended")
		if committed == true and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return committed
	end
	local TransferHost = require("metrics.engine.transfer.host")
	TransferHost.set_on_changed(ctx.on_menu_changed)
	--- One vault row: the service is built when a row is used, not with the menu.
	local function vault(name)
		return function() TransferHost.service().commands[name]() end
	end
	getters[require("settings.engine.keys").KEY.METRICS_IDLE_MINUTES] = function()
		return Minutes.get(require("settings.engine.keys").LEAF.IDLE_MINUTES)
	end
	render_ctx.state_getters = getters
	-- The category switch, the submenu's first row: appindicator binds item.fn
	-- only on a row with no submenu, so the parent cannot carry it.
	local function toggle_collection()
		if type(k.set_enabled) ~= "function" or type(k.is_enabled) ~= "function" then
			Logger.error(LOG, "The keystats exposes no set_enabled — the gate does nothing.")
			return false
		end
		local read, enabled = pcall(k.is_enabled)
		if not read or type(enabled) ~= "boolean" then return false end
		local saved = k.set_enabled(not enabled)
		if saved ~= true then
			Logger.error(LOG, "Metrics collection setting could not be saved.")
			show_error(i18n_safe("dialog.personal_info.save_failed_title"), i18n_safe("common.error_title"))
			return false
		end
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return true
	end

	-- This driver answers these in its log rather than in a window; the other
	-- two open a metrics WINDOW for the same figures. Declared rows since
	-- 2026-08-06, so the manifest can describe a driver-specific row rather than
	-- the driver keeping it to itself.
	local function reset_wpm_position()
		local widget = wpm_widget()
		if not widget then
			Logger.error(LOG, "No WPM widget module — its place cannot be reset.")
			return
		end
		widget.reset_position()
	end

	-- The same row starts and ends placing the widget by hand; the done button
	-- drawn on the widget ends it too.
	local function toggle_wpm_editing()
		local widget = wpm_widget()
		if not widget then
			Logger.error(LOG, "No WPM widget module — it cannot be placed by hand.")
			return false
		end
		local changed = widget.set_editing(not widget.is_editing())
		if changed and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return changed
	end

	local function toggle_tray_readout()
		local ok, readout = pcall(require, "metrics.ui.wpm.tray_readout")
		if not ok then
			Logger.error(LOG, "No WPM tray readout module — the row cannot toggle anything.")
			return
		end
		local changed = readout.is_running() and readout.stop() or readout.start()
		if changed and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end

	local function toggle_tray_readout_colors()
		local ok, readout = pcall(require, "metrics.ui.wpm.tray_readout")
		if not ok then return end
		local changed = readout.set_use_source_colors(not readout.uses_source_colors())
		if changed and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end

	-- This driver's ports; the command ids they answer are wired once, in
	-- common/metrics/engine/view/menu_commands.lua. `command` rows since
	-- 2026-08-07: the label and the graying are the manifest's, so this driver
	-- supplies only the window each one opens; the `check` rows' label and tick
	-- are the manifest's too, so this supplies only the toggle.
	local Leaf = require("settings.engine.keys").LEAF
	local wpm_widget_port = {
		toggle = cmd_wpm_widget,
		toggle_colors = cmd_widget_colors,
		toggle_graph = cmd_include_realtime,
		reset_position = reset_wpm_position,
		toggle_editing = toggle_wpm_editing,
	}
	local filter_port = {
		private = toggle(Leaf.PRIVATE_FILTER_ENABLED, k.set_private_filter_enabled),
		secure = toggle(Leaf.SECURE_FILTER_ENABLED, k.set_secure_filter_enabled),
		sysauth = toggle(Leaf.SYSTEM_AUTH_FILTER_ENABLED, k.set_system_auth_filter_enabled),
	}
	render_ctx.commands = require("metrics.engine.view.menu_commands").build({
		collection = { toggle = toggle_collection },
		scope = { restore = restore_metrics_scope },
		vault = { show_code = vault("show_code"), transfer = vault("transfer"), import = vault("import"),
			backup = vault("backup") },
		filters = filter_port,
		windows = { typing = open_window("metrics_typing"), apps = open_window("metrics_apps") },
		idle = { choose = function(minutes)
			local stored = Minutes.set(Leaf.IDLE_MINUTES, minutes)
			if stored and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			return stored
		end },
		wpm_widget = wpm_widget_port,
		wpm_readout = { toggle = toggle_tray_readout, toggle_colors = toggle_tray_readout_colors },
	})

	-- The migration readout, as the one row a `list` provider returns: its label
	-- is the progress itself.
	local providers = {
		[require("settings.engine.keys").COMMAND.VAULT_NOTICE] = function()
			return TransferHost.notice_rows(function(commands, getters)
				return ManifestMenu.template_rows("metrics_vault_notice_rows", commands, getters)
			end)
		end,
		["metrics_migration"] = function() return { _migration_row(k) } end,
		["metrics_availability"] = function() return _availability_rows(k) end,
		-- The applications whose typing is never recorded: the same submenu the
		-- other two drivers draw, over this driver's own keystats list.
		["exclude_apps"] = function()
			local AppRows = require("apps.ui.menu.exclusion_rows")
			local count = #k.get_disabled_apps()
			-- The add-application prompt's caption, not a row label.
			local prompt_title = i18n_safe("menu.metrics.exclude_apps")
			return { {
				label = AppRows.caption(count),
				-- The manifest's own rule, as on macOS and Windows
				disabled = ManifestMenu.resolve_disabled_when("metrics_menu", "exclude_apps", getters),
				items = AppRows.rows({
					get = k.get_disabled_apps,
					set = k.set_disabled_apps,
					current = k.last_app,
					prompt = function(title, text, initial, hidden, choices, on_answer)
						return TextPrompt.ask_async(title, plain_markup(text), initial, hidden, choices, on_answer)
					end,
					title = prompt_title,
					changed = function()
						if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					end,
				}),
			} }
		end,
	}

	return ManifestMenu.build("metrics_menu", "Metrics", handlers, nil, render_ctx, providers)
end

--- Builds the metrics submenu, with the rows the manifest describes rendered by
--- the shared renderer and the rest appended after.
---
--- THE FIRST SUBMENU ON THIS DRIVER TO READ THE MANIFEST. Until 2026-08-04 Linux
--- opened `menu_manifest.json` nowhere at all — the top-level parity gate had to
--- parse this file's `_build_*` calls to compare the two, which is how `kanata`,
--- `updates` and `apps` were found built here and undescribed there.
---
--- Six rows now come from the manifest, with their `disabled_when` and
--- `checked_when` predicates resolved declaratively rather than re-derived here.
--- Seven others were removed from this driver's projection in the same pass,
--- because they configure features the FEATURE manifest already declares
--- elsewhere: the WPM widget (it has since come back, see metrics/ui/wpm),
--- the two metrics-window shortcuts, and the app-exclusion list, for which this
--- driver's keystats exposes no setter. A row that cannot be rendered is a
--- promise the manifest makes on this driver's behalf and the driver breaks.
---
--- What stays hand-built below is what the manifest does not describe on any
--- driver: this driver's own session-stats, WPM and per-app readouts, the
--- encryption-migration status, and suspend/reset.
--- @param ctx table Menu context.
--- @return table One menu entry with its submenu.
--- Delegates the raw dense-array check to the shared section admission.
--- @param value table Source array.
--- @param records boolean Whether its values must be plain records.
--- @return boolean
local function metrics_dense(value, records)
	return ParentSource.dense(value, records)
end

--- Delegates the actual Metrics source admission to the shared section admission.
--- @param renderer table|nil Actual manifest renderer.
--- @param platform string Native platform token.
--- @return table|nil root, table|nil top, table|nil children, table|nil parent, table|nil fields
local function metrics_source(renderer, platform)
	return ParentSource.read(renderer, platform, "metrics")
end

--- Delegates the direct parent recheck to the shared section admission.
--- @param parent table Actual direct source row.
--- @param fields table Captured raw field references and scalar values.
--- @return boolean
local function metrics_parent_unchanged(parent, fields)
	return ParentSource.unchanged(parent, fields)
end


local function _build_metrics(ctx)
	local root, top, section, parent, fields = metrics_source(ManifestMenu, "linux")
	if root == nil then return nil end
	local k = ctx.keystats
	if type(k) ~= "table" then
		local status_rows = ManifestMenu and ManifestMenu.template_rows("linux_metrics_absent_rows", {}, {}, {})
		if not status_rows then return nil end
		local items = ManifestMenu.render_rows(status_rows, "linux_metrics_absent_rows")
		if not metrics_dense(items, true) then return nil end
		local current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "linux")
		if not rawequal(root, current_root) or not rawequal(top, current_top)
			or not rawequal(section, current_section) or not rawequal(parent, current_parent)
			or not metrics_parent_unchanged(parent, fields) then return nil end
		local projected = ManifestMenu.group_row("top_level", "metrics", items, { keystats_enabled = function() return nil end })
		current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "linux")
		if not rawequal(root, current_root) or not rawequal(top, current_top)
			or not rawequal(section, current_section) or not rawequal(parent, current_parent)
			or not metrics_parent_unchanged(parent, fields) then return nil end
		return projected
	end

	local items = _manifest_metrics_rows(ctx, k)

	-- The collection gate and the migration readout are both the manifest's now —
	-- the gate as the `toggle` row every driver's metrics menu declares, the
	-- readout as a `list`, because its label IS the progress and no static
	-- declaration can spell "n / total".
	local on = type(k.is_enabled) == "function" and k.is_enabled() == true
	if not metrics_dense(items, true) then return nil end
	local current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "linux")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not metrics_parent_unchanged(parent, fields) then return nil end
	local projected = ManifestMenu.group_row("top_level", "metrics", items, { keystats_enabled = function() return on end })
	current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "linux")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not metrics_parent_unchanged(parent, fields) then return nil end
	return projected
end

M.build = _build_metrics

return M
