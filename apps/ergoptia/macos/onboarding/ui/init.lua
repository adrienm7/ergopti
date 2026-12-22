--- onboarding/ui/init.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard
--- DESCRIPTION:
--- Hosts the shared first-run wizard (_shared/ui/onboarding) on macOS: one
--- opt-in page per configuration scope after the language and folder steps.
---
--- FEATURES & RATIONALE:
--- 1. Consistent UI: Uses the same webview + usercontent bridge pattern as all
---    other Ergopti panels — one coherent design language throughout the app.
--- 2. Live Locale Switch: Selecting a language in step 1 triggers a "previewLocale"
---    message; Lua loads the strings and injects them back via applyStrings() so
---    subsequent steps render in the chosen language without a reload.
--- 3. No interpretation: the page answers with manifest paths and values; the
---    shared onboarding_answers contract validates them against the generated
---    catalogue and they reach config.toml in one versioned batch_write, then
---    hs.reload() starts every module from the file. The Tap-Holds page's
---    checked keys go to the remap owner, which imports their recommendation
---    into tap_hold.toml and switches the Tap-Holds on there. A key
---    whose recommended hold enters the navigation layer brings Ergopti's
---    recommended layer along when the folder has no layers.toml of its own.
--- 4. Re-run shows the values in force: the page receives the configured value
---    of every wizard path, for the folder it opens on and for any folder the
---    user picks, the tap-hold keys and switch included, which the remap owner
---    reports from that folder's tap_hold.toml.
--- ==============================================================================

local M = {}
local WebviewResult = require("core.ui.adapters.webview_result")
local NativePath = require("core.fs.engine.native_path")

local i18n         = require("core.i18n.engine.i18n")
local toml_writer  = require("core.text.engine.toml.writer")
local toml_codec   = require("core.text.engine.toml.codec")
local notifications = require("core.ui.engine.notifications")
local Paths        = require("core.fs.engine.paths")
local Logger       = require("core.logger.engine.logger")
local DeferredWork = require("core.timing.engine.deferred_work")
local ManifestReader = require("menu.engine.manifest_reader")
local FileSystem    = require("core.fs.adapters.file_system")
local Answers       = require("onboarding.engine.answers")
local ImportRequest = require("onboarding.engine.import_request")
local Json          = require("core.text.engine.json")
local LOG          = "onboarding"

-- The catalogue platform this host reads and the id the config migration
-- registry knows this driver by.
local CATALOGUE_DRIVER = "macos"
local MIGRATION_DRIVER = "hs"

-- MenuPaths.get() key that resolves <config_dir>/hammerspoon/config.toml.
local CONFIG_TOML_PATH_KEY   = "ConfigTomlPath"

-- Brand-less window title. ui_builder prefixes the product name, and
-- onboarding.welcome.title already carries it (it is the document title).
local WINDOW_TITLE_KEY       = "onboarding.window_title"

-- Delay between the success notification and the reload that applies it.
local RELOAD_DELAY_SEC = 1.5

-- How long the running bridge may take to answer the tap-hold import before
-- the wizard reloads without its answer: its deployment waits on the remap
-- guardian (20 s at most to register) and the lease, never on the user.
local TAP_HOLD_IMPORT_TIMEOUT_SEC = 30
-- How long the reload waits for the live number-row rebuild of a stored order.
local NUMBER_ROW_APPLY_TIMEOUT_SEC = 20

-- Path to config.toml — set by M.run() before the wizard opens
local _config_path  = nil
local _config_path_unresolved = false

-- The generated catalogue of this driver, loaded by the first run.

-- Publication custody survives native view disposal and wizard reruns.
local _publication = nil

local function publication_owner()
	if not _publication then
		local native_write, native_read = toml_writer.batch_write, FileSystem.read_with_status
		_publication = require("onboarding.engine.publication").new({
			files = FileSystem, write = native_write, current = function()
				return rawequal(package.loaded["onboarding.ui"], M)
					and rawequal(package.loaded["core.text.engine.toml.writer"], toml_writer)
					and rawequal(package.loaded["core.fs.adapters.file_system"], FileSystem)
					and toml_writer.batch_write == native_write and FileSystem.read_with_status == native_read
			end,
		})
	end
	return _publication
end

-- Keeps each tap-hold import's backup of tap_hold.toml unique.
local _backup_sequence = 0

-- WebView + usercontent bridge state (singleton)
local _webview      = nil
local _usercontent  = nil
local _closing_webview = nil
local _focus_owner = nil
-- The language chosen on the wizard's first step. The running script keeps its
-- own until Finish commits it, as on Windows (_ob_locale) and Linux: a wizard
-- closed before Finish leaves the menus in the saved language.
local _selected_locale = nil

-- Absolute path to the assets folder. The onboarding frontend (index.html,
-- script.js, style.css) lives in the cross-driver _shared/ui/ tree so the
-- Windows driver can consume the same files via its WebView2 host; resolve it
-- through Paths.shared (mirrors changelog / download_window / model_browser).
local ASSETS_DIR = (Paths.shared("ui/onboarding") or "") .. "/"





-- ==========================================
-- ==========================================
-- ======= 1/ Locale string injection =======
-- ==========================================
-- ==========================================

--- Checks the exact window authority captured before external work.
local function publication_is_current(owner, view)
	return owner ~= nil and _focus_owner == owner and view ~= nil and _webview == view
end

--- Publishes one payload without treating native admission as execution success.
--- @param owner table Captured wizard owner.
--- @param view userdata|table Captured native window.
--- @param method string Fixed frontend function name.
--- @param payload table|string Frontend payload, never included in diagnostics.
--- @param config_path string|nil Captured configuration source, absent for unrelated publications.
local function submit_data(owner, view, method, payload, config_path)
	local function current()
		return publication_is_current(owner, view) and (config_path == nil or _config_path == config_path)
	end
	if not current() then return false end
	owner.javascript_failures = owner.javascript_failures or {}
	local function report(category)
		if not current() then return end
		local key = method .. ":" .. category
		if owner.javascript_failures[key] then return end
		owner.javascript_failures[key] = true
		Logger.error(LOG, "Onboarding JavaScript %s (%s; content withheld; repeats suppressed).", category, method)
	end
	-- The shared codec preserves the wizard's map-shaped current values:
	-- LuaSkin would encode an empty Lua map as [], violating the page contract.
	-- It also accepts the folder picker's scalar string without an array wrapper.
	local encoded, json = pcall(Json.encode, payload)
	local arguments = encoded and type(json) == "string" and json or nil
	if not arguments or arguments:match("^%s*$") then report("encoding failed"); return false end
	if not current() then return false end
	local admitted, settled, pending, failed = false, false, nil, false
	local function complete(_, script_error)
		if settled then return end
		if not admitted then pending = pending or { error = script_error }; return end
		settled = true
		if not current() then return end
		if WebviewResult.is_error(script_error) then failed = true; report("execution failed"); return end
		Logger.debug(LOG, "Onboarding JavaScript completed (%s).", method)
	end
	local ok, candidate = pcall(function()
		if not current() then return nil end
		return view:evaluateJavaScript("window." .. method .. "(" .. arguments .. ")", complete)
	end)
	if not ok or candidate ~= view then
		settled = true
		report(ok and "submission refused" or "submission raised")
		return false
	end
	admitted = true
	if pending then complete(nil, pending.error) end
	return not failed and current(), admitted
end

--- Retitles the native window. WKWebView never mirrors document.title onto the
--- NSWindow, so a live language switch left the title in the opening locale.
--- @param owner table Captured wizard owner.
--- @param view userdata|table Captured native window.
--- @param title string Brand-less, already-translated title.
--- @return boolean applied
local function retitle(owner, view, title)
	if not publication_is_current(owner, view) then return false end
	local ok_ui, ui_builder = pcall(require, "core.ui.ui.builder")
	if not ok_ui or type(ui_builder) ~= "table" or type(ui_builder.set_window_title) ~= "function" then
		Logger.error(LOG, "Onboarding window title cannot follow the locale; ui_builder is unavailable.")
		return false
	end
	return ui_builder.set_window_title(view, title)
end

--- Metrics store path for the folder typed on the config step, from the same
--- rule the keystats uses to place the store. An empty field keeps the current
--- folder, because commit() persists no override for it.
--- @param config_dir string|nil Folder from the wizard field.
--- @return string Absolute metrics directory.
function M._metrics_path_for(config_dir)
	local ConfigPaths = require("settings.engine.paths")
	local dir = (type(config_dir) == "string" and config_dir ~= "") and config_dir
		or ConfigPaths.get_config_dir()
	return ConfigPaths.metrics_dir(dir)
end

--- Reads one shipped data file of the shared tree, through the read-only
--- accessor every module uses for shipped data (configuration goes through
--- read_with_status).
--- @param relative string Path under _shared/.
--- @return string|nil content
--- @return string|nil detail Why the file could not be read.
local function read_shared(relative)
	local path = Paths.shared(relative)
	local content = FileSystem.read(path)
	if type(content) ~= "string" then return nil, tostring(path) .. " is unreadable" end
	return content
end

--- The wizard catalogue of this driver, read once from the generated file.
--- Raises when the file is missing or malformed: the wizard cannot ask or
--- validate anything without it.
--- @return table index From onboarding_answers.load.
local catalogue = Answers.catalogue_loader(read_shared, CATALOGUE_DRIVER)

--- The complete string table of a locale, filled, or nil (logged): the page
--- resolves every label the catalogue names, so no hand-kept subset can drop one.
local locale_strings = require("onboarding.engine.locale_strings").reader(read_shared, LOG)

--- The language the wizard speaks: the one chosen on its first step, else the
--- running script's.
--- @return string
local function wizard_locale()
	return _selected_locale or i18n.get_locale()
end

--- A host string in the wizard's language, read from that locale file without
--- switching the running script; the running lookup answers when it fails.
--- @param key string Locale key.
--- @return string
local function wizard_text(key)
	if _selected_locale ~= nil and _selected_locale ~= i18n.get_locale() then
		local strings = locale_strings(_selected_locale)
		local text = strings and strings[key]
		if type(text) == "string" and text ~= "" then return text end
	end
	return i18n.get(key)
end

--- Whether a locale code is one this build ships.
--- @param code any
--- @return boolean
local function known_locale(code)
	if type(code) ~= "string" then return false end
	for _, entry in ipairs(require("_generated.locale_table")) do
		if entry.code == code then return true end
	end
	return false
end

--- The configured value of every wizard path of a decoded config.toml. The
--- wizard reads the file on a re-run, so the unused-key cleanup marks what it
--- takes through the same projection.
--- @param decoded table Decoded config.toml.
--- @param mark function|nil mark(...segments) for each key present and read.
--- @return table values `{ [path] = value }`.
function M.config_values(decoded, mark)
	return Answers.current_values(catalogue(), decoded, mark)
end

--- The tap_hold.toml beside a config.toml: the remap settings of the
--- same configuration folder, named as the path resolver names them.
--- @param config_path string Absolute config.toml path.
--- @return string
local function remap_settings_beside(config_path)
	local name = NativePath.basename(require("settings.engine.paths").get("TapHoldConfigPath"))
	local folder = type(config_path) == "string" and NativePath.dirname(config_path) or nil
	assert(name and folder, "no remap settings file beside " .. tostring(config_path))
	return folder .. "/" .. name
end

--- The wizard values of the tap-hold keys and switch the remap owner reports
--- beside a config.toml: a configured key is shown as kept, never imported over.
--- @param config_path string Absolute config.toml path.
--- @param is_current function|nil Captured import authority.
--- @return table|nil values nil when the remap settings cannot be read.
local function tap_hold_values(config_path, is_current)
	local ok, report, err = pcall(function()
		return require("keyboard.engine").recommended_key_report(remap_settings_beside(config_path))
	end)
	if is_current and not is_current() then return nil end
	if not ok or type(report) ~= "table" then
		Logger.error(LOG, "The tap-hold keys in force could not be read: %s.", tostring(ok and err or report))
		return nil
	end
	return Answers.tap_hold_values(catalogue(), report)
end

--- Adds the tap-hold values beside a config.toml to its configured values.
--- @param values table Values of config.toml, completed in place.
--- @param config_path string Absolute config.toml path.
--- @param is_current function|nil Captured import authority.
--- @return table|nil values nil when the remap settings cannot be read.
local function with_tap_hold_values(values, config_path, is_current)
	local tap_holds = tap_hold_values(config_path, is_current)
	if not tap_holds then return nil end
	for path, value in pairs(tap_holds) do values[path] = value end
	return values
end

--- The configured value of every wizard path in a config file and in the
--- remap settings beside it.
--- @param path string Absolute config.toml path.
--- @return table|nil values Empty for absent files, nil when one is unreadable.
local function current_values(path)
	local content, status = FileSystem.read_with_status(path)
	if status == "absent" then return with_tap_hold_values({}, path) end
	if status ~= "ok" or type(content) ~= "string" then
		Logger.error(LOG, "The configuration in force could not be read (%s).", tostring(status))
		return nil
	end
	local decoded_ok, decoded = pcall(toml_codec.decode, content)
	if not decoded_ok or type(decoded) ~= "table" then
		Logger.error(LOG, "The configuration in force could not be decoded.")
		return nil
	end
	return with_tap_hold_values(M.config_values(decoded), path)
end
M._current_values = current_values

--- Loads the strings for a given locale code and injects them into the webview
--- via window.applyStrings(). Used both for the initial render and for the
--- live preview when the user clicks a language row.
--- @param code string Locale code, e.g. "fr".
--- @param owner table Captured wizard owner.
--- @param view userdata|table Captured native window.
local function inject_strings(code, owner, view)
	if not publication_is_current(owner, view) then return end
	local strings = locale_strings(code)
	if not strings then return end
	-- Wrap strings + the locale code together so the JS side can discard
	-- responses that arrived out of order (stale rapid-switch results).
	Logger.debug(LOG, "Injecting strings for locale '%s'…", code)
	submit_data(owner, view, "applyStrings", { locale = code, strings = strings })
	retitle(owner, view, strings[WINDOW_TITLE_KEY] or WINDOW_TITLE_KEY)
end

--- The folder retained by an empty wizard input, from its captured destination.
--- @param config_path string Absolute configuration file path.
--- @return string|nil folder
local function empty_config_folder(config_path)
	local parent = type(config_path) == "string" and NativePath.dirname(config_path) or nil
	local folder = parent and NativePath.directory_prefix(config_path) or nil
	if not folder or folder:sub(1, 1) ~= "/" or folder:find("%z") then return nil end
	-- Native configuration files live under the driver's terminal subdirectory.
	if NativePath.basename(parent) == "hammerspoon" then return NativePath.directory_prefix(parent) end
	return folder
end

--- Sends the initData payload (locale, strings, folders and the values in
--- force) so the first step renders correctly on open.
--- The number-row order capability the page asks, as the Linux bridge answers
--- it: true when a layout of ours types now (the menu's own availability,
--- layouts/engine/emulation/number_row_live.lua), else the locale key of why not.
--- @return boolean|string
function M._number_row_capability()
	local called, available, why = pcall(function() return M._number_row_live().available() end)
	if called and available == true then return true end
	if not called then
		Logger.error(LOG, "The number-row capability could not be read: %s.", tostring(available))
	end
	if called then Logger.debug(LOG, "The wizard greys the number-row order: %s.", tostring(why)) end
	return "platform_reason.number_row_live_no_layout"
end

--- The live number-row owner; a test seam.
function M._number_row_live() return require("layouts.engine.emulation.number_row_live") end

--- The number-row order a batch writes, or nil when it writes none.
--- @param rows table The batch's `{ section, key, value | delete }` rows.
--- @return string|nil order
function M._number_row_order_written(rows)
	for _, row in ipairs(rows or {}) do
		if row.section == "layout" and row.key == require("settings.engine.keys").LEAF.DIRECT_ACCESS_DIGITS and type(row.value) == "string" then
			return row.value
		end
	end
	return nil
end

--- Applies a number-row order the wizard stored to the typing layout, as the
--- menu row does, then runs `done`: a reload started earlier would cut the
--- rebuild short. A refused application keeps the stored choice and still
--- runs `done`, so the rest of the answers apply.
--- @param order string The stored order ("native", "digits", "symbols").
--- @param config_path string The config.toml the answers were written to.
--- @param done function Called once the application has settled.
function M._apply_number_row_then(order, config_path, done)
	-- The edges option is the menu's, kept as config.toml holds it.
	local edges = false
	local content, status = FileSystem.read_with_status(config_path)
	local decoded_ok, decoded = false, nil
	if status == "ok" and type(content) == "string" then decoded_ok, decoded = pcall(toml_codec.decode, content) end
	if decoded_ok and type(decoded) == "table" and type(decoded.layout) == "table" then
		edges = decoded.layout.number_row_reorder_edges == true
	end
	local settled = false
	local function settle()
		if settled then return end
		settled = true
		done()
	end
	if DeferredWork.after(NUMBER_ROW_APPLY_TIMEOUT_SEC, function()
		if not settled then Logger.warn(LOG, "The onboarding number-row rebuild did not answer; the reload goes on.") end
		settle()
	end, "onboarding.number_row") ~= true then
		Logger.error(LOG, "The onboarding number-row rebuild could not be bounded; the reload goes on now.")
		return settle()
	end
	local dispatched, dispatch_err = pcall(M._number_row_live().apply, { order = order, edges = edges },
		function(applied, code)
			if applied then
				Logger.success(LOG, "The onboarding number-row order %s is applied to the typing layout.", order)
			else
				Logger.warn(LOG, "The onboarding number-row order %s is stored, not applied: %s.", order, tostring(code))
			end
			settle()
		end)
	if not dispatched then
		Logger.error(LOG, "The onboarding number-row order could not be applied: %s.", tostring(dispatch_err))
		settle()
	end
end

local function inject_init_data(owner, view, config_path)
	if not publication_is_current(owner, view) then return end

	local current_locale = wizard_locale()
	local strings = locale_strings(current_locale)
	if not strings then return end

	-- Resolve the current + default config directories so the wizard can
	-- pre-fill the input when the driver uses a custom folder.
	local cur_config_dir, default_config_dir = "", ""
	local ok_mp, menu_paths = pcall(require, "settings.ui.menu.paths")
	if ok_mp and menu_paths then
		local ok1, v1 = pcall(menu_paths.get_config_dir)
		if ok1 and type(v1) == "string" then cur_config_dir = v1 end
		if menu_paths.get_default_config_dir then
			local ok2, v2 = pcall(menu_paths.get_default_config_dir)
			if ok2 and type(v2) == "string" then default_config_dir = v2 end
		end
	end

	-- The hotstrings page proposes the layout's own magic key default (ù on
	-- AZERTY, ; on QWERTY, ★ elsewhere), the value an untouched trigger keeps.
	local magic_key_default = require("hotstrings.engine.magic_key_display").layout_default()

	if not publication_is_current(owner, view) or _config_path ~= config_path then return end
	local values = current_values(config_path)
	if not values or not publication_is_current(owner, view) or _config_path ~= config_path then return end
	local empty_config_dir = empty_config_folder(config_path)
	if not empty_config_dir then
		Logger.error(LOG, "Onboarding empty configuration folder unresolved for the captured source.")
		return
	end

	local config_dir = (cur_config_dir ~= default_config_dir) and cur_config_dir or ""
	local resolved, metrics_path = pcall(M._metrics_path_for, config_dir)
	if not resolved then
		Logger.error(LOG, "Onboarding metrics path unresolved: %s.", tostring(metrics_path))
		return
	end

	local import_detected = require("hotstrings.engine.catalogue.import_sources").detected()
	if not publication_is_current(owner, view) or _config_path ~= config_path then return end

	Logger.debug(LOG, "Injecting initData into onboarding webview…")
	local _, admitted = submit_data(owner, view, "initData", {
		platform           = CATALOGUE_DRIVER,
		-- Gesture registration with the system is a Windows host action only. The
		-- number-row order is rebuilt live into the layout of ours typing now.
		capabilities       = {
			gesture_registration = false,
			-- A Unix path is read literally: a trailing space is part of a valid name.
			literal_absolute_paths = true,
			number_row_live = M._number_row_capability(),
		},
		locale             = current_locale,
		strings            = strings,
		-- One locale order for the wizard and every tray language menu.
		locales            = i18n.get_sorted_locales(),
		default_config_dir = default_config_dir,
		-- An empty wizard field retains its captured configuration destination.
		empty_config_dir   = empty_config_dir,
		-- Empty when the folder is the OS default.
		config_dir         = config_dir,
		magic_key_default  = magic_key_default,
		current            = values,
		metrics_path       = metrics_path,
		-- The tools the import step names: existence checks only.
		import_detected    = import_detected,
	}, config_path)
	-- initData resets the page to the current locale; keep the window in step.
	retitle(owner, view, strings[WINDOW_TITLE_KEY] or WINDOW_TITLE_KEY)
	return admitted == true
end


--- Reserves deferred initialization before native scheduling can reenter.
--- Scheduling refusal retains only the exact owner's original-source retry.
--- @param owner table Captured wizard owner.
--- @param label string Deferred work diagnostic label.
--- @return boolean reserved True when deferred work is reserved or already pending.
local function schedule_init_data(owner, label)
	if owner == nil or _focus_owner ~= owner then return false end
	local path = _config_path
	local active = owner.init_delivery
	if active ~= nil then
		if active.path == path then
			active.followup = nil
			owner.init_retry = active
		else
			local followup = { path = path, label = label }
			active.followup = followup
			owner.init_retry = followup
		end
		return true
	end
	local previous = owner.init_request
	if previous ~= nil then
		previous.path = path
		owner.init_retry = previous
		return true
	end
	local request = { path = path, view = _webview }
	owner.init_request = request
	owner.init_retry = request
	local called, committed = pcall(DeferredWork.after, 0.05, function()
		if owner.init_request ~= request then return end
		owner.init_request = nil
		if _config_path ~= request.path or not publication_is_current(owner, request.view) then return end
		owner.init_delivery = request
		local delivered, admitted = pcall(inject_init_data, owner, request.view, request.path)
		if owner.init_delivery == request then owner.init_delivery = nil end
		if not delivered then error(admitted, 0) end
		if admitted == true and owner.init_retry == request
			and _config_path == request.path and publication_is_current(owner, request.view) then
			owner.init_retry = nil
		end
		local followup = request.followup
		if followup ~= nil and owner.init_retry == followup and _config_path == followup.path
			and publication_is_current(owner, request.view) then
			schedule_init_data(owner, followup.label)
		end
	end, label)
	if owner.init_request == request and (not called or committed ~= true) then owner.init_request = nil end
	if not called then error(committed, 0) end
	return committed == true
end




-- ============================================
-- ============================================
-- ======= 2/ Finish and commit =============
-- ============================================
-- ============================================

--- Persists the wizard's selected config directory and requires an explicit
--- acknowledgement from the menu_paths bridge. pcall success is insufficient:
--- the filesystem writer reports ordinary I/O failures by returning false.
--- @param menu_paths table Resolver/UI bridge.
--- @param new_dir string User-selected directory.
--- @return boolean persisted
--- @return string|nil err
function M._persist_config_dir(menu_paths, new_dir)
	if type(menu_paths) ~= "table"
			or type(menu_paths.persist_config_dir_for_wizard) ~= "function" then
		return false, "config path persistence is unavailable"
	end
	local ok, persisted, detail = pcall(menu_paths.persist_config_dir_for_wizard, new_dir)
	if not ok then return false, tostring(persisted) end
	if persisted ~= true then return false, tostring(detail or "write was not confirmed") end
	return true
end

--- Returns the config.toml path the wizard must write to, re-resolved through
--- MenuPaths so a config-dir change made moments earlier is honoured. Pure apart
--- from the injected resolver, so the retarget is testable without a webview.
--- @param menu_paths table The ui.menu.menu_paths module (or a test double).
--- @param fallback string Previously captured path, used only for diagnostics.
--- @return string|nil Absolute path to config.toml, or nil on resolution failure.
function M._resolve_commit_path(menu_paths, fallback)
	if type(menu_paths) ~= "table" or type(menu_paths.get) ~= "function" then
		return nil
	end
	local ok, resolved = pcall(menu_paths.get, CONFIG_TOML_PATH_KEY)
	-- The old capture is no longer authoritative once the folder changed.
	if not ok or type(resolved) ~= "string" or not NativePath.is_absolute(resolved)
		or resolved:find("\0", 1, true) then
		return nil
	end
	if resolved ~= fallback then
		Logger.info(LOG, "Config write retargeted to '%s' (was '%s').", resolved, tostring(fallback))
	end
	return resolved
end

--- Releases a staged or committed native message callback.
--- @param usercontent userdata|table|nil
--- @return boolean released
local function release_usercontent(usercontent)
	if not usercontent then return true end
	if type(usercontent.setCallback) ~= "function" then
		Logger.error(LOG, "Cannot release onboarding usercontent callback.")
		return false
	end
	local ok, err = xpcall(function() usercontent:setCallback(nil) end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Failed to release onboarding usercontent callback: %s.", tostring(err))
		return false
	end
	return true
end

--- Closes the webview cleanly.
--- @return boolean committed
local function close_webview()
	_focus_owner = nil
	local webview = _webview
	local usercontent = _usercontent
	if webview then
		if type(webview.delete) ~= "function" then
			Logger.error(LOG, "Onboarding close refused; owned WebView has no delete method.")
			return false
		end
		_closing_webview = webview
		local ok, err = xpcall(function() webview:delete() end, debug.traceback)
		if _closing_webview == webview then _closing_webview = nil end
		if not ok then
			_webview = webview
			_usercontent = usercontent
			Logger.error(LOG, "Onboarding close did not commit; exact WebView retained: %s.",
				tostring(err))
			return false
		end
		if _webview == webview then _webview = nil end
	end
	if usercontent and _usercontent == usercontent then
		if not release_usercontent(usercontent) then return false end
		_usercontent = nil
	end
	return true
end

--- Closes the wizard and tells the user why nothing was saved.
--- @param title_key string Alert title key.
--- @param body string Localised alert body.
local function fail_commit(title_key, body)
	close_webview()
	require("core.ui.engine.dialog_util").block_alert(wizard_text(title_key), body, wizard_text("onboarding.btn.ok"))
end

--- Versions a config.toml the wizard is about to write: the boot migration
--- ran on the folder the session started with, and the wizard may target
--- another one. A file this build cannot version is refused, never rewritten.
--- @param path string Destination config.toml.
--- @return boolean writable
--- @return string|nil detail
local function prepare_destination(path)
	local ConfigMigrate = require("settings.engine.migration.migrate")
	-- The v22 step moves the tap-hold rows out of the tap_hold.toml beside it.
	local tap_hold_path = (require("core.fs.engine.native_path").directory_prefix(path) or "")
		.. require("tap_hold.engine.shared_file").FILE_NAME
	local result = ConfigMigrate.boot({
		path          = path,
		driver        = MIGRATION_DRIVER,
		registry_path = Paths.shared(ConfigMigrate.REGISTRY_PATH),
		file_adapter  = FileSystem,
		companions    = { [require("tap_hold.engine.shared_file").FILE_NAME] = tap_hold_path },
	})
	if result.read_only then return false, result.detail end
	return true
end

--- Imports the checked tap-hold keys through the remap owner. The running
--- bridge takes them in its settings transaction when it runs the folder the
--- wizard set up; before it starts (the first run), once it stopped, or for a
--- folder the wizard moves the configuration to, the owner saves them to that
--- folder's file, which the reload reads.
--- Either way the owner backs the file up first.
--- @param keys table Key ids of tap_hold_keys.json, at least one.
--- @param moved boolean Whether the wizard moved the configuration folder.
--- @param on_done function Callback fn(ok, detail), called exactly once.
local function import_tap_holds(keys, moved, on_done)
	local ok_remap, Remap = pcall(require, "keyboard.engine")
	if not ok_remap or type(Remap) ~= "table" then
		on_done(false, "the remap owner is unavailable: " .. tostring(Remap))
		return
	end
	local ok_path, path = pcall(require("settings.engine.paths").get, "TapHoldConfigPath")
	if not ok_path then
		on_done(false, "the remap settings file cannot be resolved: " .. tostring(path))
		return
	end
	_backup_sequence = _backup_sequence + 1
	local backup_path = string.format("%s.tap_holds-%d-%d.bak", path, os.time(), _backup_sequence)
	if Remap.is_running() and not moved then
		Remap.import_recommended_keys({ keys = keys, backup_path = backup_path },
			function(ok, reason) on_done(ok == true, reason) end)
		return
	end
	local saved_ok, saved, detail = pcall(Remap.save_recommended_keys,
		{ keys = keys, path = path, backup_path = backup_path })
	on_done(saved_ok and saved == true, saved_ok and detail or saved)
end

--- Creates layers.toml from Ergopti's recommended navigation layer when one of
--- the imported keys' recommended hold enters that layer and the configuration
--- folder has none: without it the key would enter an empty layer, since an
--- absent layers.toml binds no key. An existing file is the user's and stays.
--- @param keys table Key ids of tap_hold_keys.json the wizard imports.
--- @return table|nil import What the nav layer owner imported, nil when nothing was due.
--- @return boolean failed True when the layer was due and could not be written.
local function import_nav_layer(keys)
	local ok, import, failed = pcall(function()
		local NavLayer = require("keyboard.engine.layers.nav_layer")
		if not NavLayer.recommendation_enters_layer(keys, require("keyboard.engine.runtime.defaults").tap_hold) then
			return nil, false
		end
		local imported = NavLayer.import_owned({ config_dir = require("settings.engine.paths").get_config_dir() })
		return imported, imported == nil
	end)
	if not ok then
		Logger.error(LOG, "The recommended navigation layer could not be imported: %s.", tostring(import))
		return nil, true
	end
	return import, failed
end

--- Shows a notice once deferred work runs: never inside the callback of an
--- owner that is still dispatching, such as a Karabiner terminal.
--- @param key string Locale key of the notice.
--- @param after function|nil Work to run once the user dismissed it.
local function deferred_notice(key, after)
	local scheduled = DeferredWork.after(0, function()
		require("core.ui.engine.dialog_util").block_alert(wizard_text("onboarding.error.title"), wizard_text(key),
			wizard_text("onboarding.btn.ok"))
		if after then after() end
	end, "onboarding.notice")
	if scheduled ~= true then
		Logger.error(LOG, "The notice '%s' could not be scheduled.", key)
		if after then after() end
	end
end

--- Reloads Hammerspoon so every module starts from the saved answers. Once the
--- termination coordinator runs, the reload is an owned request: a refusal or
--- an abort tells the user the answers still wait for a reload. Without it no
--- Karabiner lease was taken this session, and the reload wrapper reloads
--- natively, as it does for every caller.
local function reload_applying_answers()
	local TerminationCoordinator = require("core.lifecycle.engine.shutdown.termination_coordinator")
	if TerminationCoordinator.is_initialized() ~= true then
		hs.reload()
		return
	end
	local told = false
	local function reload_still_needed(detail)
		if told then return end
		told = true
		Logger.error(LOG, "The reload that applies the onboarding answers did not run: %s.", tostring(detail))
		deferred_notice("onboarding.error.reload_pending")
	end
	local call_ok, accepted = pcall(TerminationCoordinator.request_reload_owned, "onboarding",
		reload_still_needed)
	-- An accepted reload may already have finalized this environment: nothing
	-- runs after it.
	if not call_ok or accepted ~= true then
		reload_still_needed(call_ok and "the reload request was refused" or accepted)
	end
end

--- Validates the answers, persists the folder and the language, writes every
--- answer to config.toml in one batch, imports the checked tap-hold keys and
--- reloads Hammerspoon.
--- @param answers table The answers object from the JS "finish" message.
local function commit_owned(answers, publication)
	Logger.start(LOG, "Committing the onboarding answers…")

	-- Validate the whole payload before any side effect: a refused answer must
	-- not leave the folder or the language changed behind it.
	local catalogue_ok, index = pcall(catalogue)
	local rows, refusal, tap_hold_keys
	if catalogue_ok then
		rows, refusal = Answers.rows(index, answers.operations, ManifestReader)
		tap_hold_keys = rows and Answers.tap_hold_keys(index, answers.operations, ManifestReader)
	else
		refusal = index
	end
	local import_now, import_refusal = ImportRequest.wanted(answers)
	if not rows or import_now == nil or not known_locale(answers.locale) or type(answers.config_dir) ~= "string" then
		Logger.error(LOG, "Onboarding answers refused: %s.",
			tostring(refusal or import_refusal or "the language or the folder is invalid"))
		fail_commit("onboarding.error.title", wizard_text("onboarding.error.invalid_answers"))
		return
	end

	-- Persist the chosen config dir to paths.toml BEFORE writing
	-- config.toml: the path resolver picks the new location up on the
	-- final reload, so subsequent saves go there straight away. An
	-- empty / unchanged path is a no-op (menu_paths handles the
	-- "drop the override" case internally).
	local previous_config_path = _config_path
	local previous_unresolved = _config_path_unresolved
	local previous_locale = i18n.get_locale()
	-- The folder and the language are published before the destination is
	-- versioned and the answers written. A refused Finish takes both back, so
	-- later saves never target a folder whose answers were not written.
	local published_dir, previous_dir, menu_paths = nil, nil, nil
	local locale_switched, locale_published = false, false
	local function restore_previous_choices()
		local restored = true
		if locale_switched and i18n.get_locale() == answers.locale then
			if locale_published then
				local ok, persisted = pcall(i18n.persist_locale, previous_locale)
				if not ok or persisted ~= true then
					restored = false
					Logger.error(LOG, "The previous language could not be saved again: %s.", tostring(persisted))
				end
			end
			i18n.set_locale_no_reload(previous_locale)
		end
		if published_dir ~= nil then
			local ConfigPaths = require("settings.engine.paths")
			if ConfigPaths.get_config_dir() ~= published_dir then
				-- Something else chose a folder since: that newer choice stands.
				Logger.warn(LOG, "The configuration folder changed during Finish; it is kept.")
			else
				local persisted, persist_err = M._persist_config_dir(menu_paths, previous_dir)
				if not persisted then
					restored = false
					Logger.error(LOG, "The previous configuration folder could not be restored: %s.",
						tostring(persist_err))
				end
			end
		end
		if restored then
			_config_path = previous_config_path
			_config_path_unresolved = previous_unresolved
			Logger.info(LOG, "The refused Finish left the previous folder and language in force.")
		end
	end
	local function fail_published(title_key, body)
		restore_previous_choices()
		fail_commit(title_key, body)
	end
	if answers.config_dir ~= "" then
		_config_path_unresolved = true
		local ok_mp, loaded_menu_paths = pcall(require, "settings.ui.menu.paths")
		menu_paths = ok_mp and loaded_menu_paths or nil
		previous_dir = require("settings.engine.paths").get_config_dir()
		local persisted, persist_err = M._persist_config_dir(menu_paths, answers.config_dir)
		if not persisted then
			Logger.error(LOG, "Failed to persist config dir override: %s.", tostring(persist_err))
			fail_commit("paths_editor.save_failed_title", wizard_text("paths_editor.save_failed"))
			return
		end
		published_dir = require("settings.engine.paths").get_config_dir()
		-- _config_path was captured in M.run() from the config dir as it stood
		-- BEFORE the wizard ran; persistence above moved the resolver. Writing
		-- through the stale path would leave the NEW directory without config.toml,
		-- so should_run() would reopen the wizard with every answer lost.
		local resolved_path = M._resolve_commit_path(menu_paths, _config_path)
		if not resolved_path then
			Logger.error(LOG, "The selected configuration path could not be resolved; onboarding answers were not written.")
			fail_published("paths_editor.save_failed_title", wizard_text("paths_editor.save_failed"))
			return
		end
		_config_path = resolved_path
		_config_path_unresolved = false
	elseif _config_path_unresolved then
		Logger.error(LOG, "The selected configuration folder must be confirmed again; onboarding answers were not written.")
		fail_commit("paths_editor.save_failed_title", wizard_text("onboarding.error.commit_redirect_render"))
		return
	end

	-- Switch to the chosen locale before writing so success messages are translated,
	-- AND persist it to hs.settings so it survives the reload below (the in-memory
	-- set_locale_no_reload alone is wiped by the reload — that lost the language too).
	i18n.set_locale_no_reload(answers.locale)
	locale_switched = answers.locale ~= previous_locale
	local locale_ok, locale_persisted = xpcall(function()
		return i18n.persist_locale(answers.locale)
	end, debug.traceback)
	if not locale_ok or locale_persisted ~= true then
		Logger.error(LOG, "commit: locale persistence failed — %s.",
			tostring(locale_persisted))
		-- The refused language transaction rolled its own storage back.
		fail_published("onboarding.error.title", i18n.get("onboarding.error.locale_persist_failed"))
		return
	end
	locale_published = locale_switched

	local committed, err = Answers.commit({
		index      = index,
		operations = answers.operations,
		manifest   = ManifestReader,
		path       = _config_path,
		prepare    = prepare_destination,
		write      = publication.write,
	})
	if not committed then
		Logger.error(LOG, "commit: the configuration batch failed — %s.", tostring(err))
		-- The batch's refusal is English detail: the log line above keeps it.
		fail_published("onboarding.error.title", i18n.get("onboarding.error.write_failed"))
		return
	end

	Logger.success(LOG, "Onboarding answers committed (%d configuration row(s)).", #rows)
	-- The reloaded driver opens the import dialog. An answer that cannot be
	-- stored (logged) never holds the finished setup back.
	ImportRequest.record(require("core.fs.adapters.storage"), import_now)
	close_webview()

	local function schedule_reload()
		notifications.notify(i18n.get("onboarding.done.title"), i18n.get("onboarding.done.body"))
		if DeferredWork.after(RELOAD_DELAY_SEC, reload_applying_answers, "onboarding.reload") ~= true then
			Logger.error(LOG, "The reload that applies the onboarding answers could not be scheduled.")
			deferred_notice("onboarding.error.reload_pending")
		end
	end
	-- A number-row order the batch wrote is stored; a reload does not rebuild
	-- the typing layout, so it is applied live first and the reload waits.
	local order = M._number_row_order_written(rows)
	local function announce_and_reload()
		if order == nil then return schedule_reload() end
		M._apply_number_row_then(order, _config_path, schedule_reload)
	end
	if #tap_hold_keys == 0 then
		announce_and_reload()
		return
	end
	-- The layer the imported keys enter is written first, so a live bridge's
	-- regeneration already deploys it; a refused key import takes it back.
	local layer, layer_failed
	-- The answers are saved: a refused import leaves tap_hold.toml as
	-- it was, says so, and the reload still applies the rest. A bridge that
	-- never answers cannot hold the reload back past the timeout either.
	local settled = false
	local function settle(ok, detail, notice_key)
		settled = true
		if ok then
			Logger.success(LOG, "Imported %d recommended tap-hold key(s).", #tap_hold_keys)
			if layer_failed then
				deferred_notice("onboarding.error.nav_layer_import", announce_and_reload)
				return
			end
			announce_and_reload()
			return
		end
		Logger.error(LOG, "The recommended tap-hold keys were not imported: %s.", tostring(detail))
		deferred_notice(notice_key, announce_and_reload)
	end
	local armed = DeferredWork.after(TAP_HOLD_IMPORT_TIMEOUT_SEC, function()
		if settled then return end
		settle(false, string.format("no answer within %d s", TAP_HOLD_IMPORT_TIMEOUT_SEC),
			"onboarding.error.tap_holds_import_timeout")
	end, "onboarding.tap_holds_import_timeout")
	if armed ~= true then
		Logger.error(LOG, "The tap-hold import timeout could not be armed; the import is refused.")
		settle(false, "the import timeout could not be armed", "onboarding.error.tap_holds_import")
		return
	end
	-- No remap or layer work starts without its bounded continuation owner.
	layer, layer_failed = import_nav_layer(tap_hold_keys)
	import_tap_holds(tap_hold_keys, _config_path ~= previous_config_path, function(ok, detail)
		-- Only a refusal takes the layer back: after a timeout the keys may
		-- still land, and they must not enter an empty layer then.
		if not ok then require("keyboard.engine.layers.nav_layer").undo_owned(layer) end
		if settled then
			Logger.warn(LOG, "The tap-hold import answered after the wizard went on without it: %s.",
				tostring(detail))
			return
		end
		settle(ok, detail, "onboarding.error.tap_holds_import")
	end)
end




-- ============================================
-- ============================================
-- ======= 3/ Message handler ===============
-- ============================================
-- ============================================

--- Dispatches incoming usercontent messages from the JS wizard.
--- @param body table The decoded message body.
--- Keeps synchronous native callbacks from borrowing another Finish stack.
local function commit(answers)
	local publication = publication_owner()
	local claim = publication.begin()
	if claim == nil then
		Logger.error(LOG, "Onboarding finish refused while publication compensation remains pending.")
		fail_commit("onboarding.error.title", wizard_text("onboarding.error.write_failed"))
		return
	end
	local called, detail = xpcall(function() return commit_owned(answers, publication) end, debug.traceback)
	publication.finish(claim)
	if not called then
		Logger.error(LOG, "Onboarding commit refused after a native callback failure: %s.", tostring(detail))
		fail_commit("onboarding.error.title", wizard_text("onboarding.error.write_failed"))
	end
end

local function handle_message(body)
	if type(body) ~= "table" then return end
	local owner, view = _focus_owner, _webview
	local action = body.action
	Logger.debug(LOG, "usercontent message: action='%s'.", tostring(action))

	if action == "ready" then
		-- JS page finished loading — inject initial data
		schedule_init_data(owner, "onboarding.ready")

	elseif action == "previewLocale" then
		-- User hovered/clicked a language row — inject its strings live
		if not known_locale(body.locale) then
			Logger.warn(LOG, "previewLocale refused — '%s' is not a shipped locale.", tostring(body.locale))
			return
		end
		inject_strings(body.locale, owner, view)

	elseif action == "setReadingPreference" then
		-- The reader's font or spacing, picked beside the languages: saved as
		-- the Configuration menu saves it, then pushed to every open window,
		-- this one included, with the font inlined.
		local preference = require("core.ui.engine.webview.reading_preferences").for_name(body.name)
		if preference == nil then
			Logger.warn(LOG, "setReadingPreference refused — '%s' is not a reading choice.", tostring(body.name))
			return
		end
		require("menu.ui").set_reading_preference(preference.module, body.value)

	elseif action == "localeSelected" then
		-- User confirmed language and moved to step 2 — switch locale in memory
		-- Recorded only: Finish switches and persists it (onboarding report OBM-001).
		if not known_locale(body.locale) then
			Logger.warn(LOG, "localeSelected refused — '%s' is not a shipped locale.", tostring(body.locale))
			return
		end
		_selected_locale = body.locale
		Logger.info(LOG, "Onboarding locale chosen: '%s'.", body.locale)

	elseif action == "pickConfigDir" then
		-- The path editor's picker is the single native folder dialog: the
		-- wizard's former copy read the raw AppleEvent descriptor instead of the
		-- parsed result, so the two could disagree on the very same answer.
		local ok_mp, menu_paths = pcall(require, "settings.ui.menu.paths")
		if not ok_mp or type(menu_paths) ~= "table" or type(menu_paths.pick_config_dir) ~= "function" then
			Logger.error(LOG, "pickConfigDir: the native folder picker is unavailable.")
			return
		end
		local seed = type(body.current) == "string" and body.current or ""
		local picked, chosen = pcall(menu_paths.pick_config_dir, seed,
			wizard_text("dialog.config_folder.select_title"))
		if not picked then
			Logger.error(LOG, "pickConfigDir: the native folder picker failed: %s.", tostring(chosen))
			return
		end
		Logger.debug(LOG, "pickConfigDir: %s.", type(chosen) == "string" and "folder chosen" or "cancelled")
		if type(chosen) == "string" and chosen ~= "" then
			submit_data(owner, view, "setConfigDir", chosen)
		end

	elseif action == "resolveMetricsPath" then
		-- The config step was confirmed: name the metrics store of THAT folder in
		-- the step-4 consent warning. The request number is echoed so the page can
		-- drop a reply for a folder the user has since changed.
		if type(body.request) ~= "number" then
			Logger.error(LOG, "resolveMetricsPath: request number missing.")
			return
		end
		local resolved, path = pcall(M._metrics_path_for, body.config_dir)
		if not resolved then
			Logger.error(LOG, "resolveMetricsPath: metrics path unresolved: %s.", tostring(path))
			return
		end
		submit_data(owner, view, "setMetricsPath", { request = body.request, path = path })

	elseif action == "loadExistingConfig" then
		-- User confirmed another config directory on the config step. The pages
		-- restart from ``<dir>/hammerspoon/config.toml``: its values when it
		-- exists, the neutral ones when it does not. The request number is
		-- echoed so the page drops a reply for a folder it has since left.
		if type(body.request) ~= "number" then
			Logger.error(LOG, "loadExistingConfig: request number missing.")
			return
		end
		local chosen = type(body.config_dir) == "string" and body.config_dir or ""
		-- Finish keeps the captured destination when the field is empty. Import
		-- that same source instead of copying another folder's answers into it.
		local cfg_path = _config_path
		if chosen ~= "" then
			cfg_path = NativePath.with_trailing_separator(chosen) .. "hammerspoon/config.toml"
		end
		local import_source = chosen == "" and cfg_path or nil
		local function import_is_current()
			return publication_is_current(owner, view)
				and (import_source == nil or _config_path == import_source)
		end
		if type(cfg_path) == "string" and cfg_path ~= "" then
			if not import_is_current() then return false end
			local reported = false
			local function import_failure(category)
				if not import_is_current() then return end
				reported = true
				local categories = { inspect = true, open = true, read = true, close = true,
					path_changed = true, identity_changed = true, validation = true,
					absent = true, decode = true, answers = true }
				local label = categories[category] and category or "dependency"
				owner.import_failures = owner.import_failures or {}
				if owner.import_failures[label] then return end
				owner.import_failures[label] = true
				if label == "absent" then
					Logger.debug(LOG, "Onboarding existing configuration absent; neutral values shown (repeats suppressed).")
					return
				end
				Logger.error(LOG, "Onboarding existing configuration import failed (%s; content withheld; repeats suppressed).", label)
			end
			local read_ok, content, status = pcall(FileSystem.read_with_status, cfg_path, import_failure)
			if not import_is_current() then return false end
			if not read_ok then import_failure("dependency"); return false end
			if status == "absent" then
				if not reported then import_failure("absent") end
				local absent_values = with_tap_hold_values({}, cfg_path, import_is_current)
				if not import_is_current() then return false end
				if not absent_values then import_failure("answers"); return false end
				return submit_data(owner, view, "applyCurrentValues", { request = body.request, values = absent_values }, import_source)
			end
			if status ~= "ok" or type(content) ~= "string" then
				if not reported then import_failure("read") end
				return false
			end
			local decoded, parsed = pcall(toml_codec.decode, content)
			if not import_is_current() then return false end
			if not decoded or type(parsed) ~= "table" then import_failure("decode"); return false end
			local projected, values = pcall(function()
				return with_tap_hold_values(Answers.current_values(catalogue(), parsed), cfg_path, import_is_current)
			end)
			if not import_is_current() then return false end
			if not projected or type(values) ~= "table" then import_failure("answers"); return false end
			return submit_data(owner, view, "applyCurrentValues", { request = body.request, values = values }, import_source)
		end

	elseif action == "finish" then
		-- User reached the last step and clicked Finish — write config and reload
		if type(body.answers) == "table" then
			commit(body.answers)
		else
			Logger.error(LOG, "finish message missing answers table.")
		end
	end
end




-- ============================================
-- ============================================
-- ======= 4/ Public API ====================
-- ============================================
-- ============================================

--- Returns true when the onboarding wizard should run.
--- @param config_path string Absolute path to the user's config.toml.
--- @return boolean True if the wizard should be displayed.
function M.should_run(config_path)
	if type(config_path) ~= "string" or config_path == "" then
		return false
	end
	return not hs.fs.attributes(config_path)
end

--- Opens the onboarding wizard webview.
--- Resets all collected answers to their defaults before beginning.
--- @param config_path string Absolute path where config.toml should be written.
--- @return boolean opened True only when the wizard window is active.
function M.run(config_path)
	if _publication and _publication.ready() ~= true then
		Logger.error(LOG, "Cannot reopen onboarding while native publication compensation remains pending.")
		return false
	end
	if type(config_path) ~= "string" or config_path == "" then
		Logger.error(LOG, "M.run() called with missing config_path.")
		return false
	end
	-- Retained cleanup authority cannot retarget its captured configuration.
	-- Same-source reuse keeps the existing singleton acknowledgment and revoked page.
	if _webview and _focus_owner == nil and config_path ~= _config_path then return false end
	if _webview and not _config_path_unresolved then _config_path = config_path end

	-- Bring the existing window to front if the wizard is already open
	if _webview then
		local view, focus_owner = _webview, _focus_owner
		require("core.ui.ui.builder").force_focus(view, false, { is_current = function()
			return focus_owner ~= nil and _focus_owner == focus_owner and _webview == view
		end })
		if focus_owner ~= nil and focus_owner.init_retry ~= nil and focus_owner.init_retry.path == config_path then
			schedule_init_data(focus_owner, "onboarding.reopen")
		end
		return true
	end
	_config_path = config_path
	_config_path_unresolved = false
	_selected_locale = nil
	if _usercontent and close_webview() ~= true then
		Logger.error(LOG, "Cannot open onboarding while bridge cleanup remains pending.")
		return false
	end

	Logger.start(LOG, "Opening onboarding wizard…")

	local ok_ui, ui_builder = pcall(require, "core.ui.ui.builder")
	if not ok_ui or not ui_builder then
		Logger.error(LOG, "Failed to load ui_builder module.")
		return false
	end

	-- The catalogue is the page's whole content: without it the wizard can
	-- neither ask its questions nor validate the answers, so no window opens.
	local catalogue_ok, catalogue_error = pcall(catalogue)
	if not catalogue_ok then
		Logger.error(LOG, "Onboarding window not opened — %s.", tostring(catalogue_error))
		return false
	end

	-- The manifest geometry bounded by the screen, like every configuration
	-- window; the page scrolls inside it (_shared/ui/apps.manifest.json).
	local screen = hs.screen.mainScreen()
	local geo    = ui_builder.get_app_geometry("onboarding")
	if not screen or type(screen.frame) ~= "function" or not geo then
		Logger.error(LOG, "Onboarding window not opened — screen or geometry unavailable.")
		return false
	end
	local sf    = screen:frame()
	local win_w = math.min(geo.width, sf.w)
	local win_h = math.min(geo.height, sf.h)

	local ok_uc, uc = pcall(hs.webview.usercontent.new, "hsOnboarding")
	if not ok_uc or not uc then
		Logger.error(LOG, "Failed to create usercontent bridge.")
		return false
	end
	local focus_owner = {}
	local webview
	local cleanup_retrying = false
	local callback_ok = pcall(function()
		uc:setCallback(function(message)
			if _focus_owner ~= focus_owner then
				local body = type(message) == "table" and message.body or nil
				if _focus_owner == nil and _usercontent == uc and webview ~= nil and _webview == webview
					and _closing_webview == nil and not cleanup_retrying and type(body) == "table"
					and (body.action == "finish" or body.action == "cancel") then
					-- Retained native ownership permits cleanup, never another configuration commit
					cleanup_retrying = true
					close_webview()
					cleanup_retrying = false
				end
				return
			end
			if message and type(message.body) == "table" then
				handle_message(message.body)
			end
		end)
	end)
	if callback_ok ~= true then
		Logger.error(LOG, "Failed to register onboarding bridge callback.")
		if not release_usercontent(uc) then _usercontent = uc end
		return false
	end

	local masks       = hs.webview.windowMasks
	local style_masks = (masks["titled"] or 1) + (masks["closable"] or 2) + (masks["resizable"] or 8)

	local closed = false
	_focus_owner = focus_owner
	local show_ok, candidate = xpcall(function()
		return ui_builder.show_webview({
			delete_on_close = true,
			frame       = ui_builder.get_centered_frame(win_w, win_h),
			title       = i18n.get(WINDOW_TITLE_KEY),
			style_masks = style_masks,
			usercontent = uc,
			assets_dir    = ASSETS_DIR,
			is_current = function()
				return _focus_owner == focus_owner and not closed
			end,
			on_close      = function()
				if webview ~= nil and _closing_webview == webview then return end
				if _focus_owner == focus_owner then _focus_owner = nil end
				closed = true
				if _webview == webview then _webview = nil end
				if _usercontent == uc then
					if release_usercontent(uc) then _usercontent = nil end
				end
			end,
			on_navigation = function(action)
				if _focus_owner ~= focus_owner or closed then return false end
				if action == "didFinishNavigation" then
					Logger.debug(LOG, "Navigation finished — injecting initData.")
					schedule_init_data(focus_owner, "onboarding.navigation")
				end
				return true
			end,
		})
	end, debug.traceback)
	webview = show_ok and candidate or nil
	if show_ok ~= true or webview == nil or webview == false or closed then
		if _focus_owner == focus_owner then _focus_owner = nil end
		if webview and not closed then
			local delete_ok, delete_err = xpcall(function() webview:delete() end, debug.traceback)
			if not delete_ok then
				_webview = webview
				_usercontent = uc
				Logger.error(LOG, "Onboarding refused candidate cleanup; exact owners retained: %s.",
					tostring(delete_err))
				return false
			end
		end
		if not release_usercontent(uc) then _usercontent = uc end
		Logger.error(LOG, "Onboarding webview creation failed: %s.",
			tostring(candidate))
		return false
	end
	_usercontent = uc
	_webview = webview
	if focus_owner.init_request ~= nil then focus_owner.init_request.view = webview end

	Logger.success(LOG, "Onboarding wizard opened.")
	return true
end

--- Starts the onboarding wizard regardless of whether config.toml exists.
--- Useful when the user triggers the wizard manually from a menu item.
--- @param config_path string Absolute path to the user's config.toml.
--- @return boolean opened
function M.run_from_menu(config_path)
	return M.run(config_path)
end

return M
