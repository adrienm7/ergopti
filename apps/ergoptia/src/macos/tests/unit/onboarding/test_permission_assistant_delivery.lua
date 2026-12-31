--- tests/unit/onboarding/test_permission_assistant_delivery.lua

--- ==============================================================================
--- MODULE: Permissions assistant delivery (permissions-assistant-delivery)
--- DESCRIPTION:
--- Field report 2026-12-18 (v1.2.1-dev.2): the window was headed after the
--- former bundle name and every row stayed « Vérification… ». The
--- heading named the running bundle's file, which keeps its former name until
--- the rename; the statuses read before the page loaded were sent to a page
--- that did not exist yet, and later polls redraw only on a change. These
--- tests drive the real window module over fake ports: the heading names the
--- app's display name, a view sent before the page is ready is drawn once it
--- is, each row says its one action, and the guided row's icon is placed
--- over the slot the page reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Identifiers = require("core.text._generated.identifiers")
-- The running bundle kept its former file name.
local FORMER = "/Applications/" .. Identifiers.macos_former.bundle
local NAME = Identifiers.app.display_name

local MODULES = {
	"onboarding.ui.permission_dialog.assistant", "onboarding.engine.permissions", "core.ui.ui.builder",
	"core.ui.ui.webview_controller_pool", "onboarding.adapters.privacy_settings_probe",
	"onboarding.adapters.privacy_settings_drag_panel", "onboarding.adapters.accessibility_permission",
	"core.events.timer_scheduler", "core.i18n.engine.i18n", "onboarding.ui.permission_dialog",
}

--- Loads the window module over fakes and runs fn(world).
--- @param fn function Receives the world record.
local function with_world(fn)
	helpers.with_stub_scope(MODULES, function()
		local w = { scripts = {}, reads = {}, html = nil, title = nil, drag = {}, timers = {} }
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return "T(" .. key .. ")" end,
			format = function(key, ...) return "T(" .. key .. ")" .. table.concat({ ... }, "|") end,
			get_locale = function() return "fr" end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			every = function(_, cb) w.timers[#w.timers + 1] = cb; return { id = #w.timers }, true end,
			after = function(_, cb) w.timers[#w.timers + 1] = cb; return { id = #w.timers }, true end,
			cancel = function() return true end,
		}
		package.loaded["core.ui.ui.webview_controller_pool"] = {
			new = function()
				return {
					reserve = function() return "lease", "usercontent" end,
					bind = function(_, handler) w.post = function(body) handler({ body = body }) end; return true end,
					attach = function() return true end,
					commit = function() return true end,
					release = function() return true end,
				}
			end,
		}
		w.webview = {
			evaluateJavaScript = function(_, script) w.scripts[#w.scripts + 1] = script end,
			frame = function() return { x = 100, y = 50, w = 400, h = 528 } end,
			show = function() end,
			delete = function() end,
		}
		package.loaded["core.ui.ui.builder"] = {
			get_app_geometry = function() return { w = 400, h = 500 } end,
			show_webview = function(spec) w.html, w.title = spec.html_string, spec.title; return w.webview end,
			PERMISSION_DIALOG_CHROME = {},
		}
		package.loaded["onboarding.ui.permission_dialog"] = {
			frame_beside_settings = function() return { x = 0, y = 0, w = 400, h = 500 } end,
			app_name = function(path) return path and path:match("([^/]+)%.app$") or nil end,
		}
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			-- The heading must not repeat the former file name.
			grant_app_path = function() return FORMER end,
		}
		package.loaded["onboarding.adapters.privacy_settings_probe"] = {
			applicable = function(id) return id == "accessibility" or id == "input_monitoring" or id == "screen_recording" end,
			read = function(id, cb) w.reads[id] = cb end,
			request = function(_, done) done(true); return true end,
			open_pane = function() return true end,
			relaunch = function() return true end,
			drag_target = function() return FORMER end,
		}
		package.loaded["onboarding.adapters.privacy_settings_drag_panel"] = {
			WAITING = "waiting", GAVE_UP = "gave up",
			show = function(path, x, y)
				w.drag[#w.drag + 1] = { path = path, x = x, y = y }
				if w.drag.gave_up then return false, "gave up" end
				return true
			end,
			hide = function() w.drag.hidden = true end,
			gave_up = function() return w.drag.gave_up == true end,
			reset = function() w.drag.resets = (w.drag.resets or 0) + 1; w.drag.gave_up = nil end,
		}
		package.loaded["core.events.timer_scheduler"].cancel = function(handle)
			w.cancelled = w.cancelled or {}
			w.cancelled[handle.id] = true
			return true
		end
		package.loaded["onboarding.engine.permissions"] = nil
		package.loaded["onboarding.ui.permission_dialog.assistant"] = nil
		w.Assistant = require("onboarding.ui.permission_dialog.assistant")
		--- The last view the runtime sent to the page.
		function w.last_view()
			local script = w.scripts[#w.scripts]
			if script == nil then return nil end
			return Json.decode(assert(script:match("^render%((.*)%)$")))
		end
		function w.row(view, id)
			for _, row in ipairs(view.rows) do if row.id == id then return row end end
			return nil
		end
		fn(w)
	end)
end

helpers.describe("permissions assistant delivery (permissions-assistant-delivery)", function()
	helpers.it("the heading names the app's display name, never the bundle's former file name", function()
		with_world(function(w)
			helpers.assert_true(w.Assistant.open())
			helpers.assert_true(w.html:find("T(permission_assistant.heading)" .. NAME .. "</h1>", 1, true) ~= nil,
				"the heading names the app's display name")
			helpers.assert_true(NAME .. ".app" ~= Identifiers.macos_former.bundle)
		end)
	end)

	helpers.it("statuses read before the page loaded are drawn once it says it is ready", function()
		with_world(function(w)
			w.Assistant.open()
			-- Accessibility answers at once, before the page exists.
			w.reads.accessibility("missing")
			helpers.assert_eq(#w.scripts, 0, "nothing is sent to a page that is not ready")
			w.post({ action = "ready" })
			local view = w.last_view()
			helpers.assert_true(view ~= nil, "the ready page receives the current view")
			helpers.assert_eq(w.row(view, "accessibility").status, "missing")
			w.reads.input_monitoring("granted")
			helpers.assert_eq(w.row(w.last_view(), "input_monitoring").status, "granted",
				"a later change is drawn live")
		end)
	end)

	helpers.it("the page draws its first view itself and says when it is ready", function()
		with_world(function(w)
			w.Assistant.open()
			helpers.assert_true(w.html:find("send({action:'ready'})", 1, true) ~= nil, "the page announces itself")
			helpers.assert_true(w.html:find("draw(", 1, true) ~= nil)
			helpers.assert_true(w.html:find("watchdog_ms", 1, true) ~= nil,
				"the page shows unread rows as failed when no view ever arrives")
		end)
	end)

	helpers.it("each row says its one action and names the entry to turn on", function()
		with_world(function(w)
			w.Assistant.open()
			w.post({ action = "ready" })
			w.reads.accessibility("missing")
			w.reads.input_monitoring("missing")
			w.reads.screen_recording("failed")
			local view = w.last_view()
			helpers.assert_eq(w.row(view, "accessibility").action, "T(permission_assistant.action.allow)" .. NAME)
			helpers.assert_nil(w.row(view, "screen_recording").action, "a failed row offers its retry instead")
			w.post({ action = "grant", id = "input_monitoring" })
			local row = w.row(w.last_view(), "input_monitoring")
			helpers.assert_eq(row.action, "T(permission_assistant.action.switch)" .. NAME)
			helpers.assert_eq(row.drag_label, "T(permission_assistant.drag_label)")
			helpers.assert_eq(row.fallback, "T(permission_assistant.plus_fallback)" .. FORMER,
				"the + path names the bundle that is really on disk")
		end)
	end)

	helpers.it("the guided row's icon covers the slot the page reports, below the title bar", function()
		with_world(function(w)
			w.Assistant.open()
			w.post({ action = "ready" })
			w.post({ action = "grant", id = "accessibility" })
			w.post({ action = "slot", id = "accessibility", x = 20, y = 30, height = 500 })
			local placed = w.drag[#w.drag]
			helpers.assert_eq(placed.path, FORMER)
			helpers.assert_eq(placed.x, 120)
			helpers.assert_eq(placed.y, 50 + 28 + 30, "the content starts below the 28-point title bar")
			w.post({ action = "slot" })
			helpers.assert_true(w.drag.hidden, "no slot, no icon")
		end)
	end)

	helpers.it("an icon that gave up stops the follow timer and leaves the + path alone (dock-flicker-2026-12-20)",
		function()
			with_world(function(w)
				w.Assistant.open()
				w.post({ action = "ready" })
				w.post({ action = "grant", id = "accessibility" })
				w.post({ action = "slot", id = "accessibility", x = 20, y = 30, height = 500 })
				local follow = #w.timers
				helpers.assert_true(follow > 0, "the icon follows the window")
				w.drag.gave_up = true
				local asked = #w.drag
				w.timers[follow]()
				helpers.assert_eq(#w.drag, asked + 1, "the tick asked the panel once")
				helpers.assert_true(w.cancelled ~= nil and w.cancelled[follow] == true,
					"the follow timer stops, so no tick asks for the icon again")
				local row = w.row(w.last_view(), "accessibility")
				helpers.assert_nil(row.drag_label, "no icon slot is drawn once the icon gave up")
				helpers.assert_eq(row.fallback, "T(permission_assistant.plus_fallback)" .. FORMER,
					"the row keeps the + path")
				w.post({ action = "close" })
				helpers.assert_true((w.drag.resets or 0) >= 1, "a closed window lets the next one try afresh")
			end)
		end)

	helpers.it("a retry from the page reads the grant again", function()
		with_world(function(w)
			w.Assistant.open()
			w.post({ action = "ready" })
			w.reads.screen_recording("failed")
			w.reads.screen_recording = nil
			w.post({ action = "retry", id = "screen_recording" })
			helpers.assert_true(w.reads.screen_recording ~= nil)
			helpers.assert_eq(w.row(w.last_view(), "screen_recording").status, "checking")
		end)
	end)
end)
