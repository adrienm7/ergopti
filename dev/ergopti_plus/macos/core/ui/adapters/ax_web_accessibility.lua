--- core/ui/adapters/ax_web_accessibility.lua

--- ==============================================================================
--- MODULE: Web Content Accessibility Switch (macOS)
--- DESCRIPTION:
--- Chromium and Electron (VS Code, Slack, Discord, Teams, Obsidian, Notion)
--- build their accessibility tree only once an assistive technology asks for
--- it. Without the tree the focused element is the whole window and its caret
--- has no bounds, so the tooltip could only go under the window.
---
--- FEATURES & RATIONALE:
--- 1. AXManualAccessibility is the attribute Electron and Chromium accept from
---    an assistive technology other than VoiceOver: setting it on the
---    application element builds the tree without the side effects of
---    AXEnhancedUserInterface. Every other application refuses it, harmlessly.
--- 2. AXEnhancedUserInterface is VoiceOver's switch. It slows the window
---    animations window managers drive, so it is set only on a Chromium
---    browser that refused AXManualAccessibility.
--- 3. Each application is asked once per process lifetime of the driver: the
---    switch stays on in that application until it quits. The cost is the
---    tree Chromium then keeps up to date, the same one VoiceOver pays for.
--- 4. An application that leaves the request unanswered is reported, so the
---    caller applies the same cooldown as to an unanswered read.
--- ==============================================================================

local M = {}
local hs = hs
local Logger = require("core.logger.engine.logger")
local LOG = "ax_web_accessibility"
local Timings = require("core.timing.engine.timings")

-- Chromium browsers that predate AXManualAccessibility answer only VoiceOver's
-- switch. Electron applications all accept AXManualAccessibility.
local CHROMIUM_BROWSERS = {
	["com.google.Chrome"] = true,
	["com.google.Chrome.beta"] = true,
	["com.google.Chrome.canary"] = true,
	["org.chromium.Chromium"] = true,
	["com.microsoft.edgemac"] = true,
	["com.brave.Browser"] = true,
	["com.vivaldi.Vivaldi"] = true,
	["com.operasoftware.Opera"] = true,
	["company.thebrowser.Browser"] = true,
}

-- Bound of the set of applications already asked: a long session that meets
-- many processes starts the set again rather than growing it without end.
local MAX_ASKED = Timings.count("tooltip", "web_accessibility_max_asked_apps")

local _asked = {}
local _asked_count = 0

--- Whether an error names a read the application left unanswered.
--- @param err any
--- @param unanswered_error string The messaging failure text.
--- @return boolean
local function is_unanswered(err, unanswered_error)
	return type(err) == "string" and err:find(unanswered_error, 1, true) ~= nil
end

--- Sets one boolean attribute on an application element.
--- @return boolean set
--- @return any err
local function set_true(element, attribute)
	local called, result, err = pcall(element.setAttributeValue, element, attribute, true)
	if not called then return false, result end
	return result ~= nil, err
end

--- The application element of a process, when its attributes can be set.
--- @param pid number The application's pid.
--- @return userdata|table|nil app
local function settable_application(pid)
	local loaded, ax_engine = pcall(require, "hs.axuielement")
	if not loaded or type(ax_engine) ~= "table" or type(ax_engine.applicationElementForPID) ~= "function" then return nil end
	local found, app = pcall(ax_engine.applicationElementForPID, pid)
	if not found or type(app) ~= "table" and type(app) ~= "userdata" then return nil end
	return type(app.setAttributeValue) == "function" and app or nil
end

--- An application's bundle identifier, without an Accessibility read.
--- @param pid number
--- @return string|nil
local function bundle_id_of(pid)
	local ok, bundle = pcall(function()
		local app = hs.application.applicationForPID(pid)
		return app and app:bundleID() or nil
	end)
	return ok and type(bundle) == "string" and bundle or nil
end

--- Turns on the accessibility tree of a web-content application, once.
--- @param pid number The frontmost application's pid.
--- @param unanswered_error string The messaging failure text.
--- @return string status "asked_before", "manual", "enhanced", "unsupported" or "unanswered".
function M.ensure(pid, unanswered_error)
	if type(pid) ~= "number" then return "unsupported" end
	if _asked[pid] then return "asked_before" end
	if _asked_count >= MAX_ASKED then _asked, _asked_count = {}, 0 end
	_asked[pid], _asked_count = true, _asked_count + 1
	local app = settable_application(pid)
	if not app then return "unsupported" end
	local bundle_id = bundle_id_of(pid)
	local set, err = set_true(app, "AXManualAccessibility")
	if set then
		Logger.info(LOG, "Accessibility tree of %s turned on (AXManualAccessibility), so its caret can be read.",
			tostring(bundle_id or pid))
		return "manual"
	end
	if is_unanswered(err, unanswered_error) then return "unanswered" end
	if not CHROMIUM_BROWSERS[bundle_id] then return "unsupported" end
	set, err = set_true(app, "AXEnhancedUserInterface")
	if set then
		Logger.info(LOG, "Accessibility tree of %s turned on (AXEnhancedUserInterface), so its caret can be read.",
			tostring(bundle_id))
		return "enhanced"
	end
	if is_unanswered(err, unanswered_error) then return "unanswered" end
	return "unsupported"
end

--- Forgets which applications were asked (tests only).
function M.reset_for_tests()
	_asked, _asked_count = {}, 0
end

return M
