--- onboarding/ui/permission_dialog/assistant.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Window
--- DESCRIPTION:
--- The window of the permissions assistant: one row per macOS privacy grant
--- with its live status, why the app needs it and an Allow button, and the
--- one owner of the assistant flow (onboarding/engine/permissions.lua).
---
--- FEATURES & RATIONALE:
--- 1. Nothing to read elsewhere: Allow asks macOS for its prompt, which adds
---    the app to the list, then opens the exact pane. Each row says its one
---    action in one sentence, naming the entry to turn on (the app's display
---    name, the name System Settings lists). The guided row also holds the
---    app's icon to drag into the list, a native drag source placed over the
---    row's slot (privacy_settings_drag_panel), with the + path as last resort.
--- 2. Live: the flow's poll redraws the rows through one script call; the
---    page is never reloaded, so a click is never lost to a redraw. The page
---    says when it is ready, and the latest view is drawn then: a view sent
---    before the page loaded was lost, and since later polls redraw only on a
---    change, every row stayed « Checking… » (field report 2026-12-18). The
---    page also shows « Couldn't check » by itself when no view arrives.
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
local Flow       = require("onboarding.engine.permissions")
local Identifiers = require("core.text._generated.identifiers")
local ControllerPool = require("core.ui.ui.webview_controller_pool").new(function(name)
	return hs.webview.usercontent.new(name)
end, Logger)

local LOG = "permission_assistant"

-- Script message handler the page posts its actions to.
M.bridge_name = "permission_assistant_bridge"

-- The window: { webview, usercontent, controller_lease, ready, view, slot, follow }, or nil.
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
	[Flow.status.granted] = "permission_assistant.status.granted",
	[Flow.status.missing] = "permission_assistant.status.missing",
	[Flow.status.failed] = "permission_assistant.status.failed",
	[Flow.status.unknown] = "permission_assistant.status.unknown",
	[Flow.status.checking] = "permission_assistant.status.checking",
}

-- The name and the reason of each grant of the catalogue (onboarding.engine.permissions.PERMISSIONS).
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

-- Resolved on use: the drag panel resolves the launcher, which needs the booted runtime.
local DragPanel = function() return require("onboarding.adapters.privacy_settings_drag_panel") end

--- Every translated string the page draws.
--- @param app_name string Name of the app the user allows.
--- @return table strings
function M.strings(app_name)
	local strings = {
		heading = i18n.format("permission_assistant.heading", app_name),
		intro = i18n.get("permission_assistant.intro"),
		allow = i18n.get("permission_assistant.allow"),
		retry = i18n.get("permission_assistant.retry"),
		open = i18n.get("permission_dialog.open_settings"),
		optional = i18n.get("permission_assistant.optional"),
		done = i18n.get("permission_assistant.done"),
		restart_body = i18n.get("permission_assistant.restart_body"),
		restart = i18n.get("permission_assistant.restart_button"),
		close = i18n.get("common.close"),
		status = {},
		rows = {},
		-- Milliseconds the page waits for a view before showing every unread row as not checkable.
		watchdog_ms = math.floor(require("core.timing.engine.timings").sec("ui", "permissions_assistant_check_timeout_ms")
			* 1000 + 0.5),
	}
	for status, key in pairs(STATUS_KEYS) do strings.status[status] = i18n.get(key) end
	for _, def in ipairs(Flow.PERMISSIONS) do
		local keys = ROW_KEYS[def.id]
		if keys == nil then error("permission_assistant: no strings for permission " .. def.id, 2) end
		strings.rows[def.id] = { name = i18n.get(keys.name), why = i18n.get(keys.why) }
	end
	return strings
end

--- The name System Settings lists for what a row asks to turn on.
--- @param drag string "app" or "remap_core".
--- @return string name
--- @return string|nil path The bundle to drag, nil when it cannot be resolved.
function M.entry(drag)
	local ok, path = pcall(require("onboarding.adapters.privacy_settings_probe").drag_target, drag)
	if not ok or type(path) ~= "string" then path = nil end
	if drag == "app" then
		-- The running bundle can still carry a former file name: the entry is named after the app.
		return Identifiers.app.display_name, path
	end
	return require("onboarding.ui.permission_dialog").app_name(path) or tostring(drag), path
end

--- Adds each row's one-sentence action to a flow view.
--- @param view table Flow view.
--- @return table view
function M.decorate(view)
	for _, row in ipairs(view.rows) do
		local def = Flow.definition(row.id)
		row.action, row.drag_label, row.fallback = nil, nil, nil
		if def.drag ~= nil and row.status ~= Flow.status.granted and row.status ~= Flow.status.failed then
			local name, path = M.entry(def.drag)
			if row.drag then
				row.action = i18n.format("permission_assistant.action.switch", name)
				-- An icon that kept exiting is not offered again: the row keeps the + path alone.
				if not DragPanel().gave_up() then row.drag_label = i18n.get("permission_assistant.drag_label") end
				if path ~= nil then row.fallback = i18n.format("permission_assistant.plus_fallback", path) end
			elseif row.status == Flow.status.missing then
				row.action = i18n.format("permission_assistant.action.allow", name)
			end
		end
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
	":root{color-scheme:light dark;--ok:#005c27}",
	-- Granted reads green with 7:1 contrast on the light and the dark window background (WCAG AAA).
	"@media (prefers-color-scheme:dark){:root{--ok:#5fe08a}}",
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
	".granted .dot,.granted .state{color:var(--ok);font-weight:600}.missing .dot{color:CanvasText}",
	".text{flex:1;min-width:0}.name{font-weight:600}.tag{font-weight:400;opacity:.6;margin-inline-start:6px}",
	".why,.state,.fallback{line-height:1.4;opacity:.8;margin-top:2px}.granted .state{opacity:1}",
	".action{line-height:1.4;margin-top:4px;font-weight:600}",
	".drag{display:flex;align-items:center;gap:8px;margin-top:6px}",
	".slot{width:40px;height:40px;flex:none;border-radius:8px;outline:1px dashed GrayText}",
	".fallback code{font:11px ui-monospace,Menlo,monospace;-webkit-user-select:text;word-break:break-all}",
	".footer{margin-top:12px;display:flex;align-items:center;gap:10px;justify-content:flex-end}",
	".footer p{flex:1;margin:0}",
	"button{font:13px -apple-system,sans-serif;min-width:84px;padding:4px 12px;border-radius:6px;",
	"border:1px solid rgba(128,128,128,.35);background:ButtonFace;color:ButtonText}",
	"button.default{background:AccentColor;color:AccentColorText;border-color:transparent}",
}, "")

-- The page script: draws the rows of a view, posts the user's actions, the
-- place of the drag slot and its own readiness.
local SCRIPT = table.concat({
	"function send(m){try{window.webkit.messageHandlers.", M.bridge_name, ".postMessage(m);}catch(e){}}",
	"var GLYPHS={granted:'\\u2713',missing:'\\u25CB',failed:'!',unknown:'?',checking:'\\u2026'};",
	"var LAST=null,LIVE=false;",
	"function el(t,c,x){var e=document.createElement(t);if(c)e.className=c;if(x!=null)e.textContent=x;return e;}",
	"function slot(){var s=document.getElementById('slot');if(!s){send({action:'slot'});return;}",
	"var r=s.getBoundingClientRect();send({action:'slot',id:s.dataset.id,x:r.left,y:r.top,height:window.innerHeight});}",
	"function draw(v){var S=STRINGS,list=document.getElementById('rows');LAST=v;list.textContent='';",
	"(Array.isArray(v.rows)?v.rows:[]).forEach(function(r){",
	"var row=el('div','row '+r.status+(r.focused?' focused':''));row.appendChild(el('span','dot',GLYPHS[r.status]||'?'));",
	"var t=el('div','text'),n=el('div','name',S.rows[r.id].name);",
	"if(!r.required)n.appendChild(el('span','tag',S.optional));t.appendChild(n);",
	"t.appendChild(el('div','why',S.rows[r.id].why));t.appendChild(el('div','state',S.status[r.status]));",
	"if(r.action)t.appendChild(el('div','action',r.action));",
	"if(r.drag_label){var d=el('div','drag'),k=el('span','slot');k.id='slot';k.dataset.id=r.id;d.appendChild(k);",
	"d.appendChild(el('span','',r.drag_label));t.appendChild(d);}",
	"if(r.fallback)t.appendChild(el('div','fallback',r.fallback));row.appendChild(t);",
	"if(r.status==='failed'){var q=el('button','',S.retry);q.onclick=function(){send({action:'retry',id:r.id});};row.appendChild(q);}",
	"else if(r.status!=='granted'){var b=el('button',r.focused?'default':'',r.status==='unknown'?S.open:S.allow);",
	"b.onclick=function(){send({action:'grant',id:r.id});};row.appendChild(b);}",
	"list.appendChild(row);});",
	"var f=document.getElementById('footer');f.textContent='';",
	"if(v.state==='restart'){f.appendChild(el('p','',S.restart_body));var b=el('button','default',S.restart);",
	"b.onclick=function(){send({action:'relaunch'});};f.appendChild(b);}",
	"else if(v.state==='done'){f.appendChild(el('p','',S.done));}",
	"var c=el('button',v.state==='done'?'default':'',S.close);c.onclick=function(){send({action:'close'});};",
	"f.appendChild(c);slot();}",
	"function render(v){LIVE=true;draw(v);}",
	-- No view from the runtime: unread rows say so instead of spinning forever.
	"setTimeout(function(){if(LIVE||!LAST)return;LAST.rows.forEach(function(r){if(r.status==='checking')r.status='failed';});",
	"draw(LAST);},STRINGS.watchdog_ms);",
	"window.addEventListener('resize',slot);",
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
		"<script>var STRINGS=", script_json(strings), ";", SCRIPT, "draw(", script_json(view), ");send({action:'ready'});</script>",
		"</body></html>",
	})
end





-- ===============================
-- ===============================
-- ======= 2/ Window ports =======
-- ===============================
-- ===============================

--- Stops following the window with the drag icon and hides it.
--- @param window table The window record.
local function drop_drag(window)
	if window.follow ~= nil then
		require("core.events.timer_scheduler").cancel(window.follow)
		window.follow = nil
	end
	window.slot = nil
	DragPanel().hide()
end

--- Releases the window's script bridge once the window is gone.
--- @param window table The window record.
local function release(window)
	if _window == window then _window = nil end
	drop_drag(window)
	-- The next window is a new request from the user: its icon starts with no early exits.
	DragPanel().reset()
	if window.usercontent ~= nil then
		local ok, err = ControllerPool.release(window.controller_lease)
		if not ok then Logger.error(LOG, "The assistant bridge release did not commit: %s.", tostring(err)) end
		window.usercontent = nil
	end
end

--- The global point of the drag slot's top left corner.
--- @param frame table Window frame { x, y, w, h }, top-left origin.
--- @param slot table { x, y, height } from the page (viewport points).
--- @return number x, number y
function M.slot_point(frame, slot)
	-- Whether frame() includes the title bar or not, the content starts where the viewport does.
	local top = frame.y + math.max(0, frame.h - slot.height)
	return frame.x + slot.x, top + slot.y
end

-- Declared before place_drag, which redraws the row once the icon gave up.
local draw

--- Places the drag icon over the slot the page reported, following the window.
--- @param window table The window record.
local function place_drag(window)
	local slot = window.slot
	if slot == nil or window.webview == nil then return end
	local ok, frame = pcall(function() return window.webview:frame() end)
	if not ok or type(frame) ~= "table" then
		Logger.warn(LOG, "The assistant frame could not be read: %s.", tostring(frame))
		return
	end
	local x, y = M.slot_point(frame, slot)
	local def = Flow.definition(slot.id)
	local _, path = M.entry(def.drag)
	if path == nil then
		Logger.error(LOG, "No app to drag for %s.", slot.id)
		return
	end
	local panel = DragPanel()
	local shown, detail = panel.show(path, x, y)
	if shown then return end
	-- The next follow tick asks again once the backoff is over; nothing to log meanwhile.
	if detail == panel.WAITING then return end
	if detail == panel.GAVE_UP then
		-- The panel logged its one error. Stop following and redraw the row with the + path alone.
		drop_drag(window)
		if window.view ~= nil then draw(window, M.decorate(window.view)) end
		return
	end
	Logger.error(LOG, "The drag icon of %s could not be shown: %s.", slot.id, tostring(detail))
end

--- Records where the page drew the drag slot.
--- @param window table The window record.
--- @param body table { id, x, y, height } or no id when no row offers a drag.
local function on_slot(window, body)
	local valid = type(body.id) == "string" and pcall(Flow.definition, body.id)
		and type(body.x) == "number" and type(body.y) == "number" and type(body.height) == "number"
	if not valid or Flow.definition(body.id).drag == nil then
		drop_drag(window)
		return
	end
	window.slot = { id = body.id, x = body.x, y = body.y, height = body.height }
	place_drag(window)
	if window.follow == nil then
		local Timer = require("core.events.timer_scheduler")
		local seconds = require("core.timing.engine.timings").sec("ui", "permissions_assistant_drag_follow_ms")
		local handle, committed = Timer.every(seconds, function() place_drag(window) end)
		if committed == true then window.follow = handle
		else Logger.warn(LOG, "The drag icon cannot follow the window; it stays where it was placed.") end
	end
end

--- Draws a view on the page once it is ready, else keeps it for then.
--- @param window table The window record.
--- @param view table Decorated view.
function draw(window, view)
	window.view = view
	if not window.ready or window.webview == nil then return end
	local ok, err = pcall(function()
		window.webview:evaluateJavaScript("render(" .. script_json(view) .. ")")
	end)
	if not ok then Logger.warn(LOG, "The assistant could not redraw: %s.", tostring(err)) end
end

--- Runs one action of the page.
--- @param body any Posted message.
local function on_action(body)
	if type(body) ~= "table" then return end
	local window = _window
	if body.action == "ready" then
		if window == nil then return end
		window.ready = true
		Logger.info(LOG, "The assistant page is ready; drawing the current statuses.")
		if window.view ~= nil then draw(window, window.view) end
		return
	elseif body.action == "slot" then
		if window ~= nil then on_slot(window, body) end
		return
	end
	if _flow == nil then return end
	if body.action == "grant" and type(body.id) == "string" and pcall(Flow.definition, body.id) then
		_flow.grant(body.id)
	elseif body.action == "retry" and type(body.id) == "string" and pcall(Flow.definition, body.id) then
		_flow.retry(body.id)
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
	-- The window shares the permission dialog's geometry and place, on the left
	-- of the screen, leaving System Settings uncovered.
	local geometry = ui_builder.get_app_geometry("permission_dialog")
	if geometry == nil then return false end
	-- The app is named as System Settings lists it, never after a bundle file that may keep a former name.
	local app_name = Identifiers.app.display_name
	local lease, usercontent = ControllerPool.reserve("permission_assistant")
	if lease == nil then
		Logger.error(LOG, "The assistant bridge could not be created: %s.", tostring(usercontent))
		return false
	end
	local first = M.decorate(view)
	local window = { usercontent = usercontent, controller_lease = lease, ready = false, view = first }
	_window = window
	local built, webview = xpcall(function()
		local bound, detail = ControllerPool.bind(lease, function(message)
			on_action(type(message) == "table" and message.body or nil)
		end)
		if not bound then error("bridge binding did not commit: " .. tostring(detail)) end
		return ui_builder.show_webview({
			frame = require("onboarding.ui.permission_dialog").frame_beside_settings(geometry),
			title = i18n.get("permission_assistant.window_title"),
			usercontent = usercontent,
			html_string = M.render(M.strings(app_name), first),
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
	-- The page may have said it is ready before the window record held its webview.
	if window.ready then draw(window, window.view) end
	if not ControllerPool.attach(lease, webview) or not ControllerPool.commit(lease) then
		window.closing = true
		pcall(function() webview:delete() end)
		release(window)
		return false
	end
	return true
end

--- Redraws the rows, or keeps the view until the page is ready.
--- @param view table Flow view.
local function update_window(view)
	local window = _window
	if window == nil then return end
	draw(window, M.decorate(view))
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
	drop_drag(window)
	local ok, err = pcall(function() if window.webview ~= nil then window.webview:delete() end end)
	if not ok then Logger.error(LOG, "The assistant window deletion raised: %s.", tostring(err)) end
	window.webview = nil
	release(window)
end

--- The production ports of the flow.
--- @return table ports
function M.production_ports()
	local Probe = require("onboarding.adapters.privacy_settings_probe")
	local Timer = require("core.events.timer_scheduler")
	return {
		applicable = Probe.applicable,
		read = Probe.read,
		request = Probe.request,
		open_pane = function(id) return Probe.open_pane(Flow.definition(id).pane) end,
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
--- @param opts table|nil See onboarding.engine.permissions flow.open.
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

--- The install whose missing permissions already opened the assistant once.
--- @return table memory { get() -> identity|nil, set(identity) -> ok }
local function offer_memory()
	local Storage = require("core.fs.adapters.storage")
	local key = "permissions_assistant_offered_install_v1"
	return {
		get = function() return Storage.get(key) end,
		set = function(identity) return Storage.set(key, identity) end,
	}
end

--- Opens the assistant once per install when a required grant reads
--- missing, or at once when the caller forces it (the renamed app's notice).
--- @param opts table { install_identity = string|nil, force = boolean,
---        memory = { get(), set(identity) }|nil (the stored install by default) }.
function M.offer_once(opts)
	local identity, memory = opts.install_identity, opts.memory or offer_memory()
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
