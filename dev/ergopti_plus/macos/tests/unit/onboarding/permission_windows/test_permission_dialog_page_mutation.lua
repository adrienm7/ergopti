--- tests/unit/onboarding/permission_windows/test_permission_dialog_page_mutation.lua

--- ==============================================================================
--- MODULE: Permission Dialog Behaviour Tests, page
--- DESCRIPTION:
--- Drives the permission dialog over a fake window factory and controller pool:
--- the translated content, the page it renders, the one-dialog ownership and
--- every refusal of the native window and bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_dialog_mutation_fixture")

local APP = F.APP
local APP_BUNDLE = F.APP_BUNDLE
local BUNDLE = F.BUNDLE
local with_dialog = F.with_dialog
local drain = F.drain
local opened = F.opened
local expected = F.expected
local OPEN = F.OPEN
local ADD = F.ADD
local page = F.page
local content = F.content

local function permission_dialog_content_cases()
	helpers.it("names an app only from an absolute .app path", function()
		with_dialog(function(dialog)
			helpers.assert_eq(dialog.app_name(BUNDLE), APP)
			helpers.assert_eq(dialog.app_name("/Solo.app"), "Solo")
			helpers.assert_eq(dialog.app_name("/A B/My.Tool.app"), "My.Tool")
			for _, value in ipairs({ APP_BUNDLE, "./x/" .. APP_BUNDLE, "/x/" .. APP_BUNDLE .. "/Contents", "/x/" .. APP .. "app",
				"/x/.app" }) do
				helpers.assert_eq(dialog.app_name(value), nil, value)
			end
			helpers.assert_eq(dialog.app_name(nil), nil)
			helpers.assert_eq(dialog.app_name(7), nil)
		end)
	end)

	helpers.it("lists the Accessibility steps and points at the one quoting the path", function()
		with_dialog(function(dialog)
			local p = "permission_dialog.accessibility."
			helpers.assert_eq(dialog.content("accessibility", BUNDLE), expected("accessibility", {
				"[" .. p .. "step_opened](" .. OPEN .. ")", ADD, "[" .. p .. "step_toggle](" .. APP .. ")" }, 2))
		end)
	end)

	helpers.it("names the other copies before the + step", function()
		with_dialog(function(dialog)
			local p = "permission_dialog.accessibility_copies."
			helpers.assert_eq(dialog.content("accessibility_copies", BUNDLE, { "/a/One.app", "/b/Two.app" }),
				expected("accessibility_copies", { "[" .. p .. "step_opened](" .. OPEN .. ")",
					"[" .. p .. "step_other_copies](/a/One.app, /b/Two.app)", ADD,
					"[" .. p .. "step_toggle](" .. APP .. ")" }, 3))
		end)
	end)

	helpers.it("quotes no path for the Login Items list", function()
		with_dialog(function(dialog)
			local p = "permission_dialog.login_items."
			helpers.assert_eq(dialog.content("login_items"), expected("login_items", {
				"[" .. p .. "step_opened](" .. OPEN .. ")", "[" .. p .. "step_section]", "[" .. p .. "step_toggle]" }))
		end)
	end)

	helpers.it("declares its bridge and which kinds float", function()
		with_dialog(function(dialog, ctx)
			helpers.assert_eq(dialog.BRIDGE, "permission_dialog_bridge")
			helpers.assert_eq(dialog.KINDS.accessibility.floating, true)
			helpers.assert_eq(dialog.KINDS.accessibility_copies.floating, true)
			helpers.assert_eq(dialog.KINDS.login_items.floating, false)
			helpers.assert_eq(ctx.factory("port-name"), { port = "port-name" })
			helpers.assert_true(rawequal(ctx.pool_logger, ctx.logger))
		end)
	end)
end

local function permission_dialog_page_cases()
	helpers.it("escapes every text, sets the path apart in its step only and shows the icon", function()
		with_dialog(function(dialog)
			local path = "/A&B/" .. APP_BUNDLE
			local html = dialog.render(content({ "first " .. path, "add " .. path .. " now " .. path, "<last>" }, 2),
				path, "data:x\"y")
			helpers.assert_eq(html, page("<img class=\"icon\" alt=\"\" src=\"data:x&quot;y\">",
				"<li>first /A&amp;B/" .. APP_BUNDLE .. "</li>"
				.. "<li>add <code dir=\"ltr\">/A&amp;B/" .. APP_BUNDLE .. "</code> now /A&amp;B/" .. APP_BUNDLE .. "</li>"
				.. "<li>&lt;last&gt;</li>"))
		end)
	end)

	helpers.it("sets apart a path holding pattern characters", function()
		with_dialog(function(dialog)
			local path = "/Apps (1)/Er-goptia+.app"
			helpers.assert_eq(dialog.render(content({ "add " .. path .. "." }, 1), path, nil),
				page("", "<li>add <code dir=\"ltr\">" .. path .. "</code>.</li>"))
		end)
	end)

	helpers.it("draws no icon, no code box without a path, and leaves a step that does not quote it", function()
		with_dialog(function(dialog)
			helpers.assert_eq(dialog.render(content({ "add /x.app" }, 1), nil, nil), page("", "<li>add /x.app</li>"))
			helpers.assert_eq(dialog.render(content({ "no path here" }, 1), "/x.app", nil),
				page("", "<li>no path here</li>"))
			helpers.assert_eq(dialog.render(content({ "add /x.app" }), "/x.app", nil), page("", "<li>add /x.app</li>"))
			helpers.assert_eq(dialog.render(content({ "/x.app" }, 1), "/x.app", nil),
				page("", "<li><code dir=\"ltr\">/x.app</code></li>"))
		end)
	end)

	helpers.it("sits 40 points from the left edge of the main screen", function()
		with_dialog(function(dialog, ctx)
			local geometry = { width = 300, height = 200 }
			helpers.assert_eq(dialog.frame_beside_settings(geometry), { x = 1040, y = 9, w = 300, h = 200 })
			for _, screen in ipairs({ { w = 10 }, { x = "left" }, "no frame" }) do
				ctx.screen = screen
				helpers.assert_eq(dialog.frame_beside_settings(geometry), { x = 7, y = 9, w = 300, h = 200 })
			end
			ctx.hs.screen.mainScreen = function() error("no screen") end
			helpers.assert_eq(dialog.frame_beside_settings(geometry), { x = 7, y = 9, w = 300, h = 200 })
		end)
	end)
end

local function permission_dialog_show_cases_1()
	helpers.it("opens an ordinary focused window for Login Items", function()
		with_dialog(function(dialog, ctx)
			helpers.assert_eq(dialog.is_open(), false)
			helpers.assert_eq(dialog.show(ctx.spec("login_items")), true)
			helpers.assert_eq(drain(ctx), { "start Opening the login_items permission dialog…",
				"reserve permission_dialog", "window", "attach lease1", "commit lease1",
				"success The login_items permission dialog is open." })
			helpers.assert_eq(ctx.app, "permission_dialog")
			helpers.assert_eq(ctx.bound, "lease1")
			local spec = ctx.windows[1].spec
			helpers.assert_true(rawequal(ctx.attached, ctx.windows[1]))
			helpers.assert_eq(spec.frame, { x = 1040, y = 9, w = 460, h = 520 })
			helpers.assert_eq(spec.title, "[permission_dialog.window_title]")
			helpers.assert_eq(spec.usercontent, { id = "content1" })
			helpers.assert_eq(spec.html_string,
				dialog.render(dialog.content("login_items"), nil, "data:image/png;base64,GENERIC"))
			helpers.assert_eq(ctx.named_image, "NSApplicationIcon")
			helpers.assert_eq(ctx.icon_path, nil)
			helpers.assert_eq(spec.inject_i18n, false)
			helpers.assert_eq(spec.delete_on_close, true)
			helpers.assert_eq(spec.focus, true)
			helpers.assert_eq(spec.chrome, nil)
			helpers.assert_eq(dialog.is_open(), true)
			helpers.assert_eq(dialog.is_open("login_items"), true)
			helpers.assert_eq(dialog.is_open("accessibility"), false)
		end)
	end)

	helpers.it("floats the Accessibility steps unfocused with the named app's icon", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx, "accessibility_copies", { bundle_path = BUNDLE, copies = { "/c.app" } })
			helpers.assert_eq(ctx.icon_path, BUNDLE)
			helpers.assert_eq(window.spec.focus, false)
			helpers.assert_true(rawequal(window.spec.chrome, ctx.builder.PERMISSION_DIALOG_CHROME))
			helpers.assert_eq(window.spec.html_string, dialog.render(
				dialog.content("accessibility_copies", BUNDLE, { "/c.app" }), BUNDLE, "data:image/png;base64,APP"))
		end)
	end)

	for _, case in ipairs({
		{ "encodes to nothing", function() return { encodeAsURLString = function() return "" end } end, "" },
		{ "encodes to no string", function() return { encodeAsURLString = function() return 4 end } end, "4" },
		{ "raises", function() error("no icon", 0) end, "no icon" },
	}) do
		helpers.it("opens without an icon when the app icon " .. case[1], function()
			with_dialog(function(dialog, ctx)
				ctx.app_icon = case[2]
				helpers.assert_eq(dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })), true)
				helpers.assert_contains(table.concat(drain(ctx), "\n"),
					"warn App icon unavailable for the permission dialog: " .. case[3] .. ".")
				helpers.assert_eq(ctx.windows[1].spec.html_string:find("<img", 1, true), nil)
			end)
		end)
	end

	helpers.it("opens without an icon when macOS names no image", function()
		with_dialog(function(dialog, ctx)
			ctx.generic = nil
			helpers.assert_eq(dialog.show(ctx.spec("login_items")), true)
			helpers.assert_contains(table.concat(drain(ctx), "\n"), "unavailable for the permission dialog: nil.")
		end)
	end)
end

local function permission_dialog_show_cases_2()
	for _, case in ipairs({
		{ "a spec that is no table", function() return "login_items" end, "spec must be a table" },
		{ "an unknown kind", function(ctx) return ctx.spec("camera") end, "unknown permission kind camera" },
		{ "no settings action", function(ctx) local s = ctx.spec(); s.open_settings = nil; return s end,
			"open_settings must be a function" },
		{ "no bundle path", function(ctx) return ctx.spec("accessibility") end,
			"bundle_path must be the absolute path of an .app bundle" },
		{ "no copies", function(ctx) return ctx.spec("accessibility_copies", { bundle_path = BUNDLE }) end,
			"copies must be a non-empty list" },
		{ "empty copies", function(ctx) return ctx.spec("accessibility_copies", { bundle_path = BUNDLE, copies = {} }) end,
			"copies must be a non-empty list" },
		{ "copies that are no list", function(ctx)
			return ctx.spec("accessibility_copies", { bundle_path = BUNDLE, copies = "/c.app" }) end,
			"copies must be a non-empty list" },
		{ "a close owner that is no function", function(ctx) return ctx.spec("login_items", { on_closed = true }) end,
			"on_closed must be a function when given" },
	}) do
		helpers.it("refuses " .. case[1] .. " before any side effect", function()
			with_dialog(function(dialog, ctx)
				local spec = case[2](ctx)
				local ok, err = pcall(function() dialog.show(spec) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": permission_dialog.show: " .. case[3])
				helpers.assert_contains(err, "test_permission_dialog_", "blamed on the caller")
				helpers.assert_eq(ctx.log, {})
			end)
		end)
	end

	helpers.it("accepts a spec without a close owner", function()
		with_dialog(function(dialog, ctx)
			local spec = ctx.spec()
			spec.on_closed = nil
			helpers.assert_eq(dialog.show(spec), true)
			helpers.assert_eq(dialog.close(), true)
		end)
	end)

	helpers.it("shows nothing without a geometry or a bridge", function()
		with_dialog(function(dialog, ctx)
			ctx.refuse.geometry = true
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			helpers.assert_eq(drain(ctx), { "start Opening the login_items permission dialog…",
				"error The login_items permission dialog has no geometry in the apps manifest." })
			ctx.refuse.geometry, ctx.refuse.reserve = false, true
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			helpers.assert_eq(drain(ctx), { "start Opening the login_items permission dialog…",
				"reserve permission_dialog", "error The permission dialog bridge could not be created: no controller." })
			helpers.assert_eq(dialog.is_open(), false)
		end)
	end)
end

local function permission_dialog_show_cases_3()
	for _, case in ipairs({
		{ "the factory answers no window", function(ctx) ctx.build = function() return nil end end, "no window" },
		{ "the factory raises", function(ctx) ctx.build = function() error("factory", 0) end end, "factory" },
		{ "the bridge does not bind", function(ctx) ctx.refuse.bind = true end,
			": Permission dialog callback binding did not commit: bound elsewhere" },
	}) do
		helpers.it("releases the bridge and reports no close when " .. case[1], function()
			with_dialog(function(dialog, ctx)
				case[2](ctx)
				helpers.assert_eq(dialog.show(ctx.spec()), false)
				local log = drain(ctx)
				helpers.assert_contains(log[#log],
					"error The login_items permission dialog window could not be created: ")
				helpers.assert_contains(log[#log], case[3])
				if case[3] == "no window" then helpers.assert_contains(log[#log], "created: no window.") end
				helpers.assert_contains(table.concat(log, "\n"), "release lease1")
				helpers.assert_eq(ctx.closed, 0)
				helpers.assert_eq(dialog.is_open(), false)
				ctx.build, ctx.refuse = nil, {}
				helpers.assert_eq(dialog.show(ctx.spec()), true)
			end)
		end)
	end

	helpers.it("keeps no window that closed while it was built", function()
		with_dialog(function(dialog, ctx)
			ctx.build = function(window) window.spec.on_close(); return window end
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			local log = drain(ctx)
			helpers.assert_eq(log[#log], "warn The login_items permission dialog closed while opening.")
			helpers.assert_contains(table.concat(log, "\n"), "release lease1")
			helpers.assert_eq(ctx.closed, 1)
			helpers.assert_eq(dialog.is_open(), false)
			ctx.build = nil
			helpers.assert_eq(dialog.show(ctx.spec()), true)
		end)
	end)

	helpers.it("keeps no closed window even when its bridge release is refused", function()
		with_dialog(function(dialog, ctx)
			ctx.refuse.release = true
			ctx.build = function(window) window.spec.on_close(); return window end
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			local log = drain(ctx)
			helpers.assert_eq(log[#log], "warn The login_items permission dialog closed while opening.")
			helpers.assert_eq(dialog.is_open(), false)
		end)
	end)

	for _, stage in ipairs({ "attach", "commit" }) do
		helpers.it("closes a window whose bridge " .. stage .. " is refused", function()
			with_dialog(function(dialog, ctx)
				ctx.refuse[stage] = true
				helpers.assert_eq(dialog.show(ctx.spec()), false)
				helpers.assert_eq(ctx.windows[1].deletes, 1)
				helpers.assert_eq(dialog.is_open(), false)
				helpers.assert_eq(ctx.closed, 1)
			end)
		end)
	end
end

local function permission_dialog_show_cases_4()
	helpers.it("raises the open floating dialog within its level", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx, "accessibility", { bundle_path = BUNDLE })
			helpers.assert_eq(dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })), true)
			helpers.assert_eq(drain(ctx),
				{ "show", "info The accessibility permission dialog was already open; raised it." })
			ctx.on_show = function() error("gone", 0) end
			helpers.assert_eq(dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })), true)
			helpers.assert_eq(drain(ctx),
				{ "show", "warn The accessibility permission dialog could not be raised: gone." })
			helpers.assert_eq(window.shows, 2)
			helpers.assert_eq(#ctx.windows, 1)
		end)
	end)

	helpers.it("focuses the open ordinary dialog while it stays current", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			local during
			ctx.focus = function(options) during = options.is_current(); return nil end
			helpers.assert_eq(dialog.show(ctx.spec()), true)
			helpers.assert_eq(drain(ctx),
				{ "focus false", "info The login_items permission dialog was already open; raised it." })
			helpers.assert_true(rawequal(ctx.focused, window))
			helpers.assert_eq(during, true)
			ctx.focus = function() return false end
			dialog.show(ctx.spec())
			local log = drain(ctx)
			helpers.assert_contains(log[2], "could not be raised: ")
			helpers.assert_contains(log[2], ": the window could not be focused")
			local stale = ctx.focus_current
			ctx.on_delete = function() ctx.during_close = stale() end
			dialog.close()
			helpers.assert_eq(ctx.during_close, false, "a closing dialog takes no focus")
			helpers.assert_eq(stale(), false)
		end)
	end)

	helpers.it("replaces a dialog of another permission and tells its owner", function()
		with_dialog(function(dialog, ctx)
			local first = opened(dialog, ctx)
			helpers.assert_eq(dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })), true)
			helpers.assert_eq(first.deletes, 1)
			helpers.assert_eq(ctx.closed, 1)
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			helpers.assert_eq(#ctx.windows, 2)
		end)
	end)

	helpers.it("does not stack a dialog over one that will not close", function()
		with_dialog(function(dialog, ctx)
			opened(dialog, ctx)
			ctx.on_delete = function() error("busy", 0) end
			helpers.assert_eq(dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })), false)
			helpers.assert_eq(drain(ctx), { "delete", "error The login_items permission dialog deletion raised: busy.",
				"error The accessibility permission dialog could not replace the open one." })
			helpers.assert_eq(dialog.is_open("login_items"), true)
		end)
	end)
end

local function permission_dialog_show_cases_5()
	helpers.it("gives way to a dialog opened while the previous one closed", function()
		with_dialog(function(dialog, ctx)
			local nested
			local spec = ctx.spec()
			spec.on_closed = function()
				nested = dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE }))
			end
			helpers.assert_eq(dialog.show(spec), true)
			drain(ctx)
			helpers.assert_eq(dialog.show(ctx.spec("accessibility_copies", { bundle_path = BUNDLE, copies = { "c" } })),
				false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			helpers.assert_eq(#ctx.windows, 2)
			helpers.assert_contains(table.concat(drain(ctx), "\n"),
				"info A permission dialog opened during close; the accessibility_copies request was superseded.")
		end)
	end)

	helpers.it("refuses to show or close while a window is opening", function()
		with_dialog(function(dialog, ctx)
			local shown, closed, answered
			ctx.build = function(window)
				shown = dialog.show(ctx.spec())
				closed = dialog.close()
				ctx.post({ action = "later" })
				answered = #ctx.log
				return window
			end
			helpers.assert_eq(dialog.show(ctx.spec()), true)
			helpers.assert_eq(shown, false)
			helpers.assert_eq(closed, false)
			helpers.assert_eq(answered, 3, "a page message during the opening is ignored")
			helpers.assert_eq(#ctx.windows, 1)
		end)
	end)

	helpers.it("refuses to show or close while the window is being deleted or its bridge released", function()
		with_dialog(function(dialog, ctx)
			opened(dialog, ctx)
			local during = {}
			local function probe()
				during[#during + 1] = dialog.show(ctx.spec())
				during[#during + 1] = dialog.close()
			end
			ctx.on_delete = function(window)
				probe()
				ctx.post({ action = "open_settings" })
				window.spec.on_close()
			end
			ctx.on_release = probe
			helpers.assert_eq(dialog.close(), true)
			helpers.assert_eq(during, { false, false, false, false })
			helpers.assert_eq(#ctx.opened, 0)
			helpers.assert_eq(ctx.closed, 1)
		end)
	end)
end

helpers.describe("permission dialog content", function()
	permission_dialog_content_cases()
end)

helpers.describe("permission dialog page", function()
	permission_dialog_page_cases()
end)

helpers.describe("permission dialog show", function()
	permission_dialog_show_cases_1()
	permission_dialog_show_cases_2()
	permission_dialog_show_cases_3()
	permission_dialog_show_cases_4()
	permission_dialog_show_cases_5()
end)
