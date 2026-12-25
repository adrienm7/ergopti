--- tests/unit/core/ui/webview/window/test_window_unavailable_answers.lua

--- ==============================================================================
--- MODULE: A Window That Cannot Open Is Delivered Or Explained
--- DESCRIPTION:
--- Without lgi or WebKitGTK, or when GTK refuses a window, the page's bridge
--- may deliver its content another way; otherwise the user reads a notice in
--- their language naming the page and what is missing. The tray draws the rows
--- of such pages greyed with the same reason. Also: which bridge and which
--- page a name opens.
--- ==============================================================================

local helpers = require("tests.helpers")
local Double = require("tests.support.core.ui.webview_double")

local APP = "ergotype"
local GuiStack = require("core.ui.engine.gui_stack")

--- A translated text with its slots filled.
--- @param key string
--- @param ... string
--- @return string
local function text(key, ...)
	local slots = { ... }
	return (require("core.i18n.engine.i18n").get(key):gsub("{(%d)}", function(index) return slots[tonumber(index)] end))
end

--- Opens a page on a system whose toolkit refuses every window.
--- @param handler table Extra bridge fields.
--- @param probe function|nil What the component probe answers.
--- @param check function(native, bridge, opened)
local function refused(handler, probe, check)
	Double.with(nil, function(manager, native)
		local bridge = Double.bridge(native, APP, handler)
		manager._set_missing_component_probe_for_test(probe or function() return nil end)
		native.on["ucm.register"] = function() return false end
		check(native, bridge, manager.show(APP, "de"))
	end)
end

helpers.describe("a window that cannot open (Linux)", function()

	helpers.it("names the page and the missing component", function()
		refused({}, function() return "100% lgi" end, function(native, _, opened)
			helpers.assert_eq(opened, false)
			local title = text("typing_trainer.title")
			helpers.assert_eq(native.notices, { {
				message = text("notify.window_unavailable", title, "100% lgi"),
				options = { title = title, level = "warning" },
			} })
			helpers.assert_eq(#Double.logged(native, "warn"), 1)
			helpers.assert_eq(#Double.logged(native, "error"), 1, "only the refused channel: the notice went out")
		end)
	end)

	helpers.it("says so when every component is present, or the check itself failed", function()
		local probes = {
			["present"] = function() return nil end, ["unnamed"] = function() return "" end, ["not a name"] = function() return 3 end,
			["raising"] = function() error("probe") end,
		}
		for label, probe in pairs(probes) do
			refused({}, probe, function(native)
				local title = text("typing_trainer.title")
				helpers.assert_eq(native.notices, { {
					message = text("notify.window_failed", title), options = { title = title, level = "warning" },
				} }, label)
				local errors = #Double.logged(native, "error")
				helpers.assert_eq(errors, label == "raising" and 2 or 1, label .. ": the refused channel, and the failed probe")
				helpers.assert_eq(#Double.logged(native, "warn"), 1, label .. ": why it did not open")
			end)
		end
	end)

	helpers.it("lets the bridge deliver the page without a window", function()
		local info
		refused({ on_window_unavailable = function(given) info = given; return true end }, function() return "lgi" end,
			function(native, _, opened)
				helpers.assert_eq(opened, false, "there is still no window")
				helpers.assert_eq(info, { app_name = APP, component = "lgi", locale = "de", detail = "bridge registration failed" })
				helpers.assert_eq(#native.notices, 0, "the content is the answer")
				local warned = Double.logged(native, "warn")
				helpers.assert_eq(#warned, 1)
				helpers.assert_true(warned[1]:find("lgi", 1, true) ~= nil, warned[1])
			end)
		refused({ on_window_unavailable = function(given) info = given; return true end }, function() return "" end, function(native)
			helpers.assert_nil(info.component, "nothing named is missing")
			local warned = Double.logged(native, "warn")
			helpers.assert_true(warned[1]:find("bridge registration failed", 1, true) ~= nil, "the refusal is named instead")
		end)
	end)

	helpers.it("explains when the bridge could not deliver", function()
		for label, deliver in pairs({
			["declined"] = function() return false end, ["said nothing"] = function() end,
			["raised"] = function() error("no browser") end, ["not a function"] = "deliver",
		}) do
			refused({ on_window_unavailable = deliver }, nil, function(native)
				helpers.assert_eq(#native.notices, 1, label)
				helpers.assert_eq(#Double.logged(native, "error"), label == "raised" and 2 or 1, label)
			end)
		end
	end)

end)

helpers.describe("a refusal nobody can deliver (Linux)", function()

	helpers.it("reports a notice that could not be shown", function()
		for _, probe in ipairs({ function() return "lgi" end, function() return nil end }) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP)
				manager._set_missing_component_probe_for_test(probe)
				native.on["ucm.register"], native.refuse_notice = function() return false end, true
				helpers.assert_eq(manager.show(APP, "fr"), false)
				helpers.assert_eq(#Double.logged(native, "error"), 2)
			end)
		end
	end)

	helpers.it("asks the start check's own probe unless a test replaced it", function()
		Double.with({ lgi = false }, function(manager, native)
			Double.bridge(native, APP)
			manager._set_missing_component_probe_for_test(function() return "something else" end)
			manager._set_missing_component_probe_for_test(nil)
			manager.show(APP, "fr")
			local title = text("typing_trainer.title")
			helpers.assert_eq(native.notices[1].message, text("notify.window_unavailable", title, GuiStack.LGI_COMPONENT))
		end)
	end)

	helpers.it("opens nothing, and announces nothing, while the daemon stops", function()
		Double.with(nil, function(manager, native)
			Double.bridge(native, APP)
			Double.bridge(native, "healthcheck")
			manager.show("healthcheck", "fr")
			local opened
			-- The daemon stops: whatever still asks for a window is refused in silence
			native.on["view.destroy"] = function() opened = manager.show(APP, "fr") end
			helpers.assert_eq(manager.shutdown(), true)
			helpers.assert_eq(opened, false)
			helpers.assert_eq({ #native.windows, #native.notices, #native.pages }, { 1, 0, 1 })
		end)
	end)

	helpers.it("treats a creator that raises, or answers anything but true, as a refusal", function()
		local details = {}
		for label, create in pairs({
			["raised"] = function() error("private creator") end, ["vague"] = function() return "yes" end,
			["reasoned"] = function() return false, "no display" end,
		}) do
			Double.with(nil, function(manager, native)
				Double.bridge(native, APP, { on_window_unavailable = function(info) details[label] = info.detail; return true end })
				manager._create_gtk_window = create
				helpers.assert_eq(manager.show(APP, "fr"), false, label)
				helpers.assert_nil(manager.current_epoch(APP), label)
			end)
		end
		helpers.assert_true(details.raised:find("private creator", 1, true) ~= nil)
		helpers.assert_eq({ details.vague, details.reasoned }, { "the native creator declined", "no display" })
	end)

end)

--- Runs a check while the start check has recorded a missing component.
--- @param component string|nil
--- @param check function
local function recorded(component, check)
	GuiStack._reset_recorded_windows_missing_for_test()
	if component then GuiStack.record_windows_missing(component) end
	local ok, failure = pcall(Double.with, nil, check)
	GuiStack._reset_recorded_windows_missing_for_test()
	if not ok then error(failure, 0) end
end

helpers.describe("the reason a tray row is greyed (Linux)", function()

	helpers.it("is the component its page needs, and none for a page delivered without a window", function()
		for component, reason in pairs({
			[GuiStack.LGI_COMPONENT] = "platform_reason.windows_need_lgi",
			[GuiStack.WEBKIT_COMPONENT] = "platform_reason.windows_need_webkit",
		}) do
			recorded(component, function(manager, native)
				Double.bridge(native, "changelog")
				Double.bridge(native, "layout_manager", { on_window_unavailable = function() return true end })
				helpers.assert_eq(manager.page_unavailable_reason("changelog"), reason)
				helpers.assert_eq(manager.command_unavailable_reason("about_changelog"), reason)
				helpers.assert_nil(manager.page_unavailable_reason("layout_manager"))
				helpers.assert_nil(manager.command_unavailable_reason("layout_manager"))
				helpers.assert_nil(manager.command_unavailable_reason("quit"), "a row that opens no page")
				helpers.assert_eq(manager.page_unavailable_reason("unknown"), reason, "a page without a bridge has no delivery")
				Double.bridge(native, "changelog", { on_window_unavailable = "no function" })
				helpers.assert_eq(manager.page_unavailable_reason("changelog"), reason)
			end)
		end
		recorded(nil, function(manager, native)
			local before = #native.log
			helpers.assert_nil(manager.command_unavailable_reason("about_changelog"), "windows open here")
			helpers.assert_eq(#native.log, before, "the tray loads no bridge to find that out")
		end)
	end)

end)

helpers.describe("the page and the bridge a name opens (Linux)", function()

	helpers.it("every page loads the shipped bridge that owns its channel", function()
		local host = require("core.ui.ui.webkit_host")
		Double.with(nil, function(manager)
			local count = 0
			for app, bridge in pairs(host.APP_BRIDGES) do
				local name = manager._bridge_module_for_test(app)
				helpers.assert_eq(type(name), "string", app)
				local module = require(name)
				helpers.assert_eq(module.bridge_name, bridge, app)
				helpers.assert_eq(type(module.on_message), "function", app)
				count = count + 1
			end
			helpers.assert_true(count > 0)
			helpers.assert_nil(manager._bridge_module_for_test("token_prompt"), "a page Linux does not open")
		end)
	end)

	helpers.it("open_app goes through the bridge's own opening", function()
		Double.with(nil, function(manager, native)
			local given
			local answers = { { true, true }, { false, false }, { "yes", false } }
			for _, answer in ipairs(answers) do
				Double.bridge(native, APP, { open = function(options) given = options; return answer[1] end })
				helpers.assert_eq(manager.open_app(APP, { page = 2 }), answer[2])
				helpers.assert_eq(given, { page = 2 })
			end
			Double.bridge(native, APP, { open = "no function" })
			helpers.assert_eq(manager.open_app(APP), false)
			helpers.assert_eq(manager.open_app("unknown"), false)
			helpers.assert_eq(#native.windows, 0)
		end)
	end)

end)

helpers.describe("the document a window is given (Linux)", function()

	helpers.it("refuses to build a page without a name or a locale, at the caller's line", function()
		Double.with(nil, function(manager)
			for _, case in ipairs({ { nil, "fr", "app_name" }, { "", "fr", "app_name" }, { APP, nil, "active_locale" },
				{ APP, "", "active_locale" }, { APP, 3, "active_locale" }, { 3, "fr", "app_name" } }) do
				-- Not a tail call: the caller's frame is the one the error names
				local ok, failure = pcall(function()
					local html = manager.build_page_html(case[1], case[2])
					return html
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(failure:find("test_window_unavailable_answers.lua", 1, true) ~= nil, failure)
				helpers.assert_true(failure:find(case[3] .. " must be a nonempty string", 1, true) ~= nil, failure)
			end
		end)
	end)

	helpers.it("hands the page its strings and the driver's root", function()
		local Locale = require("core.i18n.engine.locale")
		local original = Locale.catalogue
		local catalogues = {
			{ "whole", function() return { a = "b" } end, { a = "b" }, 0 },
			{ "empty", function() return {} end, nil, 1 },
			{ "absent", function() return nil end, nil, 1 },
			{ "raising", function() error("no locale") end, nil, 1 },
		}
		for _, case in ipairs(catalogues) do
			Double.with(nil, function(manager, native)
				Locale.catalogue = case[2]
				local ok, html = pcall(manager.build_page_html, APP, "fr")
				Locale.catalogue = original
				helpers.assert_eq({ ok, html }, { true, "<html>ergotype</html>" }, case[1])
				helpers.assert_eq(native.pages, { { root = helpers.driver_root(), app = APP, locale = "fr", strings = case[3] } }, case[1])
				helpers.assert_eq(#Double.logged(native, "error"), case[4], case[1])
			end)
		end
	end)

	helpers.it("finds the driver's root from where it was loaded", function()
		local source = assert(helpers.read_module_source("core.ui.ui.webview_manager"))
		local places = {
			{ "@/srv/app/core/ui/ui/webview_manager.lua", "/srv/app" },
			{ "@/srv/back\\slash/core/ui/ui/webview_manager.lua", "/srv/back\\slash" },
			{ "/srv/app/core/ui/ui/webview_manager.lua", "/srv/app" },
			{ "@/srv/app/core/ui/other/webview_manager.lua", "." },
			{ "@/srv/app/core/other/ui/webview_manager.lua", "." },
			{ "@/srv/app/other/ui/ui/webview_manager.lua", "." },
			{ "@webview_manager.lua", "." }, { "@core/ui/ui/webview_manager.lua", "." },
			{ "@/srv/app/core/ui/ui/another.lua", "." },
		}
		for _, place in ipairs(places) do
			Double.with(nil, function(_, native)
				assert(loadstring(source, place[1]))().build_page_html(APP, "fr")
				helpers.assert_eq(native.pages[1].root, place[2], place[1])
			end)
		end
	end)

end)
