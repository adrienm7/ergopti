--- onboarding/ui/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Onboarding Wizard (Linux)
--- DESCRIPTION:
--- Implements the action protocol emitted by common/ui/onboarding/script.js.
--- The page answers with manifest paths and values; the shared
--- onboarding_answers contract validates them against the generated catalogue
--- and they reach config.toml in one versioned batch, after which the daemon
--- restarts so every module starts from the file. The Tap-Holds page's checked
--- keys are imported into the chosen folder's tap_hold.toml by the tap-hold
--- writer, which also switches the feature on there. A key whose recommended
--- hold enters the navigation layer brings Ergopti's recommended layer along
--- (keymap.layer_preset) when the folder has no layers.toml of its own.
--- ==============================================================================

local M = {}
M.bridge_name = "hsOnboarding"
M.ACTIONS = {
	ready = true,
	previewLocale = true,
	setReadingPreference = true,
	localeSelected = true,
	pickConfigDir = true,
	resolveMetricsPath = true,
	loadExistingConfig = true,
	finish = true,
	registerGesturesAuto = true,
	registerGesturesManual = true,
}

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Paths = require("core.fs.engine.paths")
local TomlCodec = require("core.text.engine.toml_codec")
local Answers = require("onboarding.engine.answers")
local ImportRequest = require("onboarding.engine.import_request")
local WidgetsRequest = require("onboarding.engine.widgets_request")
local ConfigDirPicker = require("settings.ui.dir_picker")
local LOG = "bridge.onboarding"
local APP_NAME = "onboarding"
-- The catalogue platform this host reads and the id the config migration
-- registry knows this driver by.
local CATALOGUE_DRIVER = "linux"
local MIGRATION_DRIVER = "linux"
local CONFIG_FILE = "config.toml"
-- Brand-less window title; webview_manager prefixes the product name.
local WINDOW_TITLE_KEY = "onboarding.window_title"

-- The generated catalogue of this driver, loaded by the first use.

-- This exact request owner outlives view disposal and daemon-state replacement.
local _publication = nil
-- The language chosen on the first step, until Finish persists it: the host's
-- dialogs during the wizard speak it, as on Windows and macOS (OBM-001).
local _chosen_strings = nil
local _finish_gate = require("onboarding.engine.publication").callback_gate()

local function dependency(state, field, module_name)
	if type(state[field]) == "table" then return state[field] end
	local ok, module = pcall(require, module_name)
	return ok and type(module) == "table" and module or nil
end

local function webview(state)
	return dependency(state, "webview_manager", "core.ui.ui.webview_manager")
end

local function push(state, function_name, payload, current)
	local manager = webview(state)
	if not manager or type(manager.eval_js) ~= "function" or current and not current() then return false end
	local ok, encoded = pcall(Json.encode, payload)
	if not ok or type(encoded) ~= "string" then
		Logger.error(LOG, "Could not encode the %s onboarding payload.", function_name)
		return false
	end
	if current and not current() then return false end
	local pushed, accepted = pcall(manager.eval_js, APP_NAME,
		"if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
	return pushed and accepted == true
end

--- Retitles the wizard window from a locale's strings. WebKitGTK never mirrors
--- document.title onto the GtkWindow, so the title stayed in the static English
--- label whatever language the user picked.
--- @param state table Daemon state and optional test-injected authorities.
--- @param strings table|nil Locale strings.
--- @return boolean true when the live window was retitled.
local function retitle(state, strings, current)
	local manager = webview(state)
	local label = type(strings) == "table" and strings[WINDOW_TITLE_KEY] or nil
	if not manager or type(manager.set_title) ~= "function" or type(label) ~= "string"
		or current and not current() then
		return false
	end
	local ok, applied = pcall(manager.set_title, APP_NAME, label)
	return ok and applied == true
end

local function locale_available(i18n, code)
	if not i18n or type(i18n.list_locales) ~= "function" or type(code) ~= "string" then
		return false
	end
	for _, available in ipairs(i18n.list_locales()) do
		if available == code then return true end
	end
	return false
end

--- Reads one shipped data file of the shared tree.
--- @param relative string Path under common/.
--- @return string|nil content
local function read_shared(relative)
	local path = Paths.shared(relative)
	if not path then return nil end
	return require("core.fs.engine.regular_file_reader").read_source(path)
end

--- The complete string table of a locale, filled, or nil (logged).
local locale_strings = require("onboarding.engine.locale_strings").reader(read_shared, LOG)

--- The wizard catalogue of this driver, read once from the generated file.
--- Raises when it is missing or malformed: nothing can be asked or validated.
--- @return table index From onboarding_answers.load.
local catalogue = Answers.catalogue_loader(read_shared, CATALOGUE_DRIVER)

--- The configured value of every wizard path of a decoded config.toml. The
--- wizard reads the file on a re-run, so the unused-key cleanup marks what it
--- takes through the same projection.
--- @param decoded table Decoded config.toml.
--- @param mark function|nil mark(...segments) for each key present and read.
--- @return table values `{ [path] = value }`.
function M.config_values(decoded, mark)
	return Answers.current_values(catalogue(), decoded, mark)
end

--- The wizard values of the tap_hold.toml beside a config.toml: the Tap-Holds
--- switch and each key configured there, which the page keeps as they are.
--- @param state table Daemon state and optional test-injected authorities.
--- @param path string Absolute config.toml path.
--- @return table|nil values nil when the tap-hold file cannot be read.
local function tap_hold_values_of(state, path)
	local writer = dependency(state, "tap_hold_writer", "tap_hold.engine.writer")
	local loader = dependency(state, "tap_hold_loader", "tap_hold.engine.loader")
	if not writer or not loader then
		Logger.error(LOG, "The tap-hold keys in force cannot be read: the tap-hold owner is unavailable.")
		return nil
	end
	local folder = assert(path:match("^(.*)/[^/]*$"), "a config.toml path names its folder")
	local ok, report, err = pcall(loader.key_report, Paths.shared("tap_hold/data/defaults.toml"),
		folder .. "/" .. writer.FILE_NAME, path)
	if not ok or not report then
		Logger.error(LOG, "The tap-hold keys in force could not be read: %s.", tostring(ok and err or report))
		return nil
	end
	return Answers.tap_hold_values(catalogue(), report)
end

--- The configured value of every wizard path in a config file and in the
--- tap-hold file beside it.
--- @param state table Daemon state and optional test-injected authorities.
--- @param path string Absolute config.toml path.
--- @return table|nil values Empty for absent files, nil when one is unreadable.
local function values_of(state, path)
	local values = {}
	local reader = require("core.fs.engine.regular_file_reader")
	local fh, err, code = reader.open_source(path)
	if fh then
		local read, raw = pcall(fh.read, fh, "*a")
		local closed, accepted = pcall(fh.close, fh)
		if not read or type(raw) ~= "string" or not closed or accepted ~= true then
			Logger.error(LOG, "The configuration in force could not be read and closed.")
			return nil
		end
		local ok, parsed = pcall(TomlCodec.decode, raw)
		if not ok or type(parsed) ~= "table" then
			Logger.error(LOG, "The configuration in force could not be decoded.")
			return nil
		end
		values = M.config_values(parsed)
	elseif code ~= reader.ENOENT then
		Logger.error(LOG, "The configuration in force could not be read: %s.", tostring(err))
		return nil
	end
	local tap_holds = tap_hold_values_of(state, path)
	if not tap_holds then return nil end
	for key, value in pairs(tap_holds) do values[key] = value end
	return values
end

--- The number-row order capability the page asks: true, or the locale key of why not.
--- @param state table Daemon state; state.number_row_live may replace the module under test.
--- @return boolean|string
local function number_row_capability(state)
	local live = type(state) == "table" and state.number_row_live or require("layouts.engine.emulation.number_row_live")
	local called, available, why = pcall(live.available)
	if called and available == true then return true end
	if not called then
		Logger.error(LOG, "The number-row capability could not be read: %s.", tostring(available))
	end
	return why == "no_source_layout" and "platform_reason.number_row_live_no_layout"
		or "platform_reason.number_row_live_session"
end

local function build_init_data(state)
	local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
	local config_paths = dependency(state, "config_paths", "settings.engine.paths")
	if not i18n or not config_paths then return nil end
	local ok_catalogue, catalogue_error = pcall(catalogue)
	if not ok_catalogue then
		Logger.error(LOG, "The onboarding catalogue is unavailable: %s.", tostring(catalogue_error))
		return nil
	end

	local current_locale = i18n.get_locale()
	local strings = locale_strings(current_locale)
	local current_dir = config_paths.get_config_dir()
	local default_dir = config_paths.default_config_dir()
	local values = values_of(state, config_paths.config(CONFIG_FILE))
	if not strings or not values then return nil end
	return {
		platform = CATALOGUE_DRIVER,
		-- Gesture registration with the system is a Windows host action only. The number-row
		-- order is applied live when the session loads a layout and one of ours is installed.
		capabilities = {
			gesture_registration = false,
			-- A Unix path is read literally: a trailing space is part of a valid name.
			literal_absolute_paths = true,
			number_row_live = number_row_capability(state),
		},
		locale = current_locale,
		strings = strings,
		default_config_dir = default_dir,
		empty_config_dir = default_dir,
		config_dir = current_dir ~= default_dir and current_dir or "",
		-- The consent text names the metrics store.
		metrics_path = config_paths.metrics_path(),
		-- The trigger the wizard proposes: the default the session layout gave.
		magic_key_default = require("hotstrings.engine.magic_key").default(),
		locales = require("_generated.locale_table"),
		current = values,
		-- The tools the import step names: existence checks only.
		import_detected = require("hotstrings.engine.catalogue.import_sources").detected(),
	}
end

--- Translates a host string in the language chosen in the wizard, else in the
--- running one.
--- @param state table Daemon state.
--- @return table translator { get(key) }.
local function wizard_translator(state)
	local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
	local strings = _chosen_strings
	return { get = function(key)
		if strings and type(strings[key]) == "string" then return strings[key] end
		return i18n.get(key)
	end }
end

--- Tells the user what the wizard could not save, as the other hosts' dialogs
--- do, in the language chosen in the wizard; a refused commit leaves the window
--- open for a retry.
--- @param state table Daemon state.
--- @param key string Locale key of the message.
local function report_failure(state, key)
	if type(state.notify_error) ~= "function" then
		Logger.error(LOG, "Onboarding failure '%s' has no notifier to reach the user.", key)
		return
	end
	local ok, err = pcall(state.notify_error, key, wizard_translator(state).get)
	if not ok then
		Logger.error(LOG, "Onboarding failure '%s' could not be shown: %s.", key, tostring(err))
	end
end

local function call_confirmed(label, fn)
	local ok, result, detail = pcall(fn)
	if ok and result ~= false and result ~= nil then return true end
	Logger.error(LOG, "Onboarding %s failed: %s.", label,
		tostring(ok and detail or result or "operation was not confirmed"))
	return false
end

--- Restores the language and the folder the wizard changed before a failed write.
--- @param authorities table
--- @param snapshot table
local function restore_snapshot(authorities, snapshot, phases, expected)
	local settled = true
	local function rollback(key, label, getter, before, fn)
		if phases[key] == true then return end
		local read_ok, actual = pcall(getter)
		if not read_ok or actual ~= expected[key] and actual ~= before then
			settled = false
			Logger.error(LOG, "Onboarding rollback refused after an external %s change.", label)
			return
		end
		-- A refused forward callback may have left this scalar unchanged. Only
		-- the initial exact snapshot read can avoid an unnecessary inverse. Once
		-- an inverse was attempted, its literal acknowledgment remains required.
		if actual == before and phases[key] == nil then
			phases[key] = true
			return
		end
		phases[key] = false
		local called, restored = pcall(fn)
		if called and restored == true then
			phases[key] = true
		else
			settled = false
			Logger.error(LOG, "Onboarding rollback debt remains for %s.", label)
		end
	end
	rollback("directory", "config directory", authorities.config_paths.get_config_dir, snapshot.config_dir, function()
		return authorities.config_paths.set_config_dir(snapshot.config_dir)
	end)
	rollback("locale", "locale", authorities.i18n.get_locale, snapshot.locale, function() return authorities.i18n.set_locale(snapshot.locale) end)
	return settled
end

--- Retains the original scalar inverse after the exact native file phases.
local function retain_snapshot_restore(authorities, snapshot, expected)
	local phases = {}
	if not _publication.compensate(function() return restore_snapshot(authorities, snapshot, phases, expected) end) then
		Logger.error(LOG, "Onboarding cannot replace an outstanding scalar compensation owner.")
		return false
	end
	return _publication.retry_restore()
end

--- Versions a config.toml the wizard is about to write: the boot migration ran
--- on the folder the daemon started with, and the wizard may target another.
--- @param path string Destination config.toml.
--- @return boolean writable
--- @return string|nil detail
local function prepare_destination(path)
	local ConfigMigrate = require("settings.engine.migration.migrate")
	local SharedFile = require("tap_hold.engine.shared_file")
	local folder = assert(path:match("^(.*)/[^/]*$"), "a config.toml path names its folder")
	local result = ConfigMigrate.boot({
		path          = path,
		driver        = MIGRATION_DRIVER,
		registry_path = Paths.shared(ConfigMigrate.REGISTRY_PATH),
		-- The v22 step moves the tap-hold rows out of the folder's tap_hold.toml.
		companions    = { [SharedFile.FILE_NAME] = folder .. "/" .. SharedFile.FILE_NAME },
	})
	if result.read_only then return false, result.detail end
	return true
end

--- Imports the checked tap-hold keys into the chosen folder's tap_hold.toml.
--- The answers are already committed: a refused import is reported and leaves
--- that file as it was, and the daemon still restarts on the saved answers.
--- @param state table Daemon state and optional test-injected authorities.
--- @param target_dir string The configuration folder the wizard set up.
--- @param keys table The engine's key ids to import, at least one.
--- @return boolean imported
local function import_tap_holds(state, target_dir, keys)
	local writer = dependency(state, "tap_hold_writer", "tap_hold.engine.writer")
	local loader = dependency(state, "tap_hold_loader", "tap_hold.engine.loader")
	if not writer or not loader then
		Logger.error(LOG, "The tap-hold keys were not imported: the tap-hold writer is unavailable.")
		report_failure(state, "onboarding.error.tap_holds_import")
		return false
	end
	local ok, imported, detail = pcall(function()
		local preset = loader.preset_keys(Paths.shared("tap_hold/data/defaults.toml"))
		return writer.import_recommended(target_dir .. "/" .. writer.FILE_NAME, keys, preset)
	end)
	if ok and imported == true then return true end
	Logger.error(LOG, "The tap-hold keys were not imported: %s.",
		tostring(ok and detail or imported))
	report_failure(state, "onboarding.error.tap_holds_import")
	return false
end

--- Imports the app's recommended navigation layer into the chosen folder when
--- an imported key's recommended hold enters it and the folder has no
--- layers.toml: an existing one is the user's and stays as it is.
--- @param state table Daemon state and optional test-injected authorities.
--- @param target_dir string The configuration folder the wizard set up.
--- @param keys table The imported tap-hold key ids.
--- @return boolean ok False when the layer was due and could not be written.
local function import_nav_layer(state, target_dir, keys)
	local loader = dependency(state, "tap_hold_loader", "tap_hold.engine.loader")
	local LayerPreset = dependency(state, "layer_preset", "layouts.engine.layers.preset")
	local ok, import, err = pcall(function()
		local shared_root = Paths.shared_root()
		local layer_id = LayerPreset.read(shared_root, TomlCodec.decode).layer_id
		local preset = loader.preset_keys(Paths.shared("tap_hold/data/defaults.toml"))
		local enters = false
		for _, key_id in ipairs(keys) do
			enters = enters or (type(preset[key_id]) == "table" and preset[key_id].hold_layer == layer_id)
		end
		if not enters then return { status = "not_needed" } end
		return LayerPreset.import_if_absent({ shared_root = shared_root, config_dir = target_dir,
			toml_decode = TomlCodec.decode })
	end)
	if ok and import then
		if import.status == LayerPreset.IMPORTED then
			Logger.success(LOG, "Recommended navigation layer imported into '%s'.", import.path)
		elseif import.status == LayerPreset.KEPT then
			Logger.info(LOG, "'%s' is kept: the wizard never replaces a layer file%s.", import.path,
				import.detail and (" (" .. import.detail .. ")") or "")
		end
		return true
	end
	Logger.error(LOG, "The recommended navigation layer was not imported: %s.", tostring(ok and err or import))
	report_failure(state, "onboarding.error.nav_layer_import")
	return false
end

local function finish_owned(state, answers)
	if _publication and _publication.ready() ~= true and _publication.can_retire() ~= true then
		report_failure(state, "onboarding.error.write_failed")
		return { done = false }
	end
	local authorities = {
		i18n = dependency(state, "i18n", "core.i18n.engine.i18n"),
		config_paths = dependency(state, "config_paths", "settings.engine.paths"),
		manifest = dependency(state, "manifest", "menu.engine.manifest_reader"),
		writer = dependency(state, "writer", "core.text.engine.toml_codec.writer"),
		prepare = type(state.prepare_destination) == "function" and state.prepare_destination
			or prepare_destination,
	}
	if not authorities.i18n or not authorities.config_paths or not authorities.manifest
		or not authorities.writer or type(authorities.writer.batch_write) ~= "function" then
		Logger.error(LOG, "Onboarding finish refused — a persistence authority is unavailable.")
		report_failure(state, "onboarding.error.write_failed")
		return { done = false }
	end
	-- The whole payload is validated before anything changes.
	if type(answers) ~= "table" then
		Logger.error(LOG, "Onboarding finish refused — answers are missing.")
		report_failure(state, "onboarding.error.invalid_answers")
		return { done = false }
	end
	local catalogue_ok, index = pcall(catalogue)
	if not catalogue_ok then
		Logger.error(LOG, "Onboarding finish refused — %s.", tostring(index))
		report_failure(state, "onboarding.error.invalid_answers")
		return { done = false }
	end
	local rows, refusal, reason_key = Answers.rows(index, answers.operations, authorities.manifest)
	local tap_hold_keys = rows and Answers.tap_hold_keys(index, answers.operations, authorities.manifest)
	local target_dir = ConfigDirPicker.normalize(authorities.config_paths, answers.config_dir)
	local import_now, import_refusal = ImportRequest.wanted(answers)
	local widgets_now, widgets_refusal = WidgetsRequest.wanted(answers)
	if not rows or import_now == nil or widgets_now == nil or not locale_available(authorities.i18n, answers.locale) or not target_dir then
		Logger.error(LOG, "Onboarding finish refused — %s.",
			tostring(refusal or import_refusal or widgets_refusal or "the language or the configuration folder is invalid"))
		report_failure(state, reason_key or "onboarding.error.invalid_answers")
		return { done = false }
	end

	local files = dependency(state, "file_system", "core.fs.adapters.file_system")
	if not files or type(files.read_with_status) ~= "function" then
		report_failure(state, "onboarding.error.write_failed")
		return { done = false }
	end
	local native_write, native_read = authorities.writer.batch_write, files.read_with_status
	local path_set, path_get = authorities.config_paths.set_config_dir, authorities.config_paths.get_config_dir
	local locale_set, locale_get = authorities.i18n.set_locale, authorities.i18n.get_locale
	local locale_persist = authorities.i18n.persist_locale
	_publication = require("onboarding.engine.publication").new({
		files = files,
		write = function(path, batch, source)
			return native_write(path, batch, files, source)
		end,
		current = function()
			return dependency(state, "writer", "core.text.engine.toml_codec.writer") == authorities.writer
				and dependency(state, "file_system", "core.fs.adapters.file_system") == files
				and dependency(state, "config_paths", "settings.engine.paths") == authorities.config_paths
				and dependency(state, "i18n", "core.i18n.engine.i18n") == authorities.i18n
				and authorities.config_paths.set_config_dir == path_set and authorities.config_paths.get_config_dir == path_get
				and authorities.i18n.set_locale == locale_set and authorities.i18n.get_locale == locale_get
				and authorities.i18n.persist_locale == locale_persist
				and authorities.writer.batch_write == native_write and files.read_with_status == native_read
		end,
	})
	local publication = _publication
	local claim = publication.begin()
	if claim == nil then return { done = false } end
	local function apply_answers()
		local snapshot = {
			locale = authorities.i18n.get_locale(),
			config_dir = authorities.config_paths.get_config_dir(),
		}
		local expected = { directory = target_dir, locale = answers.locale }
		for _, operation in ipairs({
			{ "locale", function() return authorities.i18n.persist_locale(answers.locale) == true end,
				"onboarding.error.locale_persist_failed" },
			{ "config directory", function() return authorities.config_paths.set_config_dir(target_dir) end,
				"paths_editor.save_failed" },
		}) do
			if not call_confirmed(operation[1], operation[2]) then
				retain_snapshot_restore(authorities, snapshot, expected)
				report_failure(state, operation[3])
				return { done = false }
			end
		end

		local committed, write_err = Answers.commit({
			index = index,
			operations = answers.operations,
			manifest = authorities.manifest,
			path = target_dir .. "/" .. CONFIG_FILE,
			prepare = authorities.prepare,
			write = _publication.write,
		})
		if not committed then
			Logger.error(LOG, "Onboarding config write failed: %s.", tostring(write_err))
			retain_snapshot_restore(authorities, snapshot, expected)
			report_failure(state, "onboarding.error.write_failed")
			return { done = false }
		end
		Logger.success(LOG, "Onboarding answers committed (%d configuration row(s)).", #rows)
		if #tap_hold_keys > 0 and import_tap_holds(state, target_dir, tap_hold_keys) then
			import_nav_layer(state, target_dir, tap_hold_keys)
		end
		-- The restarted daemon opens what was asked for: this process ends below. An
		-- answer that cannot be stored never holds the finished setup back.
		local storage = dependency(state, "storage", "core.fs.adapters.storage")
		if storage then
			ImportRequest.record(storage, import_now)
			WidgetsRequest.record(storage, widgets_now)
		else
			Logger.error(LOG, "The answers that open a window were not stored: the storage adapter is unavailable.")
		end

		local manager = webview(state)
		if manager and type(manager.hide) == "function" then pcall(manager.hide, APP_NAME) end
		-- Every module reads config.toml when it starts, so the daemon restarts on
		-- the new file, as hs.reload() and the Windows Reload do.
		local restarted = false
		if type(state.restart) == "function" then
			local ok, result = pcall(state.restart, "the setup wizard")
			restarted = ok and result == true
		end
		if not restarted then
			Logger.error(LOG, "The daemon could not restart on the new configuration; it applies at the next start.")
			if type(state.notify_restart_required) == "function" then
				pcall(state.notify_restart_required)
			end
			-- No restart follows to check the new folder at its start.
			local volume = dependency(state, "folder_volume", "settings.engine.folder_volume")
			if volume then
				volume.check(target_dir, { notifier = dependency(state, "notifier", "platform.focus.application_notifier") })
			end
		end
		return { done = true, restarted = restarted }
	end
	local called, result = xpcall(apply_answers, debug.traceback)
	publication.finish(claim)
	if not called then
		Logger.error(LOG, "Onboarding commit refused after a native callback failure: %s.", tostring(result))
		report_failure(state, "onboarding.error.write_failed")
		return { done = false }
	end
	return result
end

--- Serializes validation as well as publication before any provider may reenter.
local function finish(state, answers)
	local claim = _finish_gate.enter()
	if claim == nil then return { done = false } end
	local called, result = xpcall(function() return finish_owned(state, answers) end, debug.traceback)
	_finish_gate.leave(claim)
	if not called then
		Logger.error(LOG, "Onboarding finish refused after a native handler failure: %s.", tostring(result))
		report_failure(state, "onboarding.error.write_failed")
		return { done = false }
	end
	return result
end

local function pick_config_dir(state, current, page_current)
	local shell = dependency(state, "shell", "core.process.adapters.shell_runner")
	local config_paths = dependency(state, "config_paths", "settings.engine.paths")
	if not shell or not config_paths then return { picked = false } end
	local normalized = ConfigDirPicker.pick(shell, config_paths, wizard_translator(state), current)
	if not normalized or not page_current() then return { picked = false } end
	push(state, "setConfigDir", normalized, page_current)
	return { picked = true, path = normalized }
end

--- Handles an incoming JS message.
--- @param payload any String or action table from host_bridge.js.
--- @param state table Daemon state and optional test-injected authorities.
--- @return table|nil Diagnostic response; the page receives pushes through eval_js.
function M.on_message(payload, state, context)
	state = type(state) == "table" and state or {}
	if type(payload) ~= "table" then
		local ok, decoded = pcall(Json.decode, tostring(payload))
		if not ok or type(decoded) ~= "table" then return nil end
		payload = decoded
	end

	local action = payload.action
	local manager = webview(state)
	local epoch = type(context) == "table" and context.epoch or nil
	local epoch_read, native_current = manager and manager.current_epoch, manager and manager.page_current
	local function page_current()
		if epoch == nil then return true end
		if context.app_name ~= APP_NAME or type(epoch_read) ~= "function" or not manager
			or webview(state) ~= manager or manager.current_epoch ~= epoch_read then return false end
		local ok, observed = pcall(epoch_read, APP_NAME)
		if not ok or observed ~= epoch or webview(state) ~= manager or manager.current_epoch ~= epoch_read then return false end
		if action == "ready" then return true end
		if type(native_current) ~= "function" or manager.page_current ~= native_current then return false end
		local checked, live = pcall(native_current, APP_NAME, epoch)
		if not checked or live ~= true or manager.page_current ~= native_current or manager.current_epoch ~= epoch_read then return false end
		local reread, final = pcall(epoch_read, APP_NAME)
		return reread and final == epoch and webview(state) == manager
			and manager.current_epoch == epoch_read and manager.page_current == native_current
	end
	if not page_current() then return nil end
	if (action == "ready" or action == "loadExistingConfig") and _finish_gate.busy() then
		return { pushed = false }
	end
	if (action == "ready" or action == "loadExistingConfig") and _publication
		and _publication.ready() ~= true and _publication.can_retire() ~= true then
		report_failure(state, "onboarding.error.write_failed")
		return { pushed = false }
	end
	if action == "ready" then
		-- A fresh page starts in the running language.
		_chosen_strings = nil
		local data = build_init_data(state)
		if not data then return { pushed = false } end
		return { pushed = push(state, "initData", data, page_current), data = data,
			titled = retitle(state, data.strings, page_current) }
	elseif action == "previewLocale" then
		local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
		if not locale_available(i18n, payload.locale) then return { pushed = false } end
		local strings = locale_strings(payload.locale)
		if not strings then return { pushed = false } end
		return { pushed = push(state, "applyStrings", {
			locale = payload.locale, strings = strings,
		}, page_current), titled = retitle(state, strings, page_current) }
	elseif action == "setReadingPreference" then
		-- The reader's font or spacing, picked beside the languages: saved by
		-- the choice's owner, as the Configuration menu saves it, then pushed
		-- to every open window, this one included, with the font inlined; the
		-- menu is rebuilt so its tick follows.
		local preference = require("core.ui.engine.webview.reading_preferences").for_name(payload.name)
		if preference == nil then
			Logger.error(LOG, "setReadingPreference refused — '%s' is not a reading choice.", tostring(payload.name))
			return { accepted = false }
		end
		if not require(preference.module).set(payload.value) then
			Logger.error(LOG, "Reading choice %s could not be saved; it is unchanged.", tostring(payload.value))
			return { accepted = false }
		end
		local manager = webview(state)
		if manager and type(manager.push_reading_preferences) == "function" then manager.push_reading_preferences() end
		if type(state.on_config_changed) == "function" then state.on_config_changed() end
		return { accepted = true }
	elseif action == "localeSelected" then
		local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
		if not locale_available(i18n, payload.locale) then return { accepted = false } end
		local strings = locale_strings(payload.locale)
		if not strings then return { accepted = false } end
		_chosen_strings = strings
		return { accepted = true }
	elseif action == "pickConfigDir" then
		return pick_config_dir(state, payload.current, page_current)
	elseif action == "resolveMetricsPath" then
		-- The store lives in the data directory and does not follow the chosen
		-- configuration folder; answering keeps the page on the keystats's path.
		local config_paths = dependency(state, "config_paths", "settings.engine.paths")
		if type(payload.request) ~= "number" or not config_paths then
			Logger.error(LOG, "resolveMetricsPath refused — request number or path authority missing.")
			return { pushed = false }
		end
		local path = config_paths.metrics_path()
		return { pushed = push(state, "setMetricsPath", { request = payload.request, path = path }, page_current),
			path = path }
	elseif action == "loadExistingConfig" then
		-- The pages restart from the chosen folder's config.toml: its values when
		-- it exists, the neutral ones when it does not.
		local config_paths = dependency(state, "config_paths", "settings.engine.paths")
		local chosen = config_paths and ConfigDirPicker.normalize(config_paths, payload.config_dir) or nil
		if not chosen or type(payload.request) ~= "number" then
			Logger.error(LOG, "loadExistingConfig refused — folder or request number invalid.")
			return { loaded = false }
		end
		local ok_values, values = pcall(values_of, state, chosen .. "/" .. CONFIG_FILE)
		if not ok_values or not values then return { loaded = false } end
		return { loaded = push(state, "applyCurrentValues", { request = payload.request, values = values }, page_current),
			values = values }
	elseif action == "finish" then
		return finish(state, payload.answers)
	elseif action == "registerGesturesAuto" or action == "registerGesturesManual" then
		-- These controls are shown on Windows only. Recognizing them still keeps
		-- the shared action vocabulary exhaustive and fail-closed.
		return { supported = false }
	end

	Logger.debug(LOG, "Unknown onboarding action: %s", tostring(action))
	return nil
end

M._build_init_data = build_init_data

return M
