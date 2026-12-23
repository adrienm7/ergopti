--- updater/ui/update_check.lua

--- ==============================================================================
--- MODULE: Update Check Window (macOS host)
--- DESCRIPTION:
--- Hosts the shared update-check page (_shared/ui/update_check) in a centered
--- WKWebView: the About menu's "Check for updates" row opens it, the Lua
--- driver checks the subscribed channel (updater/engine/auto_check.lua), and
--- the window shows "checking", then the answer and the other channels with a
--- newer release.
---
--- FEATURES & RATIONALE:
--- 1. Lua owns the check, Sparkle only installs: the Update button hands the
---    offered channel to the launcher (updater/adapters/update_launcher.lua), whose
---    Sparkle controller verifies, downloads, installs and relaunches.
--- 2. The page's actions and phases are the shared session's
---    (_shared/updater/engine/check_session.lua), identical on Linux; this module
---    only creates the window, forwards messages and wires the driver's owners.
--- 3. Singleton: a second click focuses the open window and checks again, over
---    the owners of the menu session that asked. Only the exact window this
---    module created receives pushes, so a late callback of a closed window
---    never writes into its successor.
--- 4. Release notes: Sparkle's own dialog shows none, so the offered release's
---    changelog is shown in this window by the shared page; this module only
---    names the repository and opens the links the session approved.
--- 5. Nothing here runs on the typing path; the check is asynchronous.
--- ==============================================================================

local M = {}

local hs             = hs
local Logger         = require("core.logger.engine.logger")
local DeferredWork   = require("core.timing.engine.deferred_work")
local i18n           = require("core.i18n.engine.i18n")
local Paths          = require("core.fs.engine.paths")
local Json           = require("core.text.engine.json")
local CheckSession   = require("updater.engine.check_session")
local Updater        = require("updater.engine")
local UpdateLauncher = require("updater.adapters.update_launcher")
local WebviewResult  = require("core.ui.adapters.webview_result")

local LOG = "update_check"

-- Name of the page's message handler (_shared/ui/host_bridge.js catalogue)
local BRIDGE_NAME = "update_check_bridge"

-- The exact window this module created, and its session.
local _webview = nil
local _session = nil
local _open_revision = 0
local _retiring_window = nil
local _settling_retired_window = false
local _controller = nil
local _releasing_controller = false





-- ================================
-- ================================
-- ======= 1/ Page plumbing =======
-- ================================
-- ================================

--- Evaluates window.receiveUpdateCheck(message) in the exact window.
--- @param view any The window the push is meant for.
--- @param message table
--- @return boolean pushed
local function push_to(view, message)
	if view == nil or view ~= _webview then return false end
	local ok, encoded = pcall(Json.encode, message)
	if not ok or type(encoded) ~= "string" then
		Logger.error(LOG, "An update-check message could not be encoded.")
		return false
	end
	if view ~= _webview then return false end
	local failed, completed, reported = false, false, false
	local function report(category)
		if view ~= _webview or reported then return end
		reported = true
		-- WebKit errors may include the evaluated payload; retain fixed metadata only
		Logger.error(LOG, "Update-check JavaScript %s.", category)
	end
	local submitted, result = pcall(function()
		return view:evaluateJavaScript("if(window.receiveUpdateCheck)window.receiveUpdateCheck(" .. encoded .. ")",
			function(_, script_error)
				if completed then return end
				completed = true
				if WebviewResult.is_error(script_error) then
					failed = true
					report("execution failed")
				end
			end)
	end)
	if not submitted or result ~= view then
		completed = true
		report(submitted and "submission refused" or "submission raised")
		return false
	end
	return view == _webview and not failed
end

--- Forgets the window's session: a late answer of its check shows nothing.
local function retire_session(expected)
	local owned = expected or _session
	if _session == owned then _session = nil end
	if owned ~= nil then owned.retire() end
end

--- Releases the exact callback only after native acknowledgement.
--- @param controller userdata|table|nil Exact callback owner to release.
--- @return boolean released A refused controller remains cleanup-only.
local function release_controller(controller)
	if _releasing_controller then return false end
	if controller == nil or _controller ~= controller then return true end
	_releasing_controller = true
	local ok, result = pcall(controller.setCallback, controller, nil)
	local released = ok and result == controller
	if released then
		if _controller == controller then _controller = nil end
	else
		Logger.error(LOG, "The update-check callback release did not commit; exact controller retained: %s.", tostring(result))
	end
	_releasing_controller = false
	return released
end

--- Settles the exact unpublished candidate before another window may open.
--- @return boolean settled Native retirement committed or already consumed it.
local function settle_retired_window()
	if _settling_retired_window then return false end
	local view = _retiring_window
	if not view then return true end
	_settling_retired_window = true
	local ok, err = pcall(function()
		-- Native userdata_gc removes its metatable before releasing the window.
		-- A wrapper may then raise; never send another method to that userdata.
		if getmetatable(view) ~= nil then return view:delete() end
	end)
	local settled = (ok and err ~= false) or getmetatable(view) == nil
	if not ok or err == false then
		Logger.error(LOG, "The update-check candidate cleanup raised: %s.", tostring(err))
	end
	_settling_retired_window = false
	if settled and _retiring_window == view then _retiring_window = nil end
	return settled
end

--- Closes the window this module created.
local function close_window()
	local view, controller = _webview, _controller
	_webview = nil
	retire_session()
	if view ~= nil then
		local ok, err = pcall(function() view:delete() end)
		if not ok then Logger.error(LOG, "The update-check window did not close: %s.", tostring(err)) end
		Logger.info(LOG, "Update-check window closed.")
	end
	release_controller(controller)
end

--- Opens today's log in the default application.
--- @return boolean opened
local function open_today_log()
	local ShellRunner = require("core.process.adapters.shell_runner")
	return require("diagnostics.ui.log_openers").open_today_log(function(target) return (ShellRunner.open(target)) end)
end

--- The session of one window, bound to that exact window and the menu's owners.
--- @param view any The window.
--- @param ctx table { checks, channel_owner, on_change }
--- @return table session
local function session_for(view, ctx)
	local function changed()
		if type(ctx.on_change) ~= "function" then return end
		local ok, err = pcall(ctx.on_change)
		if not ok then Logger.error(LOG, "The menu refresh after an update check raised: %s.", tostring(err)) end
	end
	return CheckSession.new({
		push = function(message) return push_to(view, message) end,
		check = function(channel, on_result)
			if type(ctx.checks) ~= "table" or type(ctx.checks.check_now) ~= "function" then
				Logger.error(LOG, "No automatic-check owner: the update check cannot run.")
				return false
			end
			return ctx.checks.check_now(channel, function(result)
				on_result(result)
				changed()
			end)
		end,
		channel = function() return ctx.channel_owner.get() end,
		current = Updater.current_version,
		set_channel = function(id)
			local committed = ctx.channel_owner.set(id) == true
			if committed then changed() end
			return committed
		end,
		-- The window's Update button is the decision: Sparkle installs the
		-- release it named with no prompt of its own (one-click-install).
		install = function(result) return UpdateLauncher.request_install(result.channel, result.latest) end,
		open_changelog = function(channel)
			return require("updater.ui.changelog").open({ channel = channel, channel_owner = ctx.channel_owner }) == true
		end,
		report = function(result, on_complete, is_current)
			if not is_current() then return end
			return require("diagnostics.ui.error_dialog").report({
				kind = "error",
				module = "updater",
				message = string.format("Update check failed on channel %s: %s", tostring(result.channel),
					tostring(result.detail)),
				time = os.date("%Y-%m-%d %H:%M:%S"),
			}, on_complete, is_current)
		end,
		-- The notes pane's links: the session checked them against the repository
		repository = function() return { owner = Updater.GH_OWNER, repo = Updater.GH_REPO } end,
		open_url = function(url) return require("core.ui.ui.builder").open_http_url(url) == true end,
		open_log = open_today_log,
		close = function() if view == _webview then close_window() end end,
		log_path = Logger.today_log_path,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
	})
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Opens the update-check window and checks the subscribed channel, or checks
--- again in the window already open.
--- @param ctx table { checks, channel_owner, on_change }: the menu session's
---   automatic-check owner and channel owner, and the menu refresh.
--- @return boolean opened
function M.open(ctx)
	if _releasing_controller then return false end
	if not settle_retired_window() then return false end
	if _webview == nil and not release_controller(_controller) then return false end
	_open_revision = _open_revision + 1
	local revision = _open_revision
	if type(ctx) ~= "table" or type(ctx.channel_owner) ~= "table" then
		Logger.error(LOG, "The update-check window needs the menu session's channel owner.")
		return false
	end
	local ok_ui, ui_builder = pcall(require, "core.ui.ui.builder")
	if not ok_ui then
		Logger.error(LOG, "The update-check window cannot open: ui_builder is unavailable.")
		return false
	end
	if revision ~= _open_revision or package.loaded["updater.ui.update_check"] ~= M then return false end
	if _webview ~= nil then
		local view = _webview
		ui_builder.force_focus(view, false, { is_current = function()
			return rawequal(_webview, view)
		end })
		if revision ~= _open_revision or _webview ~= view then return false end
		retire_session()
		if revision ~= _open_revision or _webview ~= view then return false end
		_session = session_for(view, ctx)
		_session.start()
		return true
	end
	Logger.start(LOG, "Opening the update-check window…")
	local geo = ui_builder.get_app_geometry("update_check")
	if not geo then
		Logger.error(LOG, "No geometry for 'update_check' in apps.manifest.json; the window cannot open.")
		return false
	end
	local ok_uc, uc = pcall(hs.webview.usercontent.new, BRIDGE_NAME)
	if not ok_uc or not uc then
		Logger.error(LOG, "The update-check message channel could not be created.")
		return false
	end
	local candidate, candidate_session = nil, nil
	_controller = uc
	local bound, binding = pcall(uc.setCallback, uc, function(message)
		if candidate == nil or candidate ~= _webview or _session == nil then return end
		_session.on_message(type(message) == "table" and message.body or nil)
	end)
	if not bound or binding ~= uc then
		release_controller(uc)
		Logger.error(LOG, "The update-check callback binding did not commit: %s.", tostring(binding))
		return false
	end
	local masks = hs.webview.windowMasks
	local factory_ok, factory_result = xpcall(function()
		return ui_builder.show_webview({
			delete_on_close = true,
			frame = ui_builder.get_centered_frame(geo.width, geo.height),
			title = i18n.get("update_check.window_title"),
			style_masks = (masks["titled"] or 1) + (masks["closable"] or 2),
			usercontent = uc,
			allow_new_windows = false,
			assets_dir = (Paths.shared("ui/update_check") or "") .. "/",
			on_close = function()
				if candidate ~= nil and candidate == _webview then
					local owned_session = _session
					_webview = nil
					retire_session(owned_session)
					release_controller(uc)
				end
			end,
			on_webview_created = function(owned)
				if _webview ~= nil or revision ~= _open_revision then return false end
				candidate = owned
				_webview = owned
				candidate_session = session_for(owned, ctx)
				_session = candidate_session
				return true
			end,
			schedule_after = function(delay, callback, label)
				return DeferredWork.after(delay, callback, label or "update_check.webview")
			end,
			is_current = function() return candidate ~= nil and candidate == _webview end,
		})
	end, debug.traceback)
	local view = factory_ok and factory_result or nil
	if revision ~= _open_revision then return false end
	if view == nil or view ~= candidate or _session ~= candidate_session then
		if _webview == candidate then
			_retiring_window = candidate
			_webview = nil
			_settling_retired_window = true
			retire_session(candidate_session)
			_settling_retired_window = false
			settle_retired_window()
		end
		release_controller(uc)
		Logger.error(LOG, "The update-check window could not be created: %s.", tostring(factory_result))
		return false
	end
	_session.start()
	Logger.success(LOG, "Update-check window opened.")
	return true
end

-- Test seams: the session factory, the exact-window push and the open window.
M._session_for = session_for
M._push_to = push_to
function M._set_window(view, session) _webview, _session = view, session end
function M._session() return _session end

return M
