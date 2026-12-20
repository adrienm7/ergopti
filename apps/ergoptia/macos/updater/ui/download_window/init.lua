--- updater/ui/download_window/init.lua

--- ==============================================================================
--- MODULE: Unified Download / Install Progress Window UI
--- DESCRIPTION:
--- Single floating webview UI used for every long-running LLM operation:
---  • Model downloads (Ollama / MLX) — bytes, ETA, log tail, retry/cancel
---    buttons. This is the historical use case and remains the default.
---  • Engine bootstraps (MLX install, Ollama install) — title, step label,
---    verbose detail line, accent stripe per kind. Replaces the legacy
---    canvas-based ui.llm_progress module so the user always sees the same
---    visual language regardless of which backend or operation is running.
---
--- FEATURES & RATIONALE:
--- 1. Decoupled Processing: Uses ui_builder to inject CSS and JS content securely.
--- 2. Space Teleportation: Window natively follows the user via the builder.
--- 3. GB formatting support: Understands GB number payloads directly from
---    hardware_requirements.
--- 4. Kind-driven personalisation: callers pass an opts.kind identifier
---    (mlx_install / ollama_install / mlx_model / ollama_model). The webview
---    derives the title, accent color and default subtitle from a single
---    PRESETS table — no caller ever needs to know the styling rules.
--- 5. Two modes, one window: bootstrap mode hides the bytes/ETA/log machinery
---    and surfaces a step + detail + indeterminate progress bar; download
---    mode keeps the rich download UX. Mode is derived from the kind.
--- ==============================================================================

local M = {}

local Logger     = require("core.logger.engine.logger")
local DeferredWork = require("core.timing.engine.deferred_work")
local TimerScheduler = require("core.events.timer_scheduler")
local Paths      = require("core.fs.engine.paths")
local ShellRunner = require("core.process.adapters.shell_runner")
local OwnWindow  = require("core.ui.adapters.own_window")
local ui_builder = require("core.ui.ui.builder")
local i18n       = require("core.i18n.engine.i18n")
local text_utils = require("core.text.engine.utils")
local JavaScript = require("updater.ui.download_window.javascript")
local PendingQueue = require("updater.ui.download_window.pending_queue")
local NativeTheme = require("core.ui.engine.native_theme_data")

local LOG = "download_window"

local _wv        = nil
local _owner     = nil
local _javascript_context = nil
local _on_abort  = nil
local _on_cancel = nil
local _on_resolve = nil
local _on_retry_start = nil
local _on_retry  = nil
local _start_ts  = nil -- Awake seconds private to the active presentation operation.
local _ready     = false
local _queued    = PendingQueue.new()
local _log_shown = false
local _is_hiding = false
-- Monotonic id of the current occupant of this shared window, bumped by M.show().
-- Callers that arm a deferred hide capture it and re-check before hiding, so a
-- late timer belonging to a finished operation cannot close a newer one.
local _session   = 0
local _kind      = nil      -- Active kind, if any (mlx_install, ollama_install, mlx_model, ollama_model)
local _mode      = "download" -- "download" (model download) or "bootstrap" (engine install)
-- Bumped whenever the visible progress of the current operation advances (a
-- new percentage, byte count, file count or step), never by a repeated frame:
-- the developer field run extends a download's deadline while it moves.
local _progress_mark = 0
local _progress_signature = nil
-- The one observer of model download percentages (the model selector page)
-- and the last whole percentage it was told, by session.
local _percent_listener = nil
local _told_percent = nil

--- Records one visible progress state; a change is progress.
--- @param signature string The visible state, prefixed by its session.
local function note_progress(signature)
	signature = tostring(_session) .. "|" .. signature
	if signature ~= _progress_signature then
		_progress_signature = signature
		_progress_mark = _progress_mark + 1
	end
end

--- Tells the percentage observer a new whole percentage of the current
--- model download or runtime install (never a repeated one), with its kind
--- and session.
--- @param percent integer Whole percentage in [0, 99] while it runs.
local function tell_percent(percent)
	if type(_percent_listener) ~= "function" then return end
	local signature = tostring(_session) .. "|" .. tostring(percent)
	if signature == _told_percent then return end
	_told_percent = signature
	Logger.callback(LOG, "Download percentage observer", _percent_listener, _kind, percent, _session)
end

--- Distinguishes live presentation authority from a native cleanup capability.
--- @return boolean
local function operation_is_active()
	return _wv ~= nil and _owner ~= nil and _owner.view == _wv
		and _owner.active == true and not _owner.retired and not _owner.closed
end

--- Refuses producer mutations once close has retired the presentation owner.
--- @return boolean
local function require_active_operation()
	if operation_is_active() then return true end
	if _owner and not _owner.inactive_update_reported then
		_owner.inactive_update_reported = true
		Logger.debug(LOG, "Discarding updates to a retired progress window (session=%d).", _session)
	end
	return false
end

-- HTML/CSS/JS assets live in the cross-platform _shared/ folder so all drivers
-- benefit from the same UI without duplication. Resolved through the single
-- shared-tree resolver (Paths.shared); the trailing slash is preserved because
-- ui_builder concatenates asset filenames directly onto this directory.
local ASSETS_DIR = (Paths.shared("ui/download_window") or "") .. "/"


-- Per-kind presets (titles / subtitles / accent colors). Kept in Lua so
-- non-webview callers can also introspect them; rendered values are pushed
-- to the webview at show time via setKind().
local PRESETS = {
	mlx_install = {
		mode             = "bootstrap",
		default_title    = i18n.get("mlx.install_title"),
		default_subtitle = i18n.get("mlx.install_subtitle"),
		accent           = NativeTheme.download_accent.mlx_install,
	},
	ollama_install = {
		mode             = "bootstrap",
		default_title    = i18n.get("ollama.install_title"),
		default_subtitle = i18n.get("ollama.install_subtitle"),
		accent           = NativeTheme.download_accent.ollama_install,
	},
	mlx_model = {
		mode             = "download",
		default_title    = i18n.get("mlx.download_title"),
		default_subtitle = i18n.get("mlx.download_subtitle"),
		accent           = NativeTheme.download_accent.mlx_model,
	},
	ollama_model = {
		mode             = "download",
		default_title    = i18n.get("ollama.download_title"),
		default_subtitle = i18n.get("ollama.download_subtitle"),
		accent           = NativeTheme.download_accent.ollama_model,
	},
	-- The first-run Karabiner-Elements DMG (keyboard/engine/runtime/onboarding.lua).
	karabiner_install = {
		mode             = "bootstrap",
		default_title    = i18n.get("download_window.kind_karabiner_install"),
		default_subtitle = i18n.get("karabiner.downloading"),
		accent           = NativeTheme.download_accent.mlx_install,
	},
	-- Ergopti's own remap engine, step by step (keyboard/ui/runtime_install_progress.lua).
	remap_runtime_install = {
		mode             = "bootstrap",
		default_title    = i18n.get("karabiner.install_progress.window_title"),
		default_subtitle = i18n.get("karabiner.install_progress.subtitle"),
		accent           = NativeTheme.download_accent.mlx_install,
	},
}

-- Auto-dismiss delay applied after set_error before the window fades. Keeps
-- the failure message readable without forcing the user to dismiss it. Read
-- from the shared registry when an error is shown, so loading this window
-- (which every download path does) does not depend on the registry.
local function error_auto_dismiss_sec()
	return require("core.timing.engine.timings").sec("tooltip", "error_dialog_autodismiss_ms")
end

--- Invokes one external window controller through the central visible boundary.
--- @param label string Context included in the ERROR log on failure.
--- @param callback function|nil External controller callback.
--- @param ... any Callback arguments.
local function invoke_controller(label, callback, ...)
	if type(callback) ~= "function" then return end
	Logger.callback(LOG, label, callback, ...)
end





-- ====================================
-- ====================================
-- ======= 1/ Javascript Bridge =======
-- ====================================
-- ====================================

local function handle_bridge(owner, msg)
		if _owner ~= owner or owner.active ~= true then
				Logger.debug(LOG, "Discarding retired window bridge callback.")
				return
		end
		if type(msg) ~= "table" then return end
		local body = msg.body
		if type(body) ~= "table" or body.session ~= _session then
			Logger.debug(LOG, "Discarding unowned operation bridge callback (session=%d).", _session)
			return
		end

		if body.action == "cancel" then
				local abort, cancel = _on_abort, _on_cancel
				invoke_controller("Download abort callback", abort)
				invoke_controller("Download cancel callback", cancel)

		elseif body.action == "resolve" then
				invoke_controller("Download resolve callback", _on_resolve)

		elseif body.action == "retry" then
				local retry_start, retry = _on_retry_start, _on_retry
				invoke_controller("Download retry-start callback", retry_start)
				invoke_controller("Download retry callback", retry)

		elseif body.action == "terminal" then
				-- In bootstrap mode, show the live Hammerspoon log; in download mode, use the model-specific cmd
				local cmd = _mode == "bootstrap" and ("tail -f " .. text_utils.shell_quote(Logger.today_log_path())) or (M._terminal_cmd or ("ollama pull " .. text_utils.shell_quote(M._current_model or "")))
				-- ShellRunner passes this source directly to osascript as argv, so only
				-- the AppleScript string literal needs escaping and the WebView callback
				-- returns immediately while Terminal launches (HS-196).
				local apple_script = text_utils.applescript_format(
						'tell application "Terminal"\ndo script "%s"\nactivate\nend tell', cmd)
				local started = ShellRunner.applescript(apple_script, function(success)
						if success ~= true then
								Logger.error(LOG, "Terminal AppleScript failed after launch.")
						end
				end)
				if started ~= true then
						Logger.error(LOG, "Terminal AppleScript could not start.")
				end

		elseif body.action == "expand" then
				if _wv and type(_wv.frame) == "function" then
						local current = _wv:frame()
						local screen = hs.screen.mainScreen()
						local sf = screen and type(screen.frame) == "function" and screen:frame() or { x = 0, y = 0, w = 1920, h = 1080 }
						local target_h = math.floor((sf.h or 1080) * 0.5)

						if target_h > current.h then
								local bottom = current.y + current.h
								local new_frame = {
										x = current.x,
										y = bottom - target_h,
										w = current.w,
										h = target_h,
								}
								pcall(function() _wv:frame(new_frame) end)
						end
				end
		end
end





-- ===================================
-- ===================================
-- ======= 2/ Formatting Tools =======
-- ===================================
-- ===================================

--- Formats bytes into a human-readable string.
--- @param b number The amount in bytes.
--- @return string|nil The formatted string.
local function fmt_bytes(b)
		if type(b) ~= "number" or b <= 0 then return nil end
		if b > 1e9 then return string.format("%.1f Go", b / 1e9) end
		if b > 1e6 then return string.format("%.0f Mo", b / 1e6) end
		return string.format("%.0f Ko", b / 1e3)
end

--- Formats a raw size value properly whether it's bytes or GB.
--- @param val any The value to format.
--- @return string|nil The cleanly formatted size string.
local function format_size(val)
		if type(val) == "string" then return val end
		if type(val) == "number" then
				-- High magnitude means bytes. Low magnitude means GB
				if val > 1e6 then return fmt_bytes(val) end
				return string.format("%.1f Go", val)
		end
		return nil
end

--- Formats seconds into a human-readable time string.
--- @param s number Seconds.
--- @return string|nil The formatted string.
local function fmt_time(s)
		if type(s) ~= "number" or s <= 0 or s ~= s or s == math.huge then return nil end
		if s > 3600 then return string.format("%dh %02dm", math.floor(s / 3600), math.floor((s % 3600) / 60)) end
		if s > 60   then return string.format("%dm %02ds", math.floor(s / 60), math.floor(s % 60)) end
		return string.format("%ds", math.floor(s))
end

--- Safely escapes a string for injection into JavaScript.
--- @param s string|nil The input string.
--- @return string The escaped string wrapped in quotes.
local function js_str(s)
		if not s then return "null" end
		local escaped = tostring(s):gsub("\\", "\\\\"):gsub("\"", "\\\"")
		-- PTY error tails can retain carriage returns; raw line breaks make the
		-- entire JavaScript call invalid rather than displaying the failure
		escaped = escaped:gsub("[%z\1-\31]", function(char)
				return string.format("\\u%04x", char:byte())
		end)
		return "\"" .. escaped .. "\""
end

--- Safely evaluates a JavaScript string in the active webview, queueing it
--- if the page has not finished loading yet.
--- @param code string The JS code to execute.
--- @param key string Explicit presentation method for pending-state coalescing.
local function eval(code, key)
		if not require_active_operation() then return false end
		if _ready and type(_wv.evaluateJavaScript) == "function" then
				return JavaScript.execute(_wv, code, _javascript_context)
		else
				return PendingQueue.push(_queued, key, code)
		end
end





-- =================================================
-- =================================================
-- ======= 3/ Window Geometry & Lifecycle ==========
-- =================================================
-- =================================================

--- Computes the bottom-right anchored frame for the webview.
--- @param mode string Either "download" or "bootstrap"; bootstrap mode is shorter.
--- @return table frame {x, y, w, h}
local function compute_frame(mode)
		local screen = hs.screen.mainScreen()
		local f = screen and type(screen.frame) == "function" and screen:frame() or {x=0, y=0, w=1920, h=1080}

		-- Both modes use the same footprint: bootstrap now shows the live terminal
		-- log so the user can see uv output without needing to expand. The size
		-- itself comes from _shared/ui/apps.manifest.json (SSoT) — it used to be a
		-- 460x380 literal here, a second copy of the manifest value free to drift
		-- from it and from the other drivers. Only the corner placement below is
		-- this window's own.
		local geo = ui_builder.get_app_geometry("download_window")
		if not geo then
			Logger.error(LOG, "No geometry for 'download_window' in apps.manifest.json — cannot place the window.")
			return nil
		end
		local W = geo.width
		local H = geo.height
		return {
				x = f.x + f.w - W - 10,
				y = f.y + f.h - H - 10,
				w = W,
				h = H,
		}
end

--- Internally creates the webview if missing. Idempotent.
--- @return boolean opened
local function ensure_webview(title)
		if _wv then return _owner ~= nil and _owner.active == true end
		_ready  = false
		_queued = PendingQueue.new()

		-- compute_frame() returns nil when the manifest has no geometry for this
		-- app; opening a webview with a nil frame is not a recoverable state.
		local frame = compute_frame(_mode)
		if not frame then
				Logger.error(LOG, "Download window not opened — geometry unavailable.")
				return false
		end

		local owner = { active = false, closed = false }
		_owner = owner
		local function current()
				return _owner == owner and not owner.closed and not owner.retired
						and owner.view ~= nil and _wv == owner.view
		end
		local function flush()
				if not current() or not owner.active then return end
				_ready = true
				local q, dropped = PendingQueue.drain(_queued)
				local session = _session
				local context = _javascript_context
				if dropped > 0 then
						Logger.warn(LOG, "Pending log tail truncated by %d lines (session=%d).", dropped, session)
				end
				Logger.debug(LOG, "Window ready; flushing %d commands (session=%d).", #q, _session)
				for _, code in ipairs(q) do
						if not current() or not owner.active or _session ~= session then return end
						JavaScript.execute(owner.view, code, context)
				end
		end
		local show_ok, candidate = xpcall(function()
			local controller = hs.webview.usercontent.new("dl_bridge")
			owner.controller = controller
			controller:setCallback(function(msg) handle_bridge(owner, msg) end)
			return ui_builder.show_webview({
				frame             = frame,
				title             = title or i18n.get("download_window.title"),
				style_masks       = {"titled", "closable", "miniaturizable", "resizable", "nonactivating"},
				allow_new_windows = false,
				delete_on_close   = true,
				usercontent       = controller,
				assets_dir        = ASSETS_DIR,
				on_navigation     = function(action)
						if action == "didFinishNavigation" then
								if current() then owner.loaded = true end
								flush()
						end
						return true
				end,
				on_close          = function()
						if not current() then return end
						owner.closed = true
						owner.active = false
						if _is_hiding then return end
						local abort, cancel = _on_abort, _on_cancel
						_wv = nil
						owner.view = nil
						-- The native window is already closing; settle only its controller.
						M.hide()

						-- Auto-abort download and reset menubar if the window is closed natively.
						Logger.debug(LOG, "Native window closed (session=%d).", _session)
						invoke_controller("Download abort callback", abort)
						invoke_controller("Download cancel callback", cancel)
				end,
				on_webview_created = function(view)
						if _owner ~= owner or _wv ~= nil then return false end
						owner.view = view
						_wv = view
						return true
				end,
				is_current = current,
			})
		end, debug.traceback)
		if show_ok ~= true or candidate == nil or candidate == false
			or candidate ~= owner.view or not current() then
			Logger.error(LOG, "Download window webview creation failed: %s.",
				tostring(candidate))
			return false
		end
		owner.active = true
		if owner.loaded then flush() end

		-- Safety: even if didFinishNavigation never fires, flush queued JS after 1s
		DeferredWork.after(require("core.timing.engine.timings").sec("ui", "download_window_flush_safety_ms"), function()
				if not _ready then flush() end
		end, "download_window.ready_fallback")
		return true
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================

--- Returns true only while the window owns an active presentation operation.
--- A native object retained solely for retryable deletion is not active.
--- @return boolean
function M.is_active()
	return operation_is_active()
end

--- Identifies the current occupant of this shared, single-instance window.
--- Bumped by every M.show(), so a caller that armed a deferred hide can check
--- whether the window it meant to close is still the one on screen. Without this
--- a deferred hide belonging to a finished operation closes whatever unrelated
--- operation happens to own the window when the timer fires.
--- @return number Monotonic session identifier.
function M.session_id()
	return _session
end

--- Sets the one observer of progress percentages: it receives
--- (kind, percent, session) at each new whole percentage of an ollama_model
--- or mlx_model download and of an ollama_install or mlx_install runtime
--- install. nil removes it.
--- @param listener function|nil
function M.set_percent_listener(listener)
	if listener ~= nil and type(listener) ~= "function" then
		error("download_window.set_percent_listener requires a function or nil", 2)
	end
	_percent_listener = listener
end

--- Counts how often the visible progress of the window advanced.
--- @return integer mark Monotonic; unchanged while no operation progresses.
function M.progress_mark()
	return _progress_mark
end

--- Brings the window to the front and focuses it.
function M.focus()
	if not require_active_operation() then return false end
	local view, session = _wv, _session
	local ok, focused = Logger.callback(LOG, "Download window focus", function()
		-- show() orders the window front and makes it key; bringToFront() would
		-- pin it at a level above every other application instead.
		view:show()
		if not operation_is_active() or _wv ~= view or _session ~= session then return false end
		if type(view.hswindow) == "function" then
			local win = OwnWindow.for_webview(view)
			if not operation_is_active() or _wv ~= view or _session ~= session then return false end
			if win and type(win.focus) == "function" then win:focus() end
		end
		return true
	end)
	return ok and focused == true
end

--- Hides and destroys the progress window.
--- @return boolean committed
function M.hide()
		if _is_hiding then return false end
		if _javascript_context then JavaScript.retire(_javascript_context) end
		_is_hiding = true
		local owned = _wv
		local owner = _owner
		if owner then
				owner.active = false
				owner.retired = true
		end
		if owned then
				if type(owned.delete) ~= "function" then
						_is_hiding = false
						Logger.error(LOG, "Download window close refused; owned WebView has no delete method.")
						return false
				end
				local ok, err = xpcall(function() owned:delete() end, debug.traceback)
				if not ok then
						_is_hiding = false
						Logger.error(LOG, "Download window close did not commit; exact WebView retained: %s.",
							tostring(err))
						return false
				end
		end
		if _wv == owned then _wv = nil end
		if owner then
				owner.view = nil
				if owner.controller then
						local released, err = xpcall(function() owner.controller:setCallback(nil) end, debug.traceback)
						if not released then
								_is_hiding = false
								Logger.error(LOG, "Download window controller release did not commit; exact controller retained: %s.", tostring(err))
								return false
						end
						owner.controller = nil
				end
		end
		if _owner == owner then _owner = nil end
		_on_abort = nil
		_on_cancel = nil
		_on_resolve = nil
		_on_retry_start = nil
		_on_retry  = nil
		_start_ts  = nil
		_ready     = false
		_queued    = PendingQueue.new()
		_log_shown = false
		_is_hiding = false
		_kind      = nil
		_mode      = "download"
		M._current_model = nil
		M._terminal_cmd = nil
		M._total_files = nil
		M._last_file_count = nil
		return true
end


--- ==============================================
--- ====== 4.1) Download mode (model pulls) ======
--- ==============================================

--- Shows the progress window for a download or bootstrap operation.
--- @param opts table Configuration: {kind, title?, subtitle?, on_abort?, on_cancel?, on_resolve?, on_retry_start?, on_retry?, terminal_cmd?, model?}
---   • kind: required bootstrap kind (e.g. "mlx_install", "mlx_model", "ollama_model")
---   • title, subtitle: window titles (preset defaults if omitted)
---   • on_abort, on_cancel, on_resolve, on_retry_start, on_retry: event callbacks
---   • terminal_cmd: command for terminal output (download mode only)
---   • model: model name or table with .name/.repo (download mode only)
--- @return boolean opened True only when the shared progress window is active.
function M.show(opts)
		if type(opts) ~= "table" or type(opts.kind) ~= "string" or not PRESETS[opts.kind] then
				Logger.error(LOG, "M.show() requires opts.kind as valid preset.")
				return false
		end
		if _owner and not _owner.active then
				Logger.error(LOG, "Progress UI show refused; native cleanup remains pending (session=%d).", _session)
				return false
		end

		local preset = PRESETS[opts.kind]
		local title    = (type(opts.title)    == "string" and opts.title    ~= "") and opts.title    or preset.default_title
		local subtitle = (type(opts.subtitle) == "string" and opts.subtitle ~= "") and opts.subtitle or preset.default_subtitle

		Logger.start(LOG, "Showing progress UI (kind=%s, mode=%s).", opts.kind, preset.mode)

		-- New occupant: invalidate any deferred hide armed by the previous one.
		if _javascript_context then JavaScript.retire(_javascript_context) end
		_session = _session + 1
		local session = _session
		_javascript_context = JavaScript.new_context(session, opts.kind)
		_kind = opts.kind
		_mode = preset.mode
		_on_abort   = type(opts.on_abort)   == "function" and opts.on_abort   or nil
		_on_cancel  = type(opts.on_cancel)  == "function" and opts.on_cancel  or nil
		_on_resolve = type(opts.on_resolve) == "function" and opts.on_resolve or nil
		_on_retry_start = type(opts.on_retry_start) == "function" and opts.on_retry_start or nil
		_on_retry   = type(opts.on_retry)   == "function" and opts.on_retry   or nil

		-- Download mode: extract model and terminal command
		if opts.kind == "mlx_model" or opts.kind == "ollama_model" then
				local model = opts.model
				local model_name = type(model) == "table" and (model.name or model.repo) or model
				M._current_model = type(model_name) == "string" and model_name or "inconnu"
				M._terminal_cmd  = type(opts.terminal_cmd) == "string" and opts.terminal_cmd or ("ollama pull " .. text_utils.shell_quote(M._current_model))
		end

		-- ONE decision, taken before anything can invalidate it. This used to be two
		-- separate `if _wv then` tests with ensure_webview() in between, so a window
		-- created two lines earlier looked "already open": the reuse branch then
		-- cleared _queued (discarding the setKind that carries the title, subtitle and
		-- kind) and forced _ready = true, which made every following eval() fire
		-- against a page whose document had not finished loading. Nothing arrived, and
		-- the block written to be the fresh-window path was unreachable.
		local reusing = (_wv ~= nil)
		-- A reused native window can still contain a never-initialized page
		-- Its discarded pending payload left no rendered state to reset
		local reset_required = reusing and _ready

		_start_ts          = TimerScheduler.awake_time()
		_log_shown         = false
		M._total_files     = nil
		M._last_file_count = nil

		if not reusing then
				if ensure_webview(title) ~= true then
					if _session == session then M.hide() end
					return false
				end
		elseif not _ready then
				-- Reusing a window whose page never finished loading: the previous
				-- occupant's undelivered payload must not flush on top of this one's.
				_queued = PendingQueue.new()
		end

		if reset_required then
				-- Same window, new occupant: clear the previous download's percentage, log
				-- lines and "done" banner, or they linger as zombie placeholders.
				--
				-- Deliberately NOT done on a fresh page. resetUI() hides AND disables
				-- #btn-cancel when download_window.btn_cancel is missing from
				-- window._i18n_strings — and ui_builder injects that table only AFTER the
				-- navigation callback that flushes this queue. The i18n pass rewrites
				-- textContent and never restores `display`, so Cancel would be gone for the
				-- entire life of every freshly opened window.
				eval("resetUI()", "resetUI")
		end

		-- Exactly one setKind, carrying the RESOLVED pair. The old code followed the
		-- real call with setKind(kind, null, null); script.js falls back to the kind's
		-- default title and blanks the subtitle when they are null, so the second call
		-- undid the first — and the subtitle is the deps checkers' current step label.
		eval(string.format("setKind(%s,%s,%s,%d)", js_str(_kind), js_str(title), js_str(subtitle), _session), "setKind")

		-- _current_model is nil for bootstrap kinds (mlx_install, ollama_install)
		if M._current_model then
				eval("setModel(" .. js_str(M._current_model) .. ")", "setModel")
		end

		Logger.success(LOG, "Progress UI shown (title=%q, reusing=%s).", title, tostring(reusing))
		return true
end

--- Updates the UI with current download metrics. Download mode only.
--- @param pct_str string|number Percentage complete.
--- @param bytes_done number Bytes downloaded so far.
--- @param bytes_total number Total bytes expected.
--- @param raw_line string The raw log line from the download process to display.
--- @param python_file_count number|nil Authoritative completed-file count from the Python watcher.
function M.update(pct_str, bytes_done, bytes_total, raw_line, python_file_count)
		if not require_active_operation() then return false end

		if pct_str ~= nil and type(pct_str) ~= "number" and type(pct_str) ~= "string" then
			Logger.warn(LOG, "Invalid download progress was refused.")
			return false
		end
		local pct = tonumber(pct_str) or 0
		if pct ~= pct or pct == math.huge or pct == -math.huge then
			Logger.warn(LOG, "Invalid download progress was refused.")
			return false
		end
		local elapsed = TimerScheduler.awake_time() - (_start_ts or TimerScheduler.awake_time())

		local dl_str, speed_str, eta_str, file_count_str

		if type(bytes_total) == "number" and bytes_total > 0 then
				local ds = fmt_bytes(bytes_done)
				local ts = fmt_bytes(bytes_total)
				if ds and ts then dl_str = ds .. " / " .. ts end
		elseif type(bytes_done) == "number" and bytes_done > 0 then
				dl_str = fmt_bytes(bytes_done)
		end

		if type(bytes_done) == "number" and bytes_done > 0 and elapsed > 2 then
				local speed = bytes_done / elapsed
				speed_str = fmt_bytes(speed) and (fmt_bytes(speed) .. "/s") or nil

				if type(bytes_total) == "number" and bytes_total > bytes_done and speed > 0 then
						eta_str = fmt_time((bytes_total - bytes_done) / speed)
				end
		end

		-- Parse file counts for MLX and rich stats for Ollama directly from the logs
		if type(raw_line) == "string" and raw_line ~= "" then
				local clean_line = raw_line:gsub("\27%[[%d;]*%a", "")

        -- 1. Extract Ollama native progress (Ollama doesn't pass bytes_done via parameters)
        if not bytes_done then
            local o_pct = clean_line:match("(%d+)%%")
            if o_pct and tonumber(o_pct) then pct = tonumber(o_pct) end

            local o_dl = clean_line:match("(%d+%.?%d*%s*[KMG]?B%s*/%s*%d+%.?%d*%s*[KMG]?B)")
            if o_dl then dl_str = o_dl end

            local o_speed = clean_line:match("(%d+%.?%d*%s*[KMG]?B/s)")
            if o_speed then speed_str = o_speed end

            -- A unit letter is required: a bare trailing number is a byte count
            local o_eta = clean_line:match("%s+(%d+[%dhms]*[hms])%s*$")
            if o_eta then eta_str = o_eta end
        end

        -- 2. MLX / HuggingFace file progress - Extremely strict matching
        for total in clean_line:gmatch("Fetching (%d+) files") do
            M._total_files = tonumber(total)
        end

        local found_files = false
        local padded_line = " " .. clean_line .. " "

        -- Primary match: tqdm format with pipe and bracket, e.g., "| 4/10 ["
        for a, b in padded_line:gmatch("|%s*(%d+)%s*/%s*(%d+)%s*%[") do
            if not M._total_files or tonumber(b) == M._total_files then
                local num_a = tonumber(a) or 0
                local num_b = tonumber(b) or 1
                if num_a <= num_b then
                    local last_a = M._last_file_count and tonumber(M._last_file_count:match("(%d+)%s*/")) or -1
                    -- Prevent visual regressions if terminal artifacts jump backwards
                    if num_a >= last_a then
                        file_count_str = a .. "/" .. b
                        M._last_file_count = file_count_str
                        if not M._total_files then M._total_files = num_b end
                        found_files = true
                    end
                end
            end
        end

        -- Secondary fallback: Look for X/Y anywhere, BUT strictly bounded to prevent file size collision
        if not found_files and M._total_files then
            -- [^%.%w] strictly forbids dots and letters immediately around the numbers
            for a, b in padded_line:gmatch("[^%.%w](%d+)%s*/%s*(%d+)[^%.%w]") do
                if tonumber(b) == M._total_files then
                    local num_a = tonumber(a) or 0
                    local last_a = M._last_file_count and tonumber(M._last_file_count:match("(%d+)%s*/")) or -1
                    if num_a >= last_a and num_a <= M._total_files then
                        file_count_str = a .. "/" .. b
                        M._last_file_count = file_count_str
                        found_files = true
                    end
                end
            end
        end

        if not file_count_str and M._last_file_count then
            file_count_str = M._last_file_count
        end
    elseif M._last_file_count then
        file_count_str = M._last_file_count
    end

    -- The Python size-watcher emits __FILECOUNT__:N, the number of files it has finished
    -- writing, the same figure as the tqdm "N/total" frames. Anti-regression: never go backwards.
    if type(python_file_count) == "number" and python_file_count > 0 then
        local display_count = python_file_count
        local total_files   = M._total_files
        if total_files and display_count > total_files then display_count = total_files end
        local last_a = M._last_file_count and tonumber(M._last_file_count:match("^(%d+)")) or -1
        if display_count > last_a then
            local total_str = total_files and tostring(total_files) or "?"
            file_count_str = tostring(display_count) .. "/" .. total_str
            M._last_file_count = file_count_str
        end
    end

    -- Cap at 99% during download: 100% is reserved exclusively for done()
    pct = math.min(math.max(0, pct), 99)

    note_progress(string.format("u|%d|%s|%s", math.floor(pct), tostring(dl_str), tostring(file_count_str)))
    tell_percent(math.floor(pct))

    local js = string.format("update(%d,%s,%s,%s,%s)",
        math.floor(pct), js_str(dl_str), js_str(speed_str), js_str(eta_str), js_str(file_count_str))

    eval(js, "update")
    if not _log_shown then
        _log_shown = true
        eval("showLog()", "showLog")
    end
    if type(raw_line) == "string" and raw_line ~= "" then
        local normalized = raw_line:gsub("\r\n", "\n"):gsub("\r", "\n")
        for line in normalized:gmatch("([^\n]+)") do
            if line ~= "" then
                eval("addLog(" .. js_str(line) .. ")", "addLog")
            end
        end
    end
end

--- Finalizes the download UI state (download mode).
--- @param success boolean True if download was successful.
--- @param _model_name string The name of the downloaded model.
--- @param error_kind string|nil Error kind metadata for contextual actions.
function M.complete(success, _model_name, error_kind)
    if not require_active_operation() then return false end

    local is_ok = success == true
    local msg   = is_ok and i18n.get("download_window.done_success") or i18n.get("download_window.done_failed")
    local js    = string.format("done(%s,%s,%s); showLog()", is_ok and "true" or "false", js_str(msg), js_str(error_kind))

    eval(js, "done")

    if is_ok then
        -- Capture the session BEFORE arming, and hide only if it is unchanged.
        -- This window is shared: a four-second timer belonging to a finished
        -- operation otherwise closes whatever unrelated operation happens to own
        -- the window when it fires. The session identity exists for exactly this
        -- and was applied to one deferred-hide site; these two never got it.
        local sid = M.session_id()
        DeferredWork.after(require("core.timing.engine.timings").sec("ui", "download_window_hide_delay_ms"), function()
            if M.session_id() ~= sid then
                Logger.debug(LOG, "Auto-hide skipped: the window now belongs to a newer operation.")
                return
            end
            pcall(M.hide)
        end, "download_window.success_dismiss")
    end
end


--- ======================================================
--- ====== 4.2) Bootstrap mode (engine install API) ======
--- ======================================================

--- Updates the current step label (the second, brighter line). Use this
--- on every macro-step boundary (e.g. "Installation de uv…").
--- @param label string French step description.
function M.set_step(label)
    if not require_active_operation() then return false end
    if type(label) ~= "string" then return end
    Logger.debug(LOG, "Step: %s", label)
    note_progress("s|" .. label)
    eval(string.format("setStep(%s)", js_str(label)), "setStep")
end

--- Updates the verbose detail line (third, dimmed monospaced line). Use
--- this on every stdout/stderr line received from the subprocess.
--- @param text string Raw verbose output.
function M.set_detail(text)
    if not require_active_operation() then return false end
    if type(text) ~= "string" then return end
    eval(string.format("setDetail(%s)", js_str(text)), "setDetail")
end

--- Appends a single line to the scrollable terminal log area. Use during
--- bootstrap to mirror every stdout/stderr line from the subprocess so
--- the user sees the real install progress (uv resolution, wheel
--- downloads, etc.), not just the highest-level step.
--- @param text string One line of subprocess output.
function M.append_log(text)
    if not require_active_operation() then return false end
    if type(text) ~= "string" or text == "" then return end
    note_progress("l|" .. text)
    eval(string.format("addLog(%s)", js_str(text)), "addLog")
end

-- The states a step log line may have (keyboard/engine/runtime/install_step_log.lua).
local STEP_LOG_STATES = { running = true, done = true, failed = true, cancelled = true }

--- Replaces the log area with a live step log: one line per step or action,
--- the running one highlighted and a failed one in red (field report
--- 2026-12-18: the remap engine install left the area black and empty).
--- @param lines table Array of { state, text }, oldest first.
--- @return boolean|nil sent False when refused.
function M.set_step_log(lines)
	if not require_active_operation() then return false end
	if type(lines) ~= "table" then
		Logger.warn(LOG, "Invalid step log was refused.")
		return false
	end
	local items = {}
	for index, line in ipairs(lines) do
		if type(line) ~= "table" or not STEP_LOG_STATES[line.state] or type(line.text) ~= "string" then
			Logger.warn(LOG, "Invalid step log line %d was refused.", index)
			return false
		end
		items[#items + 1] = "[" .. js_str(line.state) .. "," .. js_str(line.text) .. "]"
	end
	local code = "setStepLog([" .. table.concat(items, ",") .. "])"
	note_progress("g|" .. code)
	eval(code, "setStepLog")
end

--- Updates the bootstrap progress bar fill. Pass nil for indeterminate.
--- @param pct number|nil Percentage in [0, 100], or nil for indeterminate.
function M.set_progress(pct)
    if not require_active_operation() then return false end
    if pct ~= nil and (type(pct) ~= "number" or pct ~= pct or pct < 0 or pct > 100) then
        Logger.warn(LOG, "Invalid bootstrap progress was refused.")
        return false
    end
    note_progress("p|" .. tostring(pct))
    -- The model selector page shows a runtime install's progress in its group.
    if pct ~= nil and pct < 100 then tell_percent(math.floor(pct)) end
    eval(string.format("setProgress(%s)", pct == nil and "null" or tostring(pct)), "setProgress")
end

--- Shows a transfer from its raw byte counts: the shared page words them
--- (_shared/ui/transfer_progress.js) as on every system, filling the bar and
--- the detail line of an install kind or the size, speed and time-left lines
--- of a download kind.
--- @param done number Bytes received so far.
--- @param total number|nil Bytes expected, nil when unknown.
--- @return boolean|nil sent False when refused.
function M.transfer(done, total)
    if not require_active_operation() then return false end
    local function count(value) return type(value) == "number" and value >= 0 and value % 1 == 0 and value < 2 ^ 53 end
    if not count(done) or (total ~= nil and (not count(total) or total == 0)) then
        Logger.warn(LOG, "Invalid transfer counts were refused.")
        return false
    end
    note_progress(string.format("t|%d", done))
    -- Capped as in M.update: 100% is reserved for done().
    if total then tell_percent(math.min(math.floor(done * 100 / total), 99)) end
    eval(string.format("updateTransfer(%d,%s)", done, total and string.format("%d", total) or "null"), "updateTransfer")
end

--- Switches the UI to "error" presentation: red accent, error step color,
--- and an automatic dismiss after the shared error auto-dismiss delay.
--- @param msg string Short French error message (one line).
function M.set_error(msg)
	if _wv and not require_active_operation() then return false end
    if not _wv then
        -- Surface the error in logs so it never goes silent
        Logger.error(LOG, "set_error called with no active UI: %s", tostring(msg))
        return
    end
    local text = type(msg) == "string" and msg or i18n.get("download_window.error_unknown")
    Logger.warn(LOG, "Progress UI flipped to error state: %s", text)
    eval(string.format("setError(%s)", js_str(text)), "setError")
    -- Same session capture as M.complete: "_wv is non-nil" only proves SOME
    -- window is open, not that it is still this operation's.
    local sid = M.session_id()
    DeferredWork.after(error_auto_dismiss_sec(), function()
        if not _wv then return end
        if M.session_id() ~= sid then
            Logger.debug(LOG, "Error auto-dismiss skipped: the window now belongs to a newer operation.")
            return
        end
        pcall(M.hide)
    end, "download_window.error_dismiss")
end

return M
