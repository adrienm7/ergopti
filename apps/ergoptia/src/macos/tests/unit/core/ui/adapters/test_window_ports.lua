--- tests/unit/core/ui/adapters/test_window_ports.lua

--- ==============================================================================
--- MODULE: Window and Dialog Ports
--- DESCRIPTION:
--- The exact native calls of the Dock tile, the webview channel, the modal
--- JavaScript port and the WebView completion error: thin boundaries where a
--- dropped call leaves a window that cannot be raised, closed or released.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.dock_tile", "core.ui.adapters.own_window", "platform.focus.running_application",
	"core.ui.adapters.webview_channel", "core.ui.adapters.modal_javascript", "core.logger.engine.logger" }

local function with_ports(native, body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { log = {} }
		package.loaded["platform.focus.running_application"] = { current = function() return f.app end }
		package.loaded["core.ui.adapters.own_window"] = { for_webview = function(view) return view.window end }
		package.loaded["core.logger.engine.logger"] = { run_modal = function(fn, script)
			f.log[#f.log + 1] = "modal"
			return fn(script)
		end }
		local previous = rawget(_G, "hs")
		_G.hs = native(f)
		local ok, err = xpcall(function() body(f) end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

local function note(f, text) return function() f.log[#f.log + 1] = text end end

helpers.describe("dock_tile", function()
	local function native(f)
		return {
			dockicon = { visible = function() return f.visible end, show = note(f, "show"), hide = note(f, "hide") },
			openConsoleOnDockClick = function(state) f.log[#f.log + 1] = "console:" .. tostring(state) end,
			focus = note(f, "focus"),
		}
	end

	helpers.it("forwards the icon calls and answers a strict boolean", function()
		with_ports(native, function(f)
			local dock = require("core.ui.adapters.dock_tile")
			for _, case in ipairs({ { true, true }, { false, false }, { 1, false } }) do
				f.visible = case[1]
				helpers.assert_eq(dock.visible(), case[2])
			end
			dock.show(); dock.hide(); dock.activate()
			local callback = function() end
			dock.on_click(callback)
			helpers.assert_eq(f.log, { "show", "hide", "focus", "console:false" })
			helpers.assert_true(rawequal(hs.dockIconClickCallback, callback))
		end)
	end)

	helpers.it("counts a shown, hidden-with-the-app or minimized window as open", function()
		with_ports(native, function(f)
			local dock = require("core.ui.adapters.dock_tile")
			local function view(visible, window)
				return { isVisible = function() return visible end, window = window }
			end
			local minimized = { isMinimized = function() return true end }
			local normal = { isMinimized = function() return false end }
			local function app(hidden) return { isHidden = function() return hidden end } end
			helpers.assert_eq(dock.is_open(view(true)), true)
			f.app = app(true)
			helpers.assert_eq(dock.is_open(view(false)), true)
			f.app = app(false)
			helpers.assert_eq(dock.is_open(view(false, minimized)), true)
			helpers.assert_eq(dock.is_open(view(false, normal)), false)
			helpers.assert_eq(dock.is_open(view(false, nil)), false)
			f.app = nil
			helpers.assert_eq(dock.is_open(view(false, minimized)), true)
		end)
	end)

	helpers.it("unminimizes only a minimized window, then raises it", function()
		with_ports(native, function(f)
			local dock = require("core.ui.adapters.dock_tile")
			for _, minimized in ipairs({ true, false }) do
				f.log = {}
				dock.present({ window = { isMinimized = function() return minimized end,
					unminimize = note(f, "unminimize"), raise = note(f, "raise") } })
				helpers.assert_eq(f.log, minimized and { "unminimize", "raise" } or { "raise" })
			end
			dock.present({})
		end)
	end)
end)

--- A webview module whose channel constructor answers from the fixture.
local function channel_native(f)
	return { webview = { windowMasks = {}, usercontent = { new = function(name)
		f.name = name
		if f.refuse == "raise" then error("refused") end
		return f.channel
	end } } }
end

helpers.describe("webview_channel", function()
	helpers.it("returns the channel of the bridge name, or why not", function()
		with_ports(channel_native, function(f)
			local channel = require("core.ui.adapters.webview_channel")
			f.channel = {}
			local made, reason = channel.new("bridge")
			helpers.assert_true(rawequal(made, f.channel))
			helpers.assert_nil(reason)
			helpers.assert_eq(f.name, "bridge")
			f.channel = nil
			made, reason = channel.new("bridge")
			helpers.assert_nil(made)
			helpers.assert_eq(reason, "nil")
			f.refuse = "raise"
			made, reason = channel.new("bridge")
			helpers.assert_nil(made)
			helpers.assert_contains(reason, "refused")
			for _, name in ipairs({ "", 3, false }) do helpers.assert_eq(pcall(channel.new, name), false) end
		end)
	end)

	helpers.it("sums the titled, closable and resizable masks", function()
		with_ports(channel_native, function()
			local channel = require("core.ui.adapters.webview_channel")
			helpers.assert_eq(channel.resizable_style(), 11)
			hs.webview.windowMasks = { titled = 100 }
			helpers.assert_eq(channel.resizable_style(), 110)
			hs.webview.windowMasks = { closable = 100 }
			helpers.assert_eq(channel.resizable_style(), 109)
			hs.webview.windowMasks = { resizable = 100 }
			helpers.assert_eq(channel.resizable_style(), 103)
		end)
	end)
end)

helpers.describe("webview_channel: release", function()
	helpers.it("releases the callback then the view, keeping what refused", function()
		with_ports(channel_native, function(f)
			local channel = require("core.ui.adapters.webview_channel")
			local answers = {}
			local function controller()
				return { setCallback = function(self, callback)
					f.log[#f.log + 1] = { "callback", self, callback }
					if answers.controller == "raise" then error("x") end
					return answers.controller
				end }
			end
			local function view()
				return { delete = function()
					f.log[#f.log + 1] = "delete"
					if answers.view == "raise" then error("x") end
					return answers.view
				end }
			end
			local owner = { controller = controller(), view = view() }
			local held = owner.controller
			helpers.assert_eq(channel.release(owner), true)
			helpers.assert_nil(owner.controller)
			helpers.assert_nil(owner.view)
			helpers.assert_true(rawequal(f.log[1][2], held))
			helpers.assert_nil(f.log[1][3])
			helpers.assert_eq(f.log[2], "delete")
			for _, refusal in ipairs({ false, "raise" }) do
				answers, f.log = { controller = refusal }, {}
				owner = { controller = controller(), view = view() }
				helpers.assert_eq(channel.release(owner), false)
				helpers.assert_not_nil(owner.controller)
				helpers.assert_eq(#f.log, 1, "the view waits for its callback to be removed")
				answers = { view = refusal }
				helpers.assert_eq(channel.release(owner), false)
				helpers.assert_nil(owner.controller)
				helpers.assert_not_nil(owner.view)
			end
			helpers.assert_eq(channel.release({}), true)
		end)
	end)
end)

helpers.describe("modal_javascript", function()
	helpers.it("runs the script modally and returns the native answer unchanged", function()
		with_ports(function(f)
			return { osascript = { javascript = function(script) f.script = script; return false, "why" end } }
		end, function(f)
			local port = require("core.ui.adapters.modal_javascript")
			local ok, result = port.run("1+1")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(result, "why")
			helpers.assert_eq(f.script, "1+1")
			helpers.assert_eq(f.log, { "modal" })
			helpers.assert_eq(pcall(port.run, ""), false)
			helpers.assert_eq(pcall(port.run, 3), false)
		end)
	end)
end)

helpers.describe("webview_result", function()
	helpers.it("treats only nil and the bare code-zero table as success", function()
		local Result = require("core.ui.adapters.webview_result")
		helpers.assert_eq(Result.is_error(nil), false)
		helpers.assert_eq(Result.is_error({ code = 0 }), false)
		for index, value in ipairs({ { code = 1 }, {}, { code = 0, domain = "x" }, "error", false,
			setmetatable({ code = 0 }, {}) }) do
			helpers.assert_eq(Result.is_error(value), true, "case " .. index)
		end
	end)
end)

return true
