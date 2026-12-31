--- metrics/ui/metrics_apps/init.lua

--- ==============================================================================
--- MODULE: Apps Time Dashboard UI
--- DESCRIPTION:
--- Hosts the WebView for the per-app time dashboard. Reads from the new
--- `db.sqlite` cache via `modules.keystats.sqlite_reader` and projects the
--- result into the JSON shape consumed by the (unchanged) frontend JS.
---
--- FEATURES & RATIONALE:
--- 1. SQLite-only data path: no openssl decrypt, no manifest.json, no
---    encrypted SQLite — every value originates from `db.sqlite`, which is
---    rebuildable from `data.sql` (canonical text source of truth).
--- 2. Cross-device aggregation: the projection sums by (date, app) across
---    every row in `devices`, so the UI shows a single global stat.
--- 3. Two-stage paint: the dashboard pre-fills from a disk-cached snapshot
---    within milliseconds; the SQLite read runs in the background and
---    overwrites the cache once ready.
--- 4. Format-stable: emits the legacy manifest shape so the frontend JS
---    keeps working without rewrite.
--- 5. Incomplete reads are shown, never cached. A failed SQLite query, or a
---    store that does not exist, still publishes what was read with
---    `manifest_incomplete`, so the page says the history is incomplete, as
---    Windows and Linux do; neither the manifest cache nor the disk snapshot
---    keeps it (MET-11). The refusal it replaces left the disk snapshot, or an
---    empty page, on screen without a notice.
--- ==============================================================================

local M = {}
local ManifestKeys = require("metrics.engine.view.manifest_keys")
local WebviewResult = require("core.ui.adapters.webview_result")
local RunningApplication = require("platform.focus.running_application")
local OwnWindow = require("core.ui.adapters.own_window")

local hs         = hs
local fs         = require("hs.fs")
local json       = require("hs.json")
local Json       = require("core.text.engine.json")
local ui_builder = require("core.ui.ui.builder")
local Logger     = require("core.logger.engine.logger")
local Paths      = require("core.fs.engine.paths")
local dialog     = require("core.ui.engine.dialog_util")
local i18n       = require("core.i18n.engine.i18n")
local FileSystem = require("core.fs.adapters.file_system")
local ConfigPaths = require("settings.engine.paths")
local TimerScheduler = require("core.events.timer_scheduler")
local CategoryStore = require("metrics.engine.apps.category_store")
local PrivateCopies = require("metrics.adapters.private_copies")
local GOAL_MINUTES = require("settings.engine.keys").LEAF.GOAL_MINUTES

local LOG = "metrics_apps"

local BRIDGE_DEFER_DELAY_SEC = 0
local FRESH_WITH_CACHE_DELAY_SEC = 0.40
local FRESH_WITHOUT_CACHE_DELAY_SEC = 0.05
local MANIFEST_RETRY_DELAY_SEC = 0.15
local MANIFEST_RETRY_LIMIT = 60
local PREFILL_RETRY_DELAY_SEC = 0.10
local PREFILL_RETRY_LIMIT = 50
-- The new dashboard is raised and focused again while WebKit materializes its
-- window, until it has held the focus once: a later step would take the
-- keyboard back from whatever window the user went to meanwhile. No step sets a
-- level, so any window opened afterwards covers the dashboard.
local STARTUP_FOCUS_DELAYS_SEC = { 0.05, 0.15, 0.35, 0.70 }

M._wv             = nil
M._startup_webview = nil
M._app_icon_cache = {}
--- True once the dashboard has subscribed to completed ingest cycles.
M._ingest_listener_registered = false
local _log_manager = nil
local _generation = 0
local _continuation_timers = {}
local _chooser_owners = {}
local _next_chooser_id = 0
local _closing_webview = nil
local _focus_owner = nil
local _usercontent = nil
local _releasing_controller = false
-- True while the last published manifest came from an incomplete read; pairs
-- the warning with the recovery log.
local _incomplete_reported = false

--- Releases the exact native script callback before its controller is forgotten.
--- @param controller userdata|table|nil Exact callback owner to release.
--- @return boolean released Refusals retain cleanup-only custody for retry.
local function release_controller(controller)
	if _releasing_controller then return false end
	if controller == nil or _usercontent ~= controller then return true end
	_releasing_controller = true
	local ok, result = pcall(controller.setCallback, controller, nil)
	local released = ok and result == controller
	if released then
		if _usercontent == controller then _usercontent = nil end
	else
		Logger.error(LOG, "Apps dashboard callback release did not commit; exact controller retained: %s.", tostring(result))
	end
	_releasing_controller = false
	return released
end

--- Presents one chooser behind a strong owner until its completion callback.
--- @param label string Stable diagnostic label.
--- @param completion function Chooser completion callback.
--- @param configure function Applies choices and presentation options.
--- @return boolean committed
local function present_owned_chooser(label, completion, configure)
	local owner_id = nil
	local created, chooser_or_err = xpcall(function()
		return hs.chooser.new(function(choice)
			if owner_id then _chooser_owners[owner_id] = nil end
			local ok, err = xpcall(function() completion(choice) end, debug.traceback)
			if not ok then
				Logger.error(LOG, "%s completion failed: %s.", label, tostring(err))
			end
		end)
	end, debug.traceback)
	if not created or chooser_or_err == nil or chooser_or_err == false then
		Logger.error(LOG, "%s construction failed: %s.", label, tostring(chooser_or_err))
		return false
	end

	_next_chooser_id = _next_chooser_id + 1
	owner_id = _next_chooser_id
	_chooser_owners[owner_id] = chooser_or_err
	local configured, configure_err = xpcall(function()
		configure(chooser_or_err)
		return chooser_or_err:show()
	end, debug.traceback)
	if not configured or configure_err ~= chooser_or_err then
		Logger.error(LOG, "%s presentation failed: %s.", label, tostring(configure_err))
		local delete_ok, delete_err = xpcall(function()
			return chooser_or_err:delete()
		end, debug.traceback)
		if delete_ok then
			_chooser_owners[owner_id] = nil
		else
			Logger.error(LOG, "%s rollback failed; exact owner retained: %s.",
				label, tostring(delete_err))
		end
		return false
	end
	return true
end

--- Deletes every chooser still owned by the dashboard lifecycle.
--- @return boolean settled
local function delete_owned_choosers()
	local settled = true
	for owner_id, chooser in pairs(_chooser_owners) do
		local ok, err = xpcall(function() return chooser:delete() end, debug.traceback)
		if ok then
			_chooser_owners[owner_id] = nil
		else
			settled = false
			Logger.error(LOG, "Apps dashboard chooser cleanup failed; exact owner retained: %s.",
				tostring(err))
		end
	end
	return settled
end

--- Tests whether one callback still belongs to the exact live window.
--- @param generation integer Captured dashboard generation.
--- @param webview table Captured dashboard webview.
--- @return boolean current True only for the published exact owner.
local function is_owned_window(generation, webview)
	return generation == _generation and webview ~= nil and M._wv == webview
end

--- Separates active presentation authority from a retained native cleanup owner.
--- @param generation integer Captured dashboard generation.
--- @param webview table Exact published webview.
--- @return boolean current True only while actions remain authorized.
local function is_current_window(generation, webview)
	return _focus_owner ~= nil and is_owned_window(generation, webview)
end

--- Claims snapshot ordering before crossing any external read boundary.
--- @param owner table Exact active dashboard owner.
--- @param component string Fixed component identifier.
--- @return integer revision Monotonic revision within this native window.
local function next_publication_revision(owner, component)
	owner[component] = (owner[component] or 0) + 1
	return owner[component]
end

--- Observes native submission and execution without exposing script contents.
--- @param generation integer Captured dashboard generation.
--- @param webview table Exact active webview.
--- @param code string JavaScript source.
--- @param label string Fixed internal operation label.
--- @param callback function|nil Successful execution continuation.
--- @param expect_boolean boolean|nil Whether execution must report an applied-state outcome.
--- @return boolean submitted True only for an accepted current submission.
local function submit_javascript(generation, webview, code, label, callback, expect_boolean)
	if not is_current_window(generation, webview) then return false end
	local owner = _focus_owner
	owner.javascript_failures = owner.javascript_failures or {}
	local function report(category)
		if not is_current_window(generation, webview) or _focus_owner ~= owner then return end
		local key = label .. ":" .. category
		if owner.javascript_failures[key] then return end
		owner.javascript_failures[key] = true
		Logger.error(LOG, "Apps dashboard JavaScript %s (%s, generation=%d); repeats suppressed.",
			category, label, generation)
	end
	local settled, admitted, pending, failed = false, false, nil, false
	local function complete(result, script_error)
		if settled then return end
		if not admitted then pending = pending or { result = result, error = script_error }; return end
		settled = true
		if not is_current_window(generation, webview) or _focus_owner ~= owner then return end
		if WebviewResult.is_error(script_error) then failed = true; report("execution failed"); return end
		if expect_boolean and type(result) ~= "boolean" then
			failed = true
			report("publication result invalid")
			return
		end
		if callback then
			local ok = pcall(callback, result)
			if not ok then failed = true; report("completion failed") end
		end
	end
	local ok, result = pcall(function() return webview:evaluateJavaScript(code, complete) end)
	if not ok or result ~= webview then
		settled = true
		report(ok and "submission refused" or "submission raised")
		return false
	end
	admitted = true
	if pending then complete(pending.result, pending.error) end
	return not failed and is_current_window(generation, webview) and _focus_owner == owner
end

--- Allows direct public category calls while fencing window-owned callbacks.
--- @param generation integer|nil Optional captured dashboard generation.
--- @param webview table|nil Optional captured dashboard webview.
--- @return boolean current True when unowned or owned by the live window.
local function owner_is_current(generation, webview)
	if generation == nil and webview == nil then return true end
	return is_current_window(generation, webview)
end

--- Cancels one exact scheduler handle without dropping refused cleanup debt.
--- @param handle table|nil Scheduler handle.
--- @return boolean settled True only when no native timer remains owned.
local function cancel_timer(handle)
	if type(handle) ~= "table" then return true end
	local ok, settled_or_err = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not ok or settled_or_err ~= true then
		Logger.error(LOG, "Apps dashboard timer cleanup failed; exact handle retained: %s.",
			tostring(ok and settled_or_err or settled_or_err))
		return false
	end
	return true
end

--- Cancels every delayed continuation independently and retains refusals.
--- @return boolean settled True only when all exact handles were released.
local function cancel_continuations()
	local snapshot = {}
	for handle in pairs(_continuation_timers) do snapshot[#snapshot + 1] = handle end
	local settled = true
	for _, handle in ipairs(snapshot) do
		if cancel_timer(handle) then
			_continuation_timers[handle] = nil
		else
			settled = false
		end
	end
	return settled
end

--- Schedules one exact generation-owned continuation.
--- @param delay number Delay in seconds.
--- @param generation integer Captured dashboard generation.
--- @param webview table Captured dashboard webview.
--- @param callback function Continuation body.
--- @param label string Diagnostic label.
--- @return boolean committed True only when the timer was armed.
local function schedule_continuation(delay, generation, webview, callback, label)
	local handle
	local timer_committed = false
	local ok, candidate, committed = xpcall(function()
		return TimerScheduler.after(delay, function()
			if timer_committed ~= true then return end
			if handle and handle.timer ~= nil then
				Logger.error(LOG, "%s retained timer cleanup debt.", label)
			elseif handle then
				_continuation_timers[handle] = nil
			end
			if not is_current_window(generation, webview) then return end
			callback()
		end)
	end, debug.traceback)
	handle = candidate
	if type(handle) == "table" then _continuation_timers[handle] = true end
	if not ok or type(handle) ~= "table" or committed ~= true then
		if type(handle) == "table" and cancel_timer(handle) then
			_continuation_timers[handle] = nil
		end
		Logger.error(LOG, "%s timer was not committed: %s.", label,
			tostring((not ok) and candidate or committed))
		return false
	end
	timer_committed = true
	return true
end

--- Invalidates and tears down one published exact window generation.
--- @param generation integer Captured dashboard generation.
--- @param webview table Captured dashboard webview.
--- @param delete_window boolean Whether to delete the native webview.
--- @param reason string Diagnostic reason.
--- @return boolean settled True only when timers and requested delete settled.
local function close_window_generation(generation, webview, delete_window, reason)
	if not is_owned_window(generation, webview) then return true end
	local controller = _usercontent
	_focus_owner = nil
	local window_settled = true
	if delete_window then
		_closing_webview = webview
		local delete_ok, delete_result = xpcall(function()
			return webview:delete()
		end, debug.traceback)
		if _closing_webview == webview then _closing_webview = nil end
		window_settled = delete_ok and delete_result ~= false
		if not window_settled then
			Logger.error(LOG, "Apps dashboard window delete failed during %s; exact owner retained: %s.",
				reason, tostring(delete_result))
			return false
		end
	end
	_generation = _generation + 1
	if M._wv == webview then M._wv = nil end
	local timers_settled = cancel_continuations()
	local choosers_settled = delete_owned_choosers()
	if not timers_settled then
		Logger.error(LOG, "Apps dashboard %s retained timer cleanup debt.", reason)
	end
	local controller_settled = release_controller(controller)
	return timers_settled and choosers_settled and window_settled and controller_settled
end

--- Retries deletion of an unpublished WebView retained by startup rollback.
--- @return boolean settled True only when no startup window remains owned.
local function settle_startup_webview()
	local owned = M._startup_webview
	if not owned then return true end
	if type(owned.delete) ~= "function" then
		Logger.error(LOG, "Apps dashboard startup cleanup refused; WebView has no delete method.")
		return false
	end
	_closing_webview = owned
	local ok, result = xpcall(function() return owned:delete() end, debug.traceback)
	if _closing_webview == owned then _closing_webview = nil end
	if not ok or result == false then
		Logger.error(LOG, "Apps dashboard startup cleanup did not commit; exact WebView retained: %s.",
			tostring(result))
		return false
	end
	if M._startup_webview == owned then M._startup_webview = nil end
	return true
end

--- Rolls back an unpublished window candidate and every acquired timer.
--- @param generation integer Candidate generation.
--- @param webview table|nil Exact candidate webview.
--- @param reason string Diagnostic reason.
--- @return boolean Always false because startup did not commit.
local function rollback_window_candidate(generation, webview, reason)
	local controller = _usercontent
	if generation == _generation then _generation = _generation + 1 end
	local timers_settled = cancel_continuations()
	local choosers_settled = delete_owned_choosers()
	local window_settled = true
	if webview then
		M._startup_webview = webview
		window_settled = settle_startup_webview()
		if not window_settled then
			Logger.error(LOG, "Apps dashboard candidate delete failed during %s; exact owner retained.",
				reason)
		end
	end
	if not timers_settled then
		Logger.error(LOG, "Apps dashboard startup rollback retained timer cleanup debt.")
	end
	if not choosers_settled then
		Logger.error(LOG, "Apps dashboard startup rollback retained chooser cleanup debt.")
	end
	release_controller(controller)
	Logger.error(LOG, "Apps metrics dashboard startup failed during %s.", reason)
	return false
end

--- Acquires the lifetime ingest subscription before a window can be
--- published. A missing subscriber makes an open dashboard silently stale.
--- @return boolean registered
local function ensure_ingest_listener()
	if M._ingest_listener_registered then return true end
	local ok, registered_or_err = xpcall(function()
		_log_manager = _log_manager or require("metrics.engine.journal.log_manager")
		if type(_log_manager) ~= "table" or type(_log_manager.on_ingest_done) ~= "function" then
			error("LogManager.on_ingest_done is unavailable")
		end
		return _log_manager.on_ingest_done(function()
			M.push_live_update()
		end)
	end, debug.traceback)
	if not ok or registered_or_err ~= true then
		Logger.error(LOG, "Apps metrics ingest-listener acquisition failed: %s.",
			tostring(ok and registered_or_err or registered_or_err))
		return false
	end
	M._ingest_listener_registered = true
	Logger.debug(LOG, "Post-ingest live-update listener registered.")
	return true
end

--- Cached projection — invalidated when the SQLite `meta.rev` advances.
M._manifest_cache  = nil
M._manifest_rev    = -1




--- Resolves the path to shared UI assets (fail-fast).
--- Priority: module-relative > upward search > ERROR
--- @param subdir string Subdirectory name under {lab.ui}/.
--- @return string|nil Absolute path if found, nil if missing (ERROR logged).
local function resolve_ui_assets_dir(subdir)
	-- Resolved through the single shared-tree resolver (Paths.shared). The
	-- trailing slash is preserved because callers concatenate asset filenames
	-- directly onto the returned directory path.
	local base = Paths.shared("ui/" .. subdir)
	if base and fs.dir(base) then
		Logger.debug(LOG, "resolve_ui_assets_dir('%s'): resolved via Paths.shared.", subdir)
		return base .. "/"
	end

	Logger.error(LOG, "resolve_ui_assets_dir('%s'): directory not found after all attempts.", subdir)
	return nil
end

local MAX_ICON_LOOKUPS_PER_OPEN = 30

--- The user's category overrides live in the configuration folder, beside
--- config.toml. They lived in hs.configdir's data folder, which an installed
--- app has inside its read-only bundle: the missing folder made every read an
--- error, so the dashboard refused to render and showed nothing.
--- @return string Absolute path of the category overrides file.
local function categories_file()
	return ConfigPaths.get_config_dir() .. CategoryStore.FILE_NAME
end
--- Fallback category assigned to an uncategorised app on first edit.
---
--- A FUNCTION rather than a module-level constant, and it reads the same i18n key
--- list_existing_categories() reads. Collapsing the two duplicated literals into a
--- constant left the constant itself French, so the file ended up with two SOURCES
--- for one value: on any non-French locale the key returned "General"/"Allgemein"/…
--- while the constant still returned the French spelling, the category picker's
--- current-selection tick matched nothing, and every unclassified app was stored
--- under a name no locale displays. A constant cannot fix it either - this module is
--- required before the locale is settled, so the value has to resolve at call time.
--- @return string The localised default category name.
local function default_app_category()
	return i18n.get("metrics_apps.general_category")
end

--- On-disk snapshot of the last successful render (instant pre-fill).
local UI_CACHE_FILE = PrivateCopies.apps_path()





-- ============================
-- ============================
-- ======= 1/ App Icons =======
-- ============================
-- ============================

--- Resolve a base64 data URL for an app's icon, or nil when unavailable.
local function get_app_icon(app_name)
	-- Never hs.application.find: for an app that is not running it searches every
	-- window of every application, once per icon, on the main thread.
	local app = RunningApplication.by_name(app_name)
	if app and type(app.bundleID) == "function" then
		local bid = app:bundleID()
		if bid then
			local ok, img = pcall(hs.image.imageFromAppBundle, bid)
			if ok and img then
				pcall(function() img:setSize({ w = 64, h = 64 }) end)
				local ok2, encoded = pcall(function() return img:encodeAsURLString() end)
				if ok2 and encoded then return encoded end
			end
		end
	end
	return nil
end





-- ==========================================
-- ==========================================
-- ======= 2/ User category overrides =======
-- ==========================================
-- ==========================================

local function load_categories()
	local path = categories_file()
	local read_ok, content, read_status, read_detail = pcall(FileSystem.read_with_status, path)
	if not read_ok or read_status == "error" then
		Logger.error(LOG, "App categories read did not commit; edit refused — %s.",
			tostring(read_ok and read_detail or content))
		return nil, "failed"
	end
	if read_status == "absent" then return CategoryStore.empty(), "absent", { status = "absent", path = path } end
	if read_status ~= "ok" or type(content) ~= "string" then
		Logger.error(LOG, "App categories returned an invalid read status; edit refused — %s.",
			tostring(read_status))
		return nil, "failed"
	end

	local model, reason = CategoryStore.decode(content, json.decode)
	if not model then
		Logger.error(LOG, "App categories are invalid (%s); edit refused.", tostring(reason))
		return nil, "failed"
	end
	-- A store in the previous flat layout is rewritten in the shared one by the
	-- next save: the categories it holds are kept.
	if model.legacy then Logger.info(LOG, "App categories read from the previous layout; the next save upgrades it.") end
	return model, "ok", { status = "ok", content = content, path = path }
end

local function save_categories(data, source_snapshot)
	if type(source_snapshot) ~= "table" or source_snapshot.path ~= categories_file() then
		Logger.error(LOG, "App categories save refused without an exact source snapshot.")
		return false
	end
	local encode_ok, encoded = pcall(CategoryStore.encode, data, json.encode)
	if not encode_ok or type(encoded) ~= "string" then
		Logger.error(LOG, "App categories encode failed; changes were not saved.")
		return false
	end

	local write_ok, committed = pcall(
		FileSystem.write_if_unchanged,
		source_snapshot.path,
		encoded,
		source_snapshot
	)
	if not write_ok or committed ~= true then
		Logger.error(LOG, "App-categories atomic publication did not commit; changes were not saved.")
		return false
	end
	return true
end

local function push_categories_to_ui(generation, webview)
	webview = webview or M._wv
	generation = generation or _generation
	if not is_current_window(generation, webview) then return false end
	local revision = next_publication_revision(_focus_owner, "categories_revision")
	local model = load_categories()
	if not model then return false end
	if not is_current_window(generation, webview) then return false end
	local encoded_ok, encoded = pcall(json.encode, CategoryStore.projection(model))
	if not encoded_ok or type(encoded) ~= "string" then
		Logger.error(LOG, "Apps dashboard category serialization failed.")
		return false
	end
	return submit_javascript(generation, webview, string.format(
		"window.publishMetricsAppsCategories(JSON.parse(%s),%d);", Json.quote(encoded), revision), "categories", function(applied)
		Logger.debug(LOG, "Apps dashboard categories publication %s (generation=%d).",
			applied and "applied" or "obsolete", generation)
	end, true)
end

local function list_existing_categories()
	local cats, _, source_snapshot = load_categories()
	if not cats then return nil end
	local general = i18n.get("metrics_apps.general_category")
	local seen = { [general] = true }
	local result = { general }
	for _, entry in pairs(cats.apps) do
		local t = entry.type
		if not seen[t] then
			seen[t] = true
			table.insert(result, t)
		end
	end
	table.sort(result, function(a, b) return a:lower() < b:lower() end)
	return result, cats, source_snapshot
end

local function category_source_current(expected)
	if expected.path ~= categories_file() then return false end
	local _, _, current = load_categories()
	return current ~= nil and current.path == expected.path and current.status == expected.status
		and current.content == expected.content
end

local function prompt_score_then_save(app_name, chosen_cat, default_score, generation, webview, cats, source_snapshot)
	if not owner_is_current(generation, webview) then return false end
	local btn, score_str = dialog.text_prompt(
		i18n.get("metrics_apps.score_title"),
		string.format(i18n.get("metrics_apps.score_prompt"), app_name),
		tostring(default_score or 0), i18n.get("button.ok"), i18n.get("common.cancel"))
	if not owner_is_current(generation, webview) then return false end
	if btn ~= i18n.get("button.ok") then return end
	-- The shared value schema owns the range and its localized refusal.
	local score, refusal = CategoryStore.parse_score_entry(score_str, i18n.get)
	if score == nil then
		Logger.warn(LOG, "Typed score '%s' for '%s' refused.", tostring(score_str), tostring(app_name))
		dialog.block_alert(i18n.get("dialog.value_check.title"), refusal, i18n.get("button.ok"))
		return
	end
	if not category_source_current(source_snapshot) then
		Logger.warn(LOG, "App categories changed while the editor was open; edit refused.")
		return false
	end
	local stored, reason = CategoryStore.set(cats, app_name, chosen_cat, score)
	if not stored then
		Logger.error(LOG, "App category refused: %s.", tostring(reason))
		return false
	end
	if not save_categories(cats, source_snapshot) then return false end
	if generation ~= nil then
		push_categories_to_ui(generation, webview)
	elseif M._wv then
		push_categories_to_ui(_generation, M._wv)
	end
	return true
end

function M.prompt_category(app_name, default_cat, default_score, generation, webview)
	if not owner_is_current(generation, webview) then return false end
	local existing, cats, source_snapshot = list_existing_categories()
	if not existing then return false end
	local choices  = {}

	table.insert(choices, { text = i18n.get("metrics_apps.new_category_item"), subText = i18n.get("metrics_apps.new_category_create_subtext"), _kind = "new" })
	table.insert(choices, { text = i18n.get("metrics_apps.rename_item"), subText = i18n.get("metrics_apps.rename_subtext"), _kind = "rename" })
	for _, cat in ipairs(existing) do
		local marker = (cat == default_cat) and "  ✓" or ""
		table.insert(choices, { text = cat .. marker, subText = i18n.get("metrics_apps.use_category_subtext"), _kind = "pick", _value = cat })
	end

	return present_owned_chooser("Category chooser", function(choice)
		if not owner_is_current(generation, webview) then return end
		if not choice then return end
		if choice._kind == "pick" then
			prompt_score_then_save(app_name, choice._value, default_score, generation, webview, cats, source_snapshot)
		elseif choice._kind == "new" then
			local btn, new_cat = dialog.text_prompt(i18n.get("metrics_apps.new_category_title"),
				string.format(i18n.get("metrics_apps.new_category_prompt"), app_name),
				"", i18n.get("button.ok"), i18n.get("common.cancel"))
			if not owner_is_current(generation, webview) then return end
			if btn == i18n.get("button.ok") and new_cat and new_cat ~= "" then
				prompt_score_then_save(app_name, new_cat, default_score, generation, webview, cats, source_snapshot)
			end
		elseif choice._kind == "rename" then
			local rename_choices = {}
			for _, cat in ipairs(existing) do
				table.insert(rename_choices, { text = cat, subText = i18n.get("metrics_apps.rename_title") })
			end
			present_owned_chooser("Category rename chooser", function(c2)
				if not owner_is_current(generation, webview) then return end
				if not c2 then return end
				local btn, new_name = dialog.text_prompt(i18n.get("metrics_apps.rename_title"),
					string.format(i18n.get("metrics_apps.rename_prompt"), c2.text),
					c2.text, i18n.get("button.ok"), i18n.get("common.cancel"))
				if not owner_is_current(generation, webview) then return end
				if btn == i18n.get("button.ok") and new_name and new_name ~= "" and new_name ~= c2.text then
					if not category_source_current(source_snapshot) then
						Logger.warn(LOG, "App categories changed while the editor was open; rename refused.")
						return
					end
					local renamed, reason = CategoryStore.rename_category(cats, c2.text, new_name)
					if not renamed then
						Logger.error(LOG, "Category rename refused: %s.", tostring(reason))
						return
					end
					if save_categories(cats, source_snapshot) then
						if generation ~= nil then
							push_categories_to_ui(generation, webview)
						elseif M._wv then
							push_categories_to_ui(_generation, M._wv)
						end
					end
				end
			end, function(sub)
				sub:placeholderText(i18n.get("metrics_apps.rename_chooser_placeholder"))
				sub:choices(rename_choices)
			end)
		end
	end, function(chooser)
		chooser:placeholderText(string.format(i18n.get("metrics_apps.chooser_placeholder"), app_name))
		chooser:choices(choices)
	end)
end

local function prompt_pick_app(generation, webview)
	if not is_current_window(generation, webview) then return false end
	local ok_mod, app_picker = pcall(require, "apps.engine.picker")
	if not ok_mod then
		Logger.error(LOG, "lib.app_picker module unavailable.")
		return
	end
	-- Discovery is asynchronous: it shells out to `find` across application
	-- trees, and doing that synchronously froze the runloop — and the keyboard tap
	-- with it — for the whole scan. Everything that needs the result moves into the
	-- continuation.
	app_picker.discover_apps(function(choices, success)
		if not is_current_window(generation, webview) then return end
		if success ~= true then
			Logger.debug(LOG, "Application metrics picker stopped after discovery failure.")
			return
		end
		if type(choices) ~= "table" or #choices == 0 then
			dialog.block_alert(i18n.get("common.warning"), i18n.get("metrics_apps.no_app_detected"), i18n.get("button.ok"))
			return
		end
		present_owned_chooser("Application metrics chooser", function(choice)
			if not is_current_window(generation, webview) then return end
			if not choice then return end
			local cats    = load_categories()
			if not cats then return end
			local current = cats.apps[choice.text] or { type = default_app_category(), score = CategoryStore.UNEDITED_SCORE }
			M.prompt_category(choice.text, current.type, current.score, generation, webview)
		end, function(chooser)
			chooser:placeholderText(i18n.get("metrics_apps.pick_app_placeholder"))
			chooser:choices(choices)
			chooser:searchSubText(true)
		end)
	end)
	return true
end

--- Stores the daily goal, then tells the page the goal in use.
--- @param minutes any What the page asks for.
local function store_goal(minutes, generation, webview)
	require("metrics.ui.menu.stored_minutes").store(nil, GOAL_MINUTES, minutes)
	return submit_javascript(generation, webview,
		string.format("window.takeDailyGoal(%d);", require("metrics.engine").minutes(GOAL_MINUTES)), "daily goal")
end

local function handle_bridge_message(msg, generation, webview)
	if not is_current_window(generation, webview) then return false end
	if type(msg) ~= "table" then return end
	local body = msg.body
	if type(body) ~= "table" then return end

	local act = body.action
	if act == "edit" then
		local app_name = tostring(body.app or "")
		local cat      = tostring(body.cat or default_app_category())
		local score    = tonumber(body.score) or 0
		return schedule_continuation(BRIDGE_DEFER_DELAY_SEC, generation, webview,
			function() M.prompt_category(app_name, cat, score, generation, webview) end,
			"Apps category prompt")
	elseif act == "pick" then
		return schedule_continuation(BRIDGE_DEFER_DELAY_SEC, generation, webview,
			function() prompt_pick_app(generation, webview) end,
			"Apps picker prompt")
	elseif act == "goal" then
		return schedule_continuation(BRIDGE_DEFER_DELAY_SEC, generation, webview,
			function() store_goal(body.minutes, generation, webview) end, "Daily goal")
	else
		Logger.warn(LOG, "Unknown bridge action received: %s.", tostring(act))
	end
	return false
end





-- ================================
-- ================================
-- ======= 3/ Disk pre-fill =======
-- ================================
-- ================================

local cache_save_failures = {}

local function report_cache_save_failure(category)
	if cache_save_failures[category] then return end
	cache_save_failures[category] = true
	Logger.warn(LOG, "Metrics disk cache save refused at %s; live publication continues.", category)
end

local function save_disk_cache(payload)
	local ok_enc, body = pcall(json.encode, payload)
	if not ok_enc or type(body) ~= "string" then
		report_cache_save_failure("encoding")
		return false
	end
	local opened, file = pcall(io.open, UI_CACHE_FILE, "w")
	if not opened or not file then
		report_cache_save_failure("open")
		return false
	end
	local written, write_result = pcall(function() return file:write(body) end)
	-- A failed write still owns its handle and must attempt final cleanup.
	local closed, close_result = pcall(function() return file:close() end)
	if not written or write_result ~= file or not closed or close_result ~= true then
		local write_failed = not written or write_result ~= file
		local close_failed = not closed or close_result ~= true
		report_cache_save_failure(write_failed and (close_failed and "write and close" or "write") or "close")
		return false
	end
	-- Recovery rearms diagnostics; repeated failures during one outage stay bounded.
	cache_save_failures = {}
	return true
end

local cache_read_failures = {}

local function report_cache_read_failure(category)
	if cache_read_failures[category] then return end
	cache_read_failures[category] = true
	Logger.warn(LOG, "Metrics disk cache read refused at %s; fresh data loading continues.", category)
end

local function load_disk_cache()
	local reported = false
	local read_ok, content, status = pcall(FileSystem.read_with_status, UI_CACHE_FILE, function(category)
		reported = true
		report_cache_read_failure(category)
	end)
	if read_ok and status == "absent" then return nil end
	if not read_ok or status ~= "ok" or type(content) ~= "string" then
		if not reported then report_cache_read_failure(read_ok and "read" or "dependency") end
		return nil
	end
	local ok, data = pcall(json.decode, content)
	if not ok or type(data) ~= "table" then
		report_cache_read_failure("decode")
		return nil
	end
	cache_read_failures = {}
	return data
end

--- Returns a shallow manifest copy augmented with the still-open foreground
--- interval. Persisted aggregates close intervals on focus changes; mutating the
--- cached projection here would add the same elapsed time again on every refresh.
--- @param manifest table SQLite projection keyed by date then application.
--- @return table Projection safe to send to the dashboard.
local function with_live_active_app_duration(manifest)
	local ok_tracker, tracker = pcall(require, "metrics.engine.context_tracker")
	if not ok_tracker or type(tracker.get_active_app_snapshot) ~= "function" then return manifest end
	-- Metrics off: keystats never started the tracker, so no interval is open
	if tracker.is_initialized() ~= true then return manifest end
	local ok_snapshot, snapshot = pcall(tracker.get_active_app_snapshot)
	if not ok_snapshot or type(snapshot) ~= "table"
		or type(snapshot.app) ~= "string" or type(snapshot.duration_ms) ~= "number"
		or snapshot.duration_ms <= 0
	then
		return manifest
	end

	local date_str = os.date("%Y-%m-%d")
	local projected = {}
	for date_key, day_data in pairs(manifest) do projected[date_key] = day_data end
	local original_day = manifest[date_str] or {}
	local day_copy = {}
	for app_name, app_data in pairs(original_day) do day_copy[app_name] = app_data end
	projected[date_str] = day_copy

	local app_key = ManifestKeys.encode(snapshot.app)
	local original_app = original_day[app_key] or {}
	local app_copy = {}
	for key, value in pairs(original_app) do app_copy[key] = value end
	app_copy.app_time_ms = (tonumber(app_copy.app_time_ms) or 0) + snapshot.duration_ms
	day_copy[app_key] = app_copy
	return projected
end

--- Tells whether a window of the dashboard is the focused one.
--- @param win userdata|table|nil The dashboard's window.
--- @return boolean focused False when either window cannot be read yet.
local function holds_focus(win)
	if not win then return false end
	local ok, focused = pcall(OwnWindow.is_window_focused, win)
	return ok and focused == true
end

--- Presents the dashboard: shows it, activates Hammerspoon, then raises and
--- focuses its window. It never sets a window level.
--- @param generation integer Window generation.
--- @param wv table Exact webview owner.
--- @return boolean presented
--- @return userdata|table|nil win The window, once it exists.
local function raise_now(generation, wv)
	local function invoke(category, callback)
		if not is_current_window(generation, wv) then return false end
		local ok, result = pcall(callback)
		if not ok then
			Logger.error(LOG, "Apps dashboard presentation failed at %s.", category)
			return false
		end
		return is_current_window(generation, wv), result
	end
	if not invoke("show", function() wv:show() end) then return false end
	if not invoke("application focus", hs.focus) then return false end
	local ok, win = invoke("window lookup", function() return OwnWindow.for_webview(wv) end)
	if not ok then return false end
	if win then
		if not invoke("window raise", function() win:raise() end) then return false end
		if not invoke("window focus", function() win:focus() end) then return false end
	end
	return true, win
end





-- ===============================
-- ===============================
-- ======= 4/ Data refresh =======
-- ===============================
-- ===============================

--- Probes readiness and observes the final publication for one exact owner.
--- @param generation integer Captured dashboard generation.
--- @param webview table Exact active webview.
--- @param manifest string Encoded manifest.
--- @param categories string Encoded categories.
--- @param icons string Encoded icons.
--- @param remaining integer Remaining readiness attempts.
--- @param delay number Readiness retry interval.
--- @param label string Fixed internal payload label.
--- @param manifest_revision integer Captured manifest and icon revision.
--- @param categories_revision integer Captured category revision.
--- @return boolean submitted Initial probe admission.
local function inject_payload(generation, webview, manifest, categories, icons, remaining, delay, label,
	manifest_revision, categories_revision, manifest_incomplete)
	local function retry()
		if remaining <= 0 then
			Logger.error(LOG, "Apps dashboard JavaScript readiness exhausted (%s).", label)
			return
		end
		if not schedule_continuation(delay, generation, webview, function()
			inject_payload(generation, webview, manifest, categories, icons, remaining - 1, delay, label,
				manifest_revision, categories_revision, manifest_incomplete)
		end, "Apps dashboard bootstrap retry") then
			close_window_generation(generation, webview, true, "bootstrap retry refusal")
		end
	end
	local function publish()
		-- Application names are data keys: JavaScript object literals treat
		-- __proto__ specially, while JSON.parse preserves the exact own key.
		local code = string.format("window.publishMetricsAppsData(JSON.parse(%s),JSON.parse(%s),JSON.parse(%s),{manifest_revision:%d,categories_revision:%d,goal_minutes:%d%s});",
			Json.quote(manifest), Json.quote(categories), Json.quote(icons), manifest_revision, categories_revision,
			require("metrics.engine").minutes(GOAL_MINUTES),
			manifest_incomplete == true and ",manifest_incomplete:true" or "")
		return submit_javascript(generation, webview, code, label .. " publication", function(applied)
			if applied then
				Logger.success(LOG, "Apps dashboard %s injected.", label)
			else
				Logger.debug(LOG, "Apps dashboard %s publication obsolete (generation=%d).", label, generation)
			end
		end, true)
	end
	return submit_javascript(generation, webview, "typeof window.publishMetricsAppsData",
		label .. " readiness", function(kind)
			if kind == "function" then
				publish()
			else
				retry()
			end
		end)
end

-- Declared first: a refresh a purge overtook starts itself again.
local load_and_inject

--- Read the current manifest from db.sqlite and inject it into the WebView.
--- Cached on `meta.rev` so consecutive opens within the same revision skip
--- the SQL pass entirely.
load_and_inject = function(generation, webview)
	if not is_current_window(generation, webview) then return false end
	local manifest_revision = next_publication_revision(_focus_owner, "manifest_revision")
	local categories_revision = next_publication_revision(_focus_owner, "categories_revision")
	local purge_generation = PrivateCopies.generation()

	local log_manager   = require("metrics.engine.journal.log_manager")
	local sqlite_reader = require("metrics.engine.reader.sqlite_reader")
	local sqlite_path   = log_manager.get_sqlite_path()
	local manifest, complete = {}, false
	if not sqlite_path or not fs.attributes(sqlite_path) then
		-- Nothing certifies that no rows exist: an empty history flagged incomplete
		Logger.debug(LOG, "db.sqlite not available — publishing an empty history flagged incomplete.")
	else
		local rev = log_manager.get_db_rev()
		if M._manifest_cache and M._manifest_rev == rev then
			Logger.done(LOG, "Manifest cache hit (rev %d).", rev)
			manifest, complete = M._manifest_cache, true
		else
			Logger.trace(LOG, "Manifest cache miss (rev %d) — querying SQLite…", rev)
			manifest, complete = sqlite_reader.read_manifest(sqlite_path)
			complete = complete == true
			if complete then
				M._manifest_cache = manifest
				M._manifest_rev   = rev
				Logger.done(LOG, "Manifest cached (rev %d).", rev)
			end
		end
	end
	if not complete and not _incomplete_reported then
		_incomplete_reported = true
		Logger.warn(LOG, "Apps dashboard history read incomplete; partial counts shown with a notice, not cached.")
	elseif complete and _incomplete_reported then
		_incomplete_reported = false
		Logger.info(LOG, "Apps dashboard history read complete again; caching resumed.")
	end
	if not is_current_window(generation, webview) then return false end

	local category_model = load_categories()
	if not category_model then
		Logger.warn(LOG, "Apps dashboard refresh refused because categories are unreadable.")
		return false
	end
	local user_cats = CategoryStore.projection(category_model)
	if not is_current_window(generation, webview) then return false end

	-- The rest is cut into bounded slices, one main-loop turn each: the icon
	-- lookups, the JSON encodes plus the injection, and the disk-cache write used
	-- to run in this single callback (issue #101: 1.1 s held on the main thread).
	local function continue_load(label, step)
		if schedule_continuation(BRIDGE_DEFER_DELAY_SEC, generation, webview, step, label) then
			return true
		end
		close_window_generation(generation, webview, true, label .. " timer refusal")
		return false
	end

	return continue_load("Apps dashboard icon collection", function()
		-- App icon collection (capped to keep first paint fast).
		local app_icons    = {}
		local icon_lookups = 0
		local seen_apps    = {}
		for _, day_data in pairs(manifest) do
			for app_key, _ in pairs(day_data) do
				local app_name = ManifestKeys.decode(app_key)
				if app_key ~= "_system" and app_key ~= "_sys" and not seen_apps[app_name] then
					seen_apps[app_name] = true
					local cached = M._app_icon_cache[app_name]
					if cached ~= nil then
						if cached then app_icons[app_name] = cached end
					elseif icon_lookups < MAX_ICON_LOOKUPS_PER_OPEN then
						local icon = get_app_icon(app_name)
						M._app_icon_cache[app_name] = icon or false
						if icon then app_icons[app_name] = icon end
						icon_lookups = icon_lookups + 1
					end
				end
			end
		end

		continue_load("Apps dashboard payload publication", function()
			-- The figures read before a purge must not reach the page after it
			if PrivateCopies.generation() ~= purge_generation then return load_and_inject(generation, webview) end
			local cached_manifest_json = json.encode(manifest)
			local manifest_json        = json.encode(with_live_active_app_duration(manifest))
			local user_cats_json = json.encode(user_cats)
			local app_icons_json = json.encode(app_icons)

			inject_payload(generation, webview, manifest_json, user_cats_json, app_icons_json,
				MANIFEST_RETRY_LIMIT, MANIFEST_RETRY_DELAY_SEC, "manifest", manifest_revision,
				categories_revision, not complete)

			-- Only a complete read may become the snapshot the next open paints
			if not complete then return end
			continue_load("Apps dashboard disk cache save", function()
				if not PrivateCopies.may_save(purge_generation) then return end
				save_disk_cache({ manifest = cached_manifest_json, user_cats = user_cats_json,
					app_icons = app_icons_json })
			end)
		end)
	end)
end

local function prefill_from_disk_cache(generation, webview)
	if not is_current_window(generation, webview) then return false end
	local cached = load_disk_cache()
	if not cached or type(cached.manifest) ~= "string" then return false end
	local icons_json = cached.app_icons or "{}"
	return inject_payload(generation, webview, cached.manifest, cached.user_cats or "{}", icons_json,
		PREFILL_RETRY_LIMIT, PREFILL_RETRY_DELAY_SEC, "cache", 0, 0)
end





-- =============================
-- =============================
-- ======= 5/ Public API =======
-- =============================
-- =============================

--- The open window, for ui/window_toggle (nil when closed).
--- @return userdata|nil view
function M.window() return M._wv end

--- Closes the published apps dashboard generation.
--- @return boolean committed
function M.close()
	if _releasing_controller then return false end
	if not settle_startup_webview() then return false end
	if not M._wv then
		local controller = _usercontent
		local timers_settled = cancel_continuations()
		local choosers_settled = delete_owned_choosers()
		local controller_settled = release_controller(controller)
		return timers_settled and choosers_settled and controller_settled
	end
	return close_window_generation(_generation, M._wv, true, "explicit close")
end

function M.show()
	if _releasing_controller then return false end
	if not settle_startup_webview() then
		Logger.error(LOG, "Apps metrics dashboard startup refused: prior WebView cleanup remains pending.")
		return false
	end
	if not M._wv and not release_controller(_usercontent) then return false end
	if M._wv then
		Logger.debug(LOG, "Dashboard already open, bringing to front…")
		local webview = M._wv
		local generation = _generation
		local focus_owner = _focus_owner
		local focus_ok, focus_result = xpcall(function()
			return ui_builder.force_focus(webview, false, { is_current = function()
				return focus_owner ~= nil and _focus_owner == focus_owner and is_current_window(generation, webview)
			end })
		end, debug.traceback)
		if not focus_ok or focus_result == false
			or not is_current_window(generation, webview)
		then
			Logger.error(LOG, "Apps metrics dashboard focus failed: %s.",
				tostring(focus_result))
			return false
		end
		return true
	end

	Logger.start(LOG, "Opening apps time dashboard…")

	local sf    = hs.screen.mainScreen():frame()
	local frame = { x = sf.x + 50, y = sf.y + 50, w = sf.w - 100, h = sf.h - 100 }

	local assets_dir = resolve_ui_assets_dir("metrics_apps")
	if not assets_dir then
		Logger.error(LOG, "Cannot open dashboard — shared UI assets not found.")
		return false
	end
	if not ensure_ingest_listener() then return false end

	_generation = _generation + 1
	local generation = _generation
	if not cancel_continuations() then
		Logger.error(LOG, "Apps metrics dashboard startup refused: prior timer cleanup remains pending.")
		return false
	end
	if not delete_owned_choosers() then
		Logger.error(LOG, "Apps metrics dashboard startup refused: prior chooser cleanup remains pending.")
		return false
	end

	local webview
	local closed_during_create = false
	local creation_in_progress = true
	local focus_owner = { held = false }
	_focus_owner = focus_owner
	local ucc_ok, ucc_or_err = xpcall(function()
		local candidate = hs.webview.usercontent.new("metrics_apps_bridge")
		if not candidate or type(candidate.setCallback) ~= "function" then
			error("usercontent candidate unavailable")
		end
		_usercontent = candidate
		local callback_result = candidate:setCallback(function(msg)
			if not is_current_window(generation, webview) then return end
			handle_bridge_message(msg, generation, webview)
		end)
		if callback_result ~= candidate then error("usercontent callback registration refused") end
		return candidate
	end, debug.traceback)
	if not ucc_ok or not ucc_or_err then
		creation_in_progress = false
		return rollback_window_candidate(generation, nil,
			"usercontent bridge acquisition: " .. tostring(ucc_or_err))
	end

	local ok_webview, webview_or_err = xpcall(function()
		webview = ui_builder.show_webview({
		delete_on_close = true,
		frame       = frame,
		title       = i18n.get("metrics_apps.window_title"),
		style_masks = 15,
		assets_dir  = assets_dir,
		usercontent = ucc_or_err,
		is_current = function()
			return _focus_owner == focus_owner and _generation == generation and not closed_during_create
		end,
			on_close    = function()
				if creation_in_progress then
				closed_during_create = true
				return
				end
				if _closing_webview == webview then return end
				if not is_owned_window(generation, webview) then return end
			close_window_generation(generation, webview, false, "native close")
			Logger.info(LOG, "Apps time dashboard closed.")
		end,
	})
		return webview
	end, debug.traceback)
	creation_in_progress = false
	if not ok_webview or not webview_or_err or closed_during_create then
		if _focus_owner == focus_owner then _focus_owner = nil end
		return rollback_window_candidate(generation, webview,
			closed_during_create and "reentrant native close"
				or ("webview acquisition: " .. tostring(webview_or_err)))
	end

	for index, delay in ipairs(STARTUP_FOCUS_DELAYS_SEC) do
		if not schedule_continuation(delay, generation, webview,
			function()
				if _focus_owner ~= focus_owner or focus_owner.held then return end
				local _, win = raise_now(generation, webview)
				focus_owner.held = holds_focus(win)
			end,
			string.format("Apps dashboard focus step %d", index))
		then
			return rollback_window_candidate(generation, webview,
				string.format("focus timer %d acquisition", index))
		end
	end

	if not schedule_continuation(FRESH_WITHOUT_CACHE_DELAY_SEC, generation, webview, function()
		local had_cache = prefill_from_disk_cache(generation, webview)
		local refresh_delay = had_cache
			and FRESH_WITH_CACHE_DELAY_SEC or FRESH_WITHOUT_CACHE_DELAY_SEC
		if not schedule_continuation(refresh_delay, generation, webview,
			function() load_and_inject(generation, webview) end,
			"Apps dashboard fresh-data load")
		then
			close_window_generation(generation, webview, true,
				"fresh-data timer refusal")
		end
	end, "Apps dashboard bootstrap") then
		return rollback_window_candidate(generation, webview,
			"bootstrap timer acquisition")
	end

	M._wv = webview
	local presented, win = raise_now(generation, webview)
	focus_owner.held = holds_focus(win)
	if not presented then
		if not is_current_window(generation, webview) then return false end
		close_window_generation(generation, webview, true, "native presentation failure")
		return false
	end
	if not is_current_window(generation, webview) then
		Logger.error(LOG, "Apps metrics dashboard closed during final publication.")
		return false
	end

	Logger.success(LOG, "Apps time dashboard window opened.")
	return true
end

--- Live-refresh hook. Today's manifest entry is rebuilt on each ingest tick;
--- callers (kept for API compatibility) just trigger a fresh load.
function M.push_live_update(_unused)
	local generation = _generation
	local webview = M._wv
	if not is_current_window(generation, webview) then return false end
	return schedule_continuation(BRIDGE_DEFER_DELAY_SEC, generation, webview,
		function() load_and_inject(generation, webview) end,
		"Apps dashboard live refresh")
end

return M
