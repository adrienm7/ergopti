--- keyboard/ui/runtime_install_progress.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress Presenter
--- DESCRIPTION:
--- Shows every step of the remap engine install the user would otherwise not
--- see (field report 2026-12-16): the shared progress window names the step
--- as « step N of M », measures the artifact download, and turns red on a
--- failure; the menu bar shows the step next to the logo with a tooltip that
--- says an install is running. It only listens to
--- keyboard/engine/runtime/install_progress.lua.
---
--- FEATURES & RATIONALE:
--- 1. One Attach: the remap facade attaches it once per launch; a second
---    attach is a defect and raises.
--- 2. The Window Is The Session's: every later event is applied only while the
---    shared window still belongs to this session, so a model download that
---    took the window is never overwritten or closed.
--- 3. Failure Says What To Do: the window names the failed step; a part with a
---    retry (the artifact fetch, the approval watch) also gets a dialog with
---    « Retry » and the log path. The install's own dialog
---    (ai/ui/owned_runtime_install.lua) reports its failures itself.
--- 4. Deferred Dialog: events arrive from task callbacks, where no modal may
---    run, so the dialog goes through the deferred work queue.
--- 5. Live Step Log: the window's log area lists every step and every action
---    inside it as it starts and ends, with its duration, the download's bytes
---    and speed, and on a failure the failing line in red with its reason and
---    the log path (keyboard/engine/runtime/install_step_log.lua, field report
---    2026-12-18: the area stayed black and empty). The menu bar names the
---    same current action.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local i18n   = require("core.i18n.engine.i18n")
local Progress = require("keyboard.engine.runtime.install_progress")
local StepLog = require("keyboard.engine.runtime.install_step_log")

local LOG = "remap.install_progress_ui"

--- The shared window kind (updater/ui/download_window/init.lua PRESETS).
M.KIND = "remap_runtime_install"

--- The menu bar glyph before « N/M ».
M.MENUBAR_GLYPH = "⚙︎"

local _deps = nil
local _unsubscribe = nil
local _window_session = nil
local _timer = nil
local _log = nil




-- =====================================
-- =====================================
-- ======= 1/ Internal Helpers =========
-- =====================================
-- =====================================

--- The real Mac's dependencies, resolved when attached.
--- @return table deps
local function default_deps()
	local TimerScheduler = require("core.events.timer_scheduler")
	local FileSystem = require("core.fs.adapters.file_system")
	return {
		window = require("updater.ui.download_window"),
		every = function(seconds, fn) return TimerScheduler.every(seconds, fn) end,
		cancel = function(handle) return TimerScheduler.cancel(handle) end,
		frame_sec = require("core.timing.engine.timings").sec("ui", "download_progress_frame_ms"),
		size = function(path)
			local status, attributes = FileSystem.path_status(path)
			if status ~= "present" or type(attributes) ~= "table" then return nil end
			return type(attributes.size) == "number" and attributes.size or nil
		end,
		defer = function(fn, label) return require("core.timing.engine.deferred_work").after(0, fn, label) end,
		alert = function(...) return require("core.ui.engine.dialog_util").block_alert(...) end,
		menubar = function(text, tooltip)
			local loaded, menu = pcall(require, "menu.ui")
			if loaded and type(menu) == "table" and type(menu.set_status_text) == "function" then
				menu.set_status_text(text, tooltip)
			end
		end,
		log_path = function() return Logger.today_log_path() end,
		now = function() return TimerScheduler.awake_time() end,
	}
end

--- The localized label of a step.
--- @param step string One of Progress.STEPS.
--- @return string label
local function step_label(step)
	return i18n.get("karabiner.install_progress.step." .. step)
end

--- The localized label of an action inside a step.
--- @param note string One of Progress.NOTES.
--- @return string label
local function note_label(note)
	return i18n.get("karabiner.install_progress.note." .. note)
end

--- Stops the download measure.
local function stop_measure()
	if _timer then
		_deps.cancel(_timer)
		_timer = nil
	end
end

--- Whether the shared window still shows this session.
--- @return boolean owned
local function window_owned()
	return _window_session ~= nil and _deps.window.session_id() == _window_session
		and _deps.window.is_active() == true
end

--- Shows the step log in the window, when the window is this session's.
local function render_log()
	if not _log or not window_owned() then return end
	_deps.window.set_step_log(StepLog.render(_log.lines(), _deps.now(), {
		format = function(key, ...) return i18n.format(key, ...) end,
		step_label = step_label,
		reason = function(reason) return require("ai.ui.owned_runtime_install").reason_sentence(reason) end,
		log_path = function() return tostring(_deps.log_path()) end,
	}))
end

--- Opens the window for a session that has none yet.
--- @return boolean shown
local function ensure_window()
	if window_owned() then return true end
	local shown = _deps.window.show({
		kind = M.KIND,
		-- The administrator install cannot be stopped from here: Cancel only hides the window.
		on_cancel = function()
			Logger.info(LOG, "Install progress window hidden by the user; the install goes on.")
			_window_session = nil
			_deps.window.hide()
		end,
	})
	if shown ~= true then
		Logger.error(LOG, "The install progress window did not open; the menu bar still shows the step.")
		_window_session = nil
		return false
	end
	_window_session = _deps.window.session_id()
	return true
end

--- Shows one step.
--- @param event table A step event.
local function show_step(event)
	stop_measure()
	_deps.menubar(string.format("%s %d/%d", M.MENUBAR_GLYPH, event.index, event.total),
		i18n.format("karabiner.install_progress.tray_tip", event.index, event.total, step_label(event.step)))
	if not ensure_window() then return end
	_deps.window.set_step(i18n.format("karabiner.install_progress.step_line", event.index, event.total,
		step_label(event.step)))
	local transfer = event.transfer
	if not transfer then
		_deps.window.set_progress(math.floor((event.index - 1) * 100 / event.total))
		return
	end
	_deps.window.transfer(0, transfer.bytes)
	_timer = _deps.every(_deps.frame_sec, function()
		if not window_owned() then return stop_measure() end
		local bytes = _deps.size(transfer.path)
		if bytes then
			_deps.window.transfer(math.min(math.floor(bytes), transfer.bytes), transfer.bytes)
			_log.transfer(bytes)
		end
		render_log()
	end)
end

--- Offers « Retry » after a failure of a part that has one.
--- @param event table A failed event with a retry.
local function offer_retry(event)
	local retry_label = i18n.get("karabiner.install_progress.retry")
	-- The reason is a stable token, never shown: the user reads its sentence (field report 2026-12-16).
	local body = i18n.format("karabiner.install_progress.failed_body", step_label(event.step),
		require("ai.ui.owned_runtime_install").reason_sentence(event.reason))
		.. "\n\n" .. i18n.format("karabiner.install_progress.log_hint", tostring(_deps.log_path()))
	if event.origin == "approval" then
		body = i18n.get("karabiner.install_progress.approval_timeout") .. "\n\n"
			.. i18n.format("karabiner.install_progress.log_hint", tostring(_deps.log_path()))
	end
	local committed = _deps.defer(function()
		local clicked = _deps.alert(i18n.get("karabiner.install_progress.window_title"), body, retry_label,
			i18n.get("common.later"), "warning")
		if clicked ~= retry_label then
			Logger.info(LOG, "Install retry after the %s failure postponed by the user.", event.origin)
			return
		end
		Logger.info(LOG, "Install retry after the %s failure requested by the user.", event.origin)
		event.retry()
	end, "runtime_install_progress.retry")
	if committed ~= true then
		Logger.error(LOG, "The %s failure could not be shown to the user.", event.origin)
	end
end

--- Applies one event of the install.
--- @param event table Progress event.
local function on_event(event)
	if event.kind == Progress.EVENT.STEP and not _log then _log = StepLog.new(_deps.now) end
	if _log then _log.apply(event) end
	if event.kind == Progress.EVENT.STEP then
		show_step(event)
		return render_log()
	end
	if event.kind == Progress.EVENT.NOTE then
		if event.outcome == "running" then
			_deps.menubar(string.format("%s %d/%d", M.MENUBAR_GLYPH, event.index, event.total),
				i18n.format("karabiner.install_progress.tray_tip", event.index, event.total, note_label(event.note)))
		end
		return render_log()
	end
	render_log()
	_log = nil
	stop_measure()
	_deps.menubar(nil, nil)
	local owned = window_owned()
	if event.kind == Progress.EVENT.DONE then
		if owned then
			_deps.window.set_progress(100)
			_deps.window.set_step(i18n.get("karabiner.install_progress.done"))
			_deps.window.complete(true)
		end
	elseif event.kind == Progress.EVENT.FAILED then
		if owned then
			_deps.window.set_error(i18n.format("karabiner.install_progress.failed_line", step_label(event.step)))
		end
		if type(event.retry) == "function" then offer_retry(event) end
	elseif owned then
		-- Cancelled or released: the next part, if any, is the user's choice.
		_deps.window.hide()
	end
	_window_session = nil
end




-- ===============================
-- ===============================
-- ======= 2/ Public API =========
-- ===============================
-- ===============================

--- Starts showing the install progress. Called once per launch.
--- @param deps table|nil Injected dependencies (tests); the real Mac's otherwise.
function M.attach(deps)
	if _unsubscribe then error("runtime_install_progress.attach(): already attached", 2) end
	Logger.start(LOG, "Attaching the remap engine install progress…")
	_deps = deps or default_deps()
	for _, name in ipairs({ "every", "cancel", "size", "defer", "alert", "menubar", "log_path", "now" }) do
		assert(type(_deps[name]) == "function", "Missing install progress dependency: " .. name)
	end
	assert(type(_deps.window) == "table" and type(_deps.window.set_step_log) == "function",
		"Missing install progress dependency: window with set_step_log")
	_unsubscribe = Progress.subscribe(function(event)
		local applied, failure = xpcall(on_event, debug.traceback, event)
		if not applied then Logger.error(LOG, "Install progress event %s failed: %s", event.kind, tostring(failure)) end
	end)
	Logger.success(LOG, "Remap engine install progress attached.")
end

--- Stops showing the install progress (tests and shutdown).
function M.detach()
	if not _unsubscribe then return end
	stop_measure()
	_unsubscribe()
	_unsubscribe, _deps, _window_session, _log = nil, nil, nil, nil
	Logger.info(LOG, "Remap engine install progress detached.")
end

return M
