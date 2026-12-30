--- clipboard/engine/history_place.lua

--- ==============================================================================
--- MODULE: Clipboard History Place (macOS)
--- DESCRIPTION:
--- Tells where a copy was made: the application in front, whether it is one the
--- history leaves out, whether the field holds a password and whether the window
--- is private.
---
--- FEATURES & RATIONALE:
--- 1. Fails closed: a field nobody could classify counts as a password field, and
---    the window of an application that does not answer as a private one.
--- 2. The Accessibility reads are made at a copy only, never at each look, and
---    not on an application known not to answer (accessibility_permission.lua).
--- ==============================================================================

local M = {}

local AccessibilityPermission = require("onboarding.adapters.accessibility_permission")
local i18n = require("core.i18n.engine.i18n")
local PrivacyContext = require("metrics.engine.privacy.context")
local PrivateWindow = require("metrics.engine.view.private_window")
local RunningApplication = require("platform.focus.running_application")
local SecureFields = require("platform.focus.secure_field_detector")
local TimerScheduler = require("core.events.timer_scheduler")
local WindowInfo = require("platform.focus.window_info")

local NANOSECONDS = 1e9

--- The application in front.
--- @return table front { pid, app = its bundle, label = its name, secure = whether
---   nothing copied there is recorded, own = whether it is the driver }
function M.front()
	local ok, front = pcall(function()
		local app = RunningApplication.frontmost()
		if not app then return nil end
		local name, bundle = app:name(), app:bundleID()
		return { pid = app:pid(), app = bundle or "", label = name or "", own = RunningApplication.is_current(app),
			secure = SecureFields.isSecureApp(name) or PrivacyContext.is_system_auth(bundle) }
	end)
	-- Nobody can say where the copy was made: it is not recorded.
	return ok and front or { app = "", label = "", own = false, secure = true }
end

--- The word a private window carries in the user's language.
local function private_words()
	local word = i18n.get("keystats.category_private")
	return word ~= "keystats.category_private" and { word } or nil
end

--- Describes the place of a copy.
--- @param front table See `front`.
--- @return table place { app, label, password, private } (history.lua `copy`)
function M.describe(front)
	local place = { app = front.app, label = front.label, password = true, private = true }
	if not AccessibilityPermission.is_askable(front.pid) then return place end
	local started = TimerScheduler.now_ns()
	SecureFields.refresh()
	place.password = SecureFields.isSecureField() == true
	if AccessibilityPermission.note_read(front.pid, (TimerScheduler.now_ns() - started) / NANOSECONDS) then return place end
	started = TimerScheduler.now_ns()
	place.private = PrivateWindow.matches(WindowInfo.getFocused().windowTitle, private_words())
	AccessibilityPermission.note_read(front.pid, (TimerScheduler.now_ns() - started) / NANOSECONDS)
	return place
end

return M
