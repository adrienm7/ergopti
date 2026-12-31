--- tests/support/onboarding/permission_assistant_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the permissions assistant behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")

local Json = require("core.text.engine.json")
local Identifiers = require("core.text._generated.identifiers")
local Fakes = require("tests.support.onboarding.permission_fakes")

local NAME = "onboarding.ui.permission_dialog.assistant"
local TAG = "permission_assistant"
local APP = Identifiers.app.display_name
local APP_PATH = "/Applications/" .. Identifiers.app.bundle

local FAKED = { NAME, "core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.ui.builder",
	"core.ui.ui.webview_controller_pool", "onboarding.engine.permissions", "core.timing.engine.timings",
	"core.events.timer_scheduler", "onboarding.adapters.privacy_settings_drag_panel",
	"onboarding.adapters.privacy_settings_probe", "onboarding.ui.permission_dialog", "core.fs.adapters.storage" }

local Real = require("onboarding.engine.permissions")

--- The timeouts and the timer scheduler.
local function install_timing(ctx)
	local seconds = { permissions_assistant_check_timeout_ms = 1.2346, permissions_assistant_drag_follow_ms = 0.25 }
	package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
		helpers.assert_eq(section, "ui")
		return assert(seconds[key], key)
	end }
	package.loaded["core.events.timer_scheduler"] = {
		every = function(interval, callback)
			local timer = { interval = interval, fire = callback }
			ctx.timers[#ctx.timers + 1] = timer
			if ctx.refuse.every then return timer, false end
			return timer, true
		end,
		after = function() return {}, true end,
		cancel = function(handle) ctx.cancelled[#ctx.cancelled + 1] = handle; return true end,
	}
end

--- The drag panel, the probe and the dialog the assistant drives.
local function install_adapters(ctx, push)
	local panel = { WAITING = "waiting", GAVE_UP = "gave_up" }
	function panel.show(path, x, y)
		ctx.drags[#ctx.drags + 1] = { path = path, x = x, y = y }
		if ctx.drag_result then return false, ctx.drag_result end
		return true
	end
	function panel.hide() push("hide") end
	function panel.reset() push("reset") end
	function panel.gave_up() return ctx.gave_up == true end
	package.loaded["onboarding.adapters.privacy_settings_drag_panel"] = panel
	ctx.panel = panel
	local probe = {
		drag_target = function(drag)
			if ctx.target then return ctx.target(drag) end
			if drag == "app" then return APP_PATH end
			return "/Library/Remap/Core Helper.app"
		end,
		applicable = function() end, read = function() end, request = function() end,
		relaunch = function() end,
		open_pane = function(pane) push("pane " .. pane); return "opened" end,
	}
	ctx.probe = probe
	package.loaded["onboarding.adapters.privacy_settings_probe"] = probe
	package.loaded["onboarding.ui.permission_dialog"] = {
		frame_beside_settings = function(geometry) return { beside = geometry } end,
		app_name = function(path) return path and path:match("([^/]+)%.app$") or nil end,
	}
end

--- The stored preferences.
local function install_storage(ctx)
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key) return ctx.stored[key] end,
		set = function(key, value)
			if ctx.refuse.set then return false end
			ctx.stored[key] = value
			return true
		end,
	}
end

--- The window builder, recording each window it shows.
local function install_builder(ctx, push)
	local builder = { PERMISSION_DIALOG_CHROME = { chrome = true } }
	function builder.get_app_geometry(app)
		ctx.app = app
		if ctx.refuse.geometry then return nil end
		return { width = 460, height = 520 }
	end
	function builder.show_webview(spec)
		push("window")
		local window = { spec = spec, scripts = {}, deletes = 0, shows = 0 }
		ctx.windows[#ctx.windows + 1] = window
		function window:evaluateJavaScript(script)
			if ctx.evaluate then ctx.evaluate(script) end
			self.scripts[#self.scripts + 1] = script
		end
		function window:frame()
			if ctx.frame then return ctx.frame() end
			return { x = 100, y = 50, w = 400, h = 528 }
		end
		function window:show()
			if ctx.on_show then ctx.on_show() end
			self.shows = self.shows + 1
		end
		function window:delete()
			self.deletes = self.deletes + 1
			push("delete")
			if ctx.on_delete then ctx.on_delete(self) end
		end
		if ctx.build then return ctx.build(window) end
		return window
	end
	package.loaded["core.ui.ui.builder"] = builder
	ctx.builder = builder
end

--- The permissions flow, recording what each session asks of it.
local function install_flow(ctx, push)
	local flow_module = {}
	for key, value in pairs(Real) do flow_module[key] = value end
	flow_module.new = function(ports)
		local flow = { ports = ports, opens = {}, opened = false }
		ctx.flows[#ctx.flows + 1] = flow
		function flow.open(options)
			flow.opens[#flow.opens + 1] = options or "nil"
			if ctx.open then return ctx.open(options) end
			flow.opened = true
			return true
		end
		function flow.grant(id) push("grant " .. id) end
		function flow.retry(id) push("retry " .. id) end
		function flow.relaunch() push("relaunch") end
		function flow.close(reason, window_gone)
			push("flow close " .. reason .. " " .. tostring(window_gone))
			flow.opened = false
		end
		function flow.is_open() return flow.opened end
		return flow
	end
	flow_module.check_required = function(ports, callback)
		ctx.checked_ports, ctx.check = ports, callback
	end
	ctx.flow_module = flow_module
	package.loaded["onboarding.engine.permissions"] = flow_module
end

local function with_assistant(scenario)
	local previous_hs = rawget(_G, "hs")
	local ctx = { log = {}, windows = {}, leases = 0, refuse = {}, drags = {}, timers = {}, flows = {},
		cancelled = {}, stored = {} }
	local function push(line) ctx.log[#ctx.log + 1] = line end
	ctx.push = push
	_G.hs = { webview = { usercontent = { new = function(name) return { port = name } end } } }
	local ok, err = pcall(helpers.with_fresh_modules, FAKED, function()
		ctx.logger = Fakes.logger(TAG, push)
		Fakes.i18n(ctx)
		install_timing(ctx)
		install_adapters(ctx, push)
		install_storage(ctx)
		Fakes.pool(ctx, push)
		install_builder(ctx, push)
		install_flow(ctx, push)
		scenario(require(NAME), ctx)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

local function drain(ctx)
	local log = ctx.log
	ctx.log = {}
	return log
end

local function row(id, status, extra)
	local out = { id = id, status = status, required = true }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function view(rows, state) return { state = state or "guiding", rows = rows or {} } end

--- Opens a window through the production ports and marks nothing ready.
local function show(assistant, ctx, rows, floating)
	local ports = assistant.production_ports()
	helpers.assert_eq(ports.show_window(view(rows or {}), floating == true), true)
	return ctx.windows[#ctx.windows], ports
end

--- The view a redraw script carries.
local function drawn(script)
	local json = script:match("^render%((.*)%)$")
	helpers.assert_true(json ~= nil, "not a redraw: " .. script)
	return Json.decode(json)
end

local SWITCH = "[permission_assistant.action.switch](" .. APP .. ")"
local ALLOW = "[permission_assistant.action.allow](" .. APP .. ")"
local DRAG = "[permission_assistant.drag_label]"
local PLUS = "[permission_assistant.plus_fallback](" .. APP_PATH .. ")"


-- The page's style and script as one contract: any change to them is a change of the window.
local STYLE = table.concat({
	":root{color-scheme:light dark;--ok:#005c27}",
	"@media (prefers-color-scheme:dark){:root{--ok:#5fe08a}}",
	"html,body{margin:0}",
	"body{font:13px -apple-system,BlinkMacSystemFont,sans-serif;background:Canvas;color:CanvasText;",
	"-webkit-user-select:none;cursor:default;padding:18px 20px}",
	"h1{font-size:15px;font-weight:600;margin:0 0 6px}",
	"p.intro{margin:0 0 14px;line-height:1.45;opacity:.85}",
	".row{display:flex;gap:12px;align-items:center;padding:10px 12px;border-radius:8px;margin-bottom:8px;",
	"border:1px solid rgba(128,128,128,.25)}",
	".row.focused{border-color:AccentColor;box-shadow:0 0 0 1px AccentColor}",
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

local SCRIPT = table.concat({
	"function send(m){try{window.webkit.messageHandlers.", "permission_assistant_bridge", ".postMessage(m);}catch(e){}}",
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
	"setTimeout(function(){if(LIVE||!LAST)return;LAST.rows.forEach(function(r){if(r.status==='checking')r.status='failed';});",
	"draw(LAST);},STRINGS.watchdog_ms);",
	"window.addEventListener('resize',slot);",
	"document.addEventListener('keydown',function(e){if(e.key==='Escape'){e.preventDefault();send({action:'close'});}});",
}, "")

local KEY = "permissions_assistant_offered_install_v1"

local function memory(ctx, stored)
	return {
		get = function() return stored end,
		set = function(identity) ctx.push("remember " .. identity); return ctx.remembered ~= false end,
	}
end

local SLOT = { action = "slot", id = "accessibility", x = 12, y = 30, height = 500 }

local function slot_with(key, value)
	local body = {}
	for k, v in pairs(SLOT) do body[k] = v end
	body[key] = value
	return body
end

local M = {}

M.Json = Json
M.APP = APP
M.APP_PATH = APP_PATH
M.with_assistant = with_assistant
M.drain = drain
M.row = row
M.view = view
M.show = show
M.drawn = drawn
M.SWITCH = SWITCH
M.ALLOW = ALLOW
M.DRAG = DRAG
M.PLUS = PLUS
M.STYLE = STYLE
M.SCRIPT = SCRIPT
M.KEY = KEY
M.memory = memory
M.SLOT = SLOT
M.slot_with = slot_with

return M
