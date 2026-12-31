--- tests/support/onboarding/permission_dialog_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Permission Dialog Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the permission dialog behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.support.onboarding.permission_fakes")

local NAME = "onboarding.ui.permission_dialog"
local TAG = "permission_dialog"
local APP = require("core.text._generated.identifiers").app.display_name
local APP_BUNDLE = require("core.text._generated.identifiers").app.bundle
local BUNDLE = "/Applications/" .. APP_BUNDLE

local FAKED = { NAME, "core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.ui.builder",
	"core.ui.ui.webview_controller_pool", "onboarding.adapters.accessibility_permission" }

--- The window builder, recording each window it shows.
local function fake_builder(ctx, push)
	local builder = { PERMISSION_DIALOG_CHROME = { chrome = true } }
	function builder.get_app_geometry(app)
		ctx.app = app
		if ctx.refuse.geometry then return nil end
		return { width = 460, height = 520 }
	end
	function builder.get_centered_frame(w, h) return { x = 7, y = 9, w = w, h = h } end
	function builder.show_webview(spec)
		push("window")
		local window = { spec = spec, shows = 0, deletes = 0 }
		function window.view_delete() end
		function window:show() self.shows = self.shows + 1; push("show"); if ctx.on_show then ctx.on_show() end end
		function window:delete()
			self.deletes = self.deletes + 1
			push("delete")
			if ctx.on_delete then ctx.on_delete(self) end
		end
		ctx.windows[#ctx.windows + 1] = window
		if ctx.build then return ctx.build(window) end
		return window
	end
	function builder.force_focus(view, flag, options)
		push("focus " .. tostring(flag))
		ctx.focused, ctx.focus_current = view, options.is_current
		if ctx.focus then return ctx.focus(options) end
		return true
	end
	return builder
end

--- Gives the context the dialog spec a scenario shows.
local function install_spec(ctx, push)
	ctx.opened = {}
	ctx.closed = 0
	ctx.spec = function(kind, extra)
		local spec = { kind = kind or "login_items",
			open_settings = function() ctx.opened[#ctx.opened + 1] = true; return true end,
			on_closed = function() ctx.closed = ctx.closed + 1; push("on_closed") end }
		for key, value in pairs(extra or {}) do spec[key] = value end
		return spec
	end
end

local function with_dialog(scenario)
	local previous_hs = rawget(_G, "hs")
	local ctx = { log = {}, windows = {}, leases = 0, refuse = {} }
	local function push(line) ctx.log[#ctx.log + 1] = line end
	ctx.push = push
	ctx.image = { encodeAsURLString = function() return "data:image/png;base64,APP" end }
	local fake_hs = {
		webview = { usercontent = { new = function(name) return { port = name } end } },
		image = { imageFromName = function(name) ctx.named_image = name; return ctx.generic end },
		screen = { mainScreen = function()
			return { frame = function() return ctx.screen end }
		end },
	}
	ctx.hs = fake_hs
	ctx.screen = { x = 1000, y = 0, w = 1920, h = 1080 }
	ctx.generic = { encodeAsURLString = function() return "data:image/png;base64,GENERIC" end }
	_G.hs = fake_hs
	local ok, err = pcall(helpers.with_fresh_modules, FAKED, function()
		local logger = Fakes.logger(TAG, push)
		Fakes.i18n(ctx)
		package.loaded["onboarding.adapters.accessibility_permission"] = { app_icon = function(path)
			ctx.icon_path = path
			if ctx.app_icon then return ctx.app_icon(path) end
			return ctx.image
		end }
		Fakes.pool(ctx, push)
		local builder = fake_builder(ctx, push)
		package.loaded["core.ui.ui.builder"] = builder
		ctx.builder = builder
		ctx.logger = logger
		install_spec(ctx, push)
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

local function opened(dialog, ctx, kind, extra)
	helpers.assert_eq(dialog.show(ctx.spec(kind, extra)), true)
	drain(ctx)
	return ctx.windows[#ctx.windows]
end

local function expected(kind, steps, path_step)
	local prefix = "permission_dialog." .. kind .. "."
	return { locale = "fr", window_title = "[permission_dialog.window_title]",
		title = "[" .. prefix .. "title]", body = "[" .. prefix .. "body]", steps = steps, path_step = path_step,
		open_label = "[permission_dialog.open_settings]", later_label = "[common.later]" }
end

local OPEN = "[permission_dialog.open_settings]"

local ADD = "[permission_dialog.step_add](" .. APP .. ";" .. BUNDLE .. ")"

local function permission(ctx)
	return { grant_app_path = function()
		if ctx.path_error then return nil, ctx.path_error end
		return BUNDLE
	end, open_settings = function() return true end }
end

local STYLE = ":root{color-scheme:light dark}"
	.. "html,body{margin:0;height:100%}"
	.. "body{font:13px -apple-system,BlinkMacSystemFont,sans-serif;background:Canvas;color:CanvasText;"
	.. "-webkit-user-select:none;cursor:default;display:flex;flex-direction:column;box-sizing:border-box;padding:20px 22px 18px}"
	.. ".head{display:flex;gap:16px;align-items:flex-start}"
	.. ".icon{width:64px;height:64px;flex:none}"
	.. "h1{font-size:14px;font-weight:600;margin:4px 0 6px}"
	.. "p{margin:0;line-height:1.45;opacity:.85}"
	.. "ol{margin:14px 0 0;margin-inline-start:80px;padding:0;padding-inline-start:18px;line-height:1.45}"
	.. "li{margin:0 0 8px}"
	.. "code{font:12px ui-monospace,Menlo,monospace;-webkit-user-select:text;word-break:break-all;display:inline-block;max-width:100%}"
	.. ".buttons{margin-top:auto;display:flex;justify-content:flex-end;gap:10px;padding-top:14px}"
	.. "button{font:13px -apple-system,sans-serif;min-width:96px;padding:4px 14px;border-radius:6px;"
	.. "border:1px solid rgba(128,128,128,.35);background:ButtonFace;color:ButtonText}"
	.. "button.default{background:AccentColor;color:AccentColorText;border-color:transparent}"

local SCRIPT = "function send(a){try{window.webkit.messageHandlers.permission_dialog_bridge"
	.. ".postMessage({action:a});}catch(e){}}"
	.. "document.getElementById('open').onclick=function(){send('open_settings');};"
	.. "document.getElementById('later').onclick=function(){send('later');};"
	.. "document.addEventListener('keydown',function(e){"
	.. "if(e.key==='Enter'){if(e.target&&e.target.tagName==='BUTTON')return;"
	.. "e.preventDefault();send('open_settings');}"
	.. "else if(e.key==='Escape'){e.preventDefault();send('later');}});"

local function page(icon, items)
	return "<!doctype html><html lang=\"a&amp;b\" dir=\"auto\"><head><meta charset=\"utf-8\"><style>" .. STYLE
		.. "</style></head><body><div class=\"head\">" .. icon .. "<div><h1>T&lt;i&gt;</h1><p>&quot;B&#39;</p></div></div>"
		.. "<ol>" .. items .. "</ol><div class=\"buttons\"><button id=\"later\">L&amp;</button>"
		.. "<button id=\"open\" class=\"default\" autofocus>O&gt;</button></div><script>" .. SCRIPT
		.. "</script></body></html>"
end

local function content(steps, path_step)
	return { locale = "a&b", title = "T<i>", body = "\"B'", later_label = "L&", open_label = "O>",
		steps = steps, path_step = path_step }
end

local M = {}

M.APP = APP
M.APP_BUNDLE = APP_BUNDLE
M.BUNDLE = BUNDLE
M.with_dialog = with_dialog
M.drain = drain
M.opened = opened
M.expected = expected
M.OPEN = OPEN
M.ADD = ADD
M.permission = permission
M.page = page
M.content = content

return M
