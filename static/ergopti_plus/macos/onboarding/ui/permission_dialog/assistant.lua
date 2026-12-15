--- onboarding/ui/permission_dialog/assistant.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Window
--- DESCRIPTION:
--- The window of the permissions assistant: one row per macOS privacy grant
--- with its live status, why the app needs it and an Allow button, and the
--- one owner of the assistant flow (onboarding/engine/onboarding_permissions.lua).
---
--- FEATURES & RATIONALE:
--- 1. Nothing to read elsewhere: Allow asks macOS for its prompt, opens the
---    exact pane and shows the native panel whose icon is dragged into the
---    list. The row says so in one line, and names the + fallback only when
---    that panel could not open.
--- 2. Live: the flow's poll redraws the rows through one script call; the
---    page is never reloaded, so a click is never lost to a redraw.
--- 3. One entry point for every caller: the menu, the boot's Accessibility
---    wait, the renamed app's first start and a feature a missing grant
---    blocks all call M.open, which raises the open window and moves its
---    focus instead of opening a second one.
--- 4. Floating only before Accessibility: an untrusted process cannot focus
---    a window (see ui_builder.PERMISSION_DIALOG_CHROME), so the boot shows
---    it floating and unfocused; every other caller gets an ordinary window.
--- ==============================================================================

local M = {}

local hs         = hs
local Logger     = require("core.logger.engine.logger")
local i18n       = require("core.i18n.engine.i18n")
local Json       = require("core.text.engine.json")
local ui_builder = require("core.ui.ui.builder")
local Flow       = require("onboarding.engine.onboarding_permissions")
local ControllerPool = require("core.ui.ui.webview_controller_pool").new(function(name)
	return hs.webview.usercontent.new(name)
end, Logger)

local LOG = "permission_assistant"

-- Script message handler the page posts its actions to.
M.BRIDGE = "permission_assistant_bridge"

-- The geometry entry the window shares with the permission dialog.
local GEOMETRY_ID = "permission_dialog"

-- Gap between the window and the left edge of the screen, leaving System
-- Settings, centred, and the drag panel at its right uncovered.
local SCREEN_MARGIN = 40

-- The window: { webview, usercontent, controller_lease }, or nil.
local _window = nil
local _flow = nil





-- ===============================
-- ===============================
-- ======= 1/ Page content =======
-- ===============================
-- ===============================

-- The label of each status, spelled out so every key is visible to the
-- translation audit.
local STATUS_KEYS = {
	[Flow.GRANTED]  = "permission_assistant.status.granted",
	[Flow.MISSING]  = "permission_assistant.status.missing",
	[Flow.UNKNOWN]  = "permission_assistant.status.unknown",
	[Flow.CHECKING] = "permission_assistant.status.checking",
}

-- The name and the reason of each grant of the catalogue (onboarding_permissions.PERMISSIONS).
local ROW_KEYS = {
	accessibility = { name = "permission_assistant.accessibility.name", why = "permission_assistant.accessibility.why" },
	input_monitoring = { name = "permission_assistant.input_monitoring.name",
		why = "permission_assistant.input_monitoring.why" },
	screen_recording = { name = "permission_assistant.screen_recording.name",
		why = "permission_assistant.screen_recording.why" },
	driver_extension = { name = "permission_assistant.driver_extension.name",
		why = "permission_assistant.driver_extension.why" },
	remap_input_monitoring = { name = "permission_assistant.remap_input_monitoring.name",
		why = "permission_assistant.remap_input_monitoring.why" },
}

--- Every translated string the page draws.
--- @param app_name string Name of the app the user allows.
--- @return table strings
function M.strings(app_name)
	local strings = {
		heading = i18n.format("permission_assistant.heading", app_name),
		intro = i18n.get("permission_assistant.intro"),
		allow = i18n.get("permission_assistant.allow"),
		open = i18n.get("permission_dialog.open_settings"),
		optional = i18n.get("permission_assistant.optional"),
		done = i18n.get("permission_assistant.done"),
		restart_body = i18n.get("permission_assistant.restart_body"),
		restart = i18n.get("permission_assistant.restart_button"),
		close = i18n.get("common.close"),
		status = {},
		rows = {},
	}
	for status, key in pairs(STATUS_KEYS) do strings.status[status] = i18n.get(key) end
	for _, def in ipairs(Flow.PERMISSIONS) do
		local keys = ROW_KEYS[def.id]
		if keys == nil then error("permission_assistant: no strings for permission " .. def.id, 2) end
		strings.rows[def.id] = { name = i18n.get(keys.name), why = i18n.get(keys.why) }
	end
	return strings
end

--- The + fallback line of a row whose drag panel did not open.
--- @param id string Permission id.
--- @return string|nil text
local function drag_fallback(id)
	local def = Flow.definition(id)
	if def.drag == nil then return nil end
	local ok, path = pcall(require("onboarding.adapters.privacy_settings_probe").drag_target, def.drag)
	if not ok or type(path) ~= "string" then return nil end
	return i18n.format("permission_assistant.drag_unavailable", path)
end

--- Adds the fallback lines the page shows to a view.
--- @param view table Flow view.
--- @return table view
local function with_fallbacks(view)
	for _, row in ipairs(view.rows) do
		if row.drag_failed then row.fallback = drag_fallback(row.id) end
	end
	return view
end

--- Encodes a value for a script element.
--- @param value any
--- @return string json
local function script_json(value)
	return (Json.encode(value):gsub("</", "<\\/"))
end

local STYLE = table.concat({
	":root{color-scheme:light dark}",
	"html,body{margin:0}",
	"body{font:13px -apple-system,BlinkMacSystemFont,sans-serif;background:Canvas;color:CanvasText;",
	"-webkit-user-select:none;cursor:default;padding:18px 20px}",
	"h1{font-size:15px;font-weight:600;margin:0 0 6px}",
	"p.intro{margin:0 0 14px;line-height:1.45;opacity:.85}",
	".row{display:flex;gap:12px;align-items:center;padding:10px 12px;border-radius:8px;margin-bottom:8px;",
	"border:1px solid rgba(128,128,128,.25)}",
	".row.focused{border-color:AccentColor;box-shadow:0 0 0 1px AccentColor}",
	-- A glyph, not a colour alone, tells each status apart (system colours only).
	".dot{width:18px;flex:none;text-align:center;font-weight:700;color:GrayText}",
	".granted .dot{color:AccentColor}.missing .dot{color:CanvasText}",
	".text{flex:1;min-width:0}.name{font-weight:600}.tag{font-weight:400;opacity:.6;margin-inline-start:6px}",
	".why,.state,.fallback{line-height:1.4;opacity:.8;margin-top:2px}.fallback{opacity:1}",
	".fallback code{font:11px ui-monospace,Menlo,monospace;-webkit-user-select:text;word-break:break-all}",
	".footer{margin-top:12px;display:flex;align-items:center;gap:10px;justify-content:flex-end}",
	".footer p{flex:1;margin:0}",
	"button{font:13px -apple-system,sans-serif;min-width:84px;padding:4px 12px;border-radius:6px;",
	"border:1px solid rgba(128,128,128,.35);background:ButtonFace;color:ButtonText}",
	"button.default{background:AccentColor;color:AccentColorText;border-color:transparent}",
}, "")

-- The page script: draws the rows of a view and posts the user's actions.
local SCRIPT = table.concat({
	"function send(m){try{window.webkit.messageHandlers.", M.BRIDGE, ".postMessage(m);}catch(e){}}",
	"var GLYPHS={granted:'\\u2713',missing:'\\u25CB',unknown:'?',checking:'\\u2026'};",
	"function el(t,c,x){var e=document.createElement(t);if(c)e.className=c;if(x!=null)e.textContent=x;return e;}",
	"function render(v){var S=STRINGS,list=document.getElementById('rows');list.textContent='';",
	"(Array.isArray(v.rows)?v.rows:[]).forEach(function(r){",
	"var row=el('div','row '+r.status+(r.focused?' focused':''));row.appendChild(el('span','dot',GLYPHS[r.status]||'?'));",
	"var t=el('div','text'),n=el('div','name',S.rows[r.id].name);",
	"if(!r.required)n.appendChild(el('span','tag',S.optional));t.appendChild(n);",
	"t.appendChild(el('div','why',S.rows[r.id].why));t.appendChild(el('div','state',S.status[r.status]));",
	"if(r.fallback)t.appendChild(el('div','fallback',r.fallback));row.appendChild(t);",
	"if(r.status!=='granted'){var b=el('button',r.focused?'default':'',r.status==='unknown'?S.open:S.allow);",
	"b.onclick=function(){send({action:'grant',id:r.id});};row.appendChild(b);}",
	"list.appendChild(row);});",
	"var f=document.getElementById('footer');f.textContent='';",
	"if(v.state==='restart'){f.appendChild(el('p','',S.restart_body));var b=el('button','default',S.restart);",
	"b.onclick=function(){send({action:'relaunch'});};f.appendChild(b);}",
	"else if(v.state==='done'){f.appendChild(el('p','',S.done));}",
	"var c=el('button',v.state==='done'?'default':'',S.close);c.onclick=function(){send({action:'close'});};",
	"f.appendChild(c);}",
	"document.addEventListener('keydown',function(e){if(e.key==='Escape'){e.preventDefault();send({action:'close'});}});",
}, "")

--- Builds the page.
--- @param strings table Translated strings from M.strings.
--- @param view table First view of the flow.
--- @return string html
function M.render(strings, view)
	local function escape(text)
		return (tostring(text):gsub("[&<>\"']", {
			["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ["\""] = "&quot;", ["'"] = "&#39;",
		}))
	end
	return table.concat({
		"<!doctype html><html lang=\"", escape(i18n.get_locale()), "\" dir=\"auto\"><head><meta charset=\"utf-8\">",
		"<style>", STYLE, "</style></head><body>",
		"<h1>", escape(strings.heading), "</h1><p class=\"intro\">", escape(strings.intro), "</p>",
		"<div id=\"rows\"></div><div class=\"footer\" id=\"footer\"></div>",
		"<script>var STRINGS=", script_json(strings), ";", SCRIPT, "render(", script_json(view), ");</script>",
		"</body></html>",
	})
end





-- ===============================
-- ===============================
-- ======= 2/ Window ports =======
-- ===============================
-- ===============================

--- Places the window on the left of the main screen, vertically centred.
--- @param geometry table Manifest geometry.
--- @return table frame
local function window_frame(geometry)
	local frame = ui_builder.get_centered_frame(geometry.width, geometry.height)
	local ok, screen_frame = pcall(function() return hs.screen.mainScreen():frame() end)
	if ok and type(screen_frame) == "table" and type(screen_frame.x) == "number" then
		frame.x = screen_frame.x + SCREEN_MARGIN
	end
	return frame
end

--- Releases the window's script bridge once the window is gone.
--- @param window table The window record.
local function release(window)
	if _window == window then _window = nil end
	if window.usercontent ~= nil then
		local ok, err = ControllerPool.release(window.controller_lease)
		if not ok then Logger.error(LOG, "The assistant bridge release did not commit: %s.", tostring(err)) end
		window.usercontent = nil
	end
end

--- Runs one action of the page.
--- @param body any Posted message.
local function on_action(body)
	if _flow == nil or type(body) ~= "table" then return end
	if body.action == "grant" and type(body.id) == "string" and pcall(Flow.definition, body.id) then
		_flow.grant(body.id)
	elseif body.action == "relaunch" then
		_flow.relaunch()
	elseif body.action == "close" then
		_flow.close("user")
	else
		Logger.warn(LOG, "The assistant ignored an unknown action: %s.", tostring(body.action))
	end
end

--- Opens the window.
--- @param view table First view.
--- @param floating boolean Shown before Accessibility is granted.
--- @return boolean shown
local function show_window(view, floating)
	if _window ~= nil then return true end
	local geometry = ui_builder.get_app_geometry(GEOMETRY_ID)
	if geometry == nil then return false end
	local app_path = require("onboarding.adapters.accessibility_permission").grant_app_path()
	local app_name = require("onboarding.ui.permission_dialog").app_name(app_path) or ""
	local lease, usercontent = ControllerPool.reserve("permission_assistant")
	if lease == nil then
		Logger.error(LOG, "The assistant bridge could not be created: %s.", tostring(usercontent))
		return false
	end
	local window = { usercontent = usercontent, controller_lease = lease }
	_window = window
	local built, webview = xpcall(function()
		local bound, detail = ControllerPool.bind(lease, function(message)
			on_action(type(message) == "table" and message.body or nil)
		end)
		if not bound then error("bridge binding did not commit: " .. tostring(detail)) end
		return ui_builder.show_webview({
			frame = window_frame(geometry),
			title = i18n.get("permission_assistant.window_title"),
			usercontent = usercontent,
			html_string = M.render(M.strings(app_name), with_fallbacks(view)),
			inject_i18n = false,
			delete_on_close = true,
			focus = not floating,
			chrome = floating and ui_builder.PERMISSION_DIALOG_CHROME or nil,
			on_close = function()
				window.webview = nil
				if window.closing then return end
				release(window)
				if _flow ~= nil then _flow.close("window closed", true) end
			end,
		})
	end, debug.traceback)
	if not built or webview == nil then
		release(window)
		Logger.error(LOG, "The assistant window could not be created: %s.", tostring(built and "no window" or webview))
		return false
	end
	window.webview = webview
	if not ControllerPool.attach(lease, webview) or not ControllerPool.commit(lease) then
		window.closing = true
		pcall(function() webview:delete() end)
		release(window)
		return false
	end
	return true
end

--- Redraws the rows.
--- @param view table Flow view.
local function update_window(view)
	local window = _window
	if window == nil or window.webview == nil then return end
	local ok, err = pcall(function()
		window.webview:evaluateJavaScript("render(" .. script_json(with_fallbacks(view)) .. ")")
	end)
	if not ok then Logger.warn(LOG, "The assistant could not redraw: %s.", tostring(err)) end
end

--- Raises the open window.
local function raise_window()
	local window = _window
	if window == nil or window.webview == nil then return end
	local ok, err = pcall(function() window.webview:show() end)
	if not ok then Logger.warn(LOG, "The assistant could not be raised: %s.", tostring(err)) end
end

--- Closes the window.
local function close_window()
	local window = _window
	if window == nil then return end
	window.closing = true
	local ok, err = pcall(function() if window.webview ~= nil then window.webview:delete() end end)
	if not ok then Logger.error(LOG, "The assistant window deletion raised: %s.", tostring(err)) end
	window.webview = nil
	release(window)
end

--- The production ports of the flow.
--- @return table ports
function M.production_ports()
	local Probe = require("onboarding.adapters.privacy_settings_probe")
	local DragPanel = require("onboarding.adapters.privacy_settings_drag_panel")
	local Timer = require("core.events.timer_scheduler")
	return {
		applicable = Probe.applicable,
		read = Probe.read,
		request = Probe.request,
		open_pane = function(id) return Probe.open_pane(Flow.definition(id).pane) end,
		show_drag = function(id)
			local path, err = Probe.drag_target(Flow.definition(id).drag)
			if path == nil then
				Logger.error(LOG, "No app to drag for %s: %s.", id, tostring(err))
				return false
			end
			local name = require("onboarding.ui.permission_dialog").app_name(path) or path
			return DragPanel.show(path, name, i18n.get("permission_assistant.drag_hint"))
		end,
		hide_drag = DragPanel.hide,
		show_window = show_window,
		update_window = update_window,
		raise_window = raise_window,
		close_window = close_window,
		relaunch = Probe.relaunch,
		every = Timer.every,
		after = Timer.after,
		cancel = Timer.cancel,
	}
end





-- =============================
-- =============================
-- ======= 3/ Public API =======
-- =============================
-- =============================

--- Opens the assistant, or raises it and moves its focus.
--- @param opts table|nil See onboarding_permissions flow.open.
--- @return boolean shown
function M.open(opts)
	local ok, shown = xpcall(function()
		_flow = _flow or Flow.new(M.production_ports())
		return _flow.open(opts)
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "The permissions assistant raised while opening: %s.", tostring(shown))
		return false
	end
	return shown == true
end

--- Opens the assistant once per install when a required grant reads
--- missing, or at once when the caller forces it (the renamed app's notice).
--- @param opts table { install_identity = string|nil, force = boolean,
---        memory = { get() -> identity|nil, set(identity) -> ok } }.
function M.offer_once(opts)
	local identity, memory = opts.install_identity, opts.memory
	local function remember()
		if identity ~= nil and memory.set(identity) ~= true then
			Logger.warn(LOG, "The permissions offer of install %s could not be remembered.", identity)
		end
	end
	if opts.force then
		Logger.info(LOG, "The renamed app asks for its permissions again; opening the assistant.")
		remember()
		M.open({ start = "show" })
		return
	end
	if identity == nil then
		Logger.warn(LOG, "No install identity; the missing-permissions check is skipped.")
		return
	end
	if memory.get() == identity then return end
	Flow.check_required(M.production_ports(), function(missing)
		if #missing == 0 then
			Logger.info(LOG, "Every required permission is granted.")
			return
		end
		Logger.warn(LOG, "Missing permissions at start: %s; opening the assistant.", table.concat(missing, ", "))
		remember()
		if not M.is_open() then M.open({ focus = missing[1], start = "show" }) end
	end)
end

--- Closes the assistant if it is open.
function M.close()
	if _flow ~= nil then _flow.close("caller") end
end

--- @return boolean open
function M.is_open()
	return _flow ~= nil and _flow.is_open()
end

return M
