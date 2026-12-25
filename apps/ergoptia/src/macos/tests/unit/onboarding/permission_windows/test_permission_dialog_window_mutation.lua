--- tests/unit/onboarding/permission_windows/test_permission_dialog_window_mutation.lua

--- ==============================================================================
--- MODULE: Permission Dialog Behaviour Tests, window
--- DESCRIPTION:
--- Drives the permission dialog over a fake window factory and controller pool:
--- the translated content, the page it renders, the one-dialog ownership and
--- every refusal of the native window and bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_dialog_mutation_fixture")

local BUNDLE = F.BUNDLE
local with_dialog = F.with_dialog
local drain = F.drain
local opened = F.opened
local permission = F.permission

local function permission_dialog_show_cases_6()
	helpers.it("retries a refused bridge release before opening again", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			ctx.refuse.release = true
			helpers.assert_eq(dialog.close(), false)
			helpers.assert_eq(drain(ctx), { "delete", "release lease1",
				"error The login_items permission dialog bridge release did not commit: unref refused." })
			helpers.assert_eq(ctx.closed, 0)
			helpers.assert_eq(dialog.is_open(), false, "the window is gone")
			helpers.assert_eq(dialog.is_open("login_items"), false)
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			helpers.assert_eq(#ctx.windows, 1)
			ctx.refuse.release = false
			drain(ctx)
			helpers.assert_eq(dialog.show(ctx.spec()), true)
			helpers.assert_eq(window.deletes, 1, "a closed window is not deleted again")
			helpers.assert_eq(ctx.closed, 1)
			helpers.assert_eq(#ctx.windows, 2)
		end)
	end)

	helpers.it("answers nothing from a closed window whose bridge is retained", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			ctx.refuse.release = true
			window.spec.on_close()
			drain(ctx)
			ctx.post({ action = "open_settings" })
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(#ctx.opened, 0)
		end)
	end)

	helpers.it("releases the bridge once when the window reports its close during the release", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			local nested = false
			ctx.on_release = function()
				if not nested then nested = true; window.spec.on_close() end
			end
			helpers.assert_eq(dialog.close(), true)
			local releases = 0
			for _, line in ipairs(drain(ctx)) do
				if line == "release lease1" then releases = releases + 1 end
			end
			helpers.assert_eq(releases, 1)
		end)
	end)

	helpers.it("counts a failed opening whose bridge is retained as closed", function()
		with_dialog(function(dialog, ctx)
			ctx.build = function() return nil end
			ctx.refuse.release = true
			helpers.assert_eq(dialog.show(ctx.spec()), false)
			helpers.assert_eq(dialog.is_open(), false)
			ctx.build, ctx.refuse = nil, {}
			helpers.assert_eq(dialog.show(ctx.spec()), true)
			helpers.assert_eq(#ctx.windows, 2)
		end)
	end)

	helpers.it("opens nothing when a close owner reopens during the retried release", function()
		with_dialog(function(dialog, ctx)
			local spec = ctx.spec()
			spec.on_closed = function() dialog.show(ctx.spec("accessibility", { bundle_path = BUNDLE })) end
			dialog.show(spec)
			ctx.refuse.release = true
			dialog.close()
			ctx.refuse.release = false
			helpers.assert_eq(dialog.show(ctx.spec("login_items")), false)
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			helpers.assert_eq(#ctx.windows, 2)
		end)
	end)
end

local function permission_dialog_buttons_and_close_cases_1()
	helpers.it("reopens the pane and reports a pane that will not open", function()
		with_dialog(function(dialog, ctx)
			local answer = true
			opened(dialog, ctx, "login_items", { open_settings = function()
				if answer == "raise" then error("no pane", 0) end
				return answer
			end })
			local reopening = "info Reopening the login_items Settings pane from the permission dialog."
			ctx.post({ action = "open_settings" })
			helpers.assert_eq(drain(ctx), { reopening })
			for _, case in ipairs({ { false, "false" }, { 1, "1" }, { "raise", "no pane" } }) do
				answer = case[1]
				ctx.post({ action = "open_settings" })
				helpers.assert_eq(drain(ctx),
					{ reopening, "error The login_items Settings pane could not be opened: " .. case[2] .. "." })
			end
			helpers.assert_eq(dialog.is_open(), true)
		end)
	end)

	helpers.it("closes on Later and ignores anything else", function()
		with_dialog(function(dialog, ctx)
			opened(dialog, ctx)
			ctx.post({ action = "quit" })
			helpers.assert_eq(drain(ctx), { "warn The permission dialog ignored an unknown action: quit." })
			ctx.post("later")
			ctx.raw_post("later")
			helpers.assert_eq(drain(ctx), { "warn The permission dialog ignored an unknown action: nil.",
				"warn The permission dialog ignored an unknown action: nil." })
			ctx.post({ action = "later" })
			helpers.assert_eq(drain(ctx), { "info The login_items permission dialog was dismissed for later.",
				"delete", "release lease1", "on_closed", "info The login_items permission dialog closed." })
			ctx.post({ action = "later" })
			helpers.assert_eq(drain(ctx), {}, "a closed dialog answers nothing")
		end)
	end)

	helpers.it("releases at once when the user closes the window", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			window.spec.on_close()
			helpers.assert_eq(drain(ctx), { "info The login_items permission dialog was closed by the user.",
				"release lease1", "on_closed" })
			helpers.assert_eq(window.deletes, 0)
			helpers.assert_eq(dialog.is_open(), false)
			window.spec.on_close()
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("logs a close owner that raises and calls it once", function()
		with_dialog(function(dialog, ctx)
			local calls = 0
			opened(dialog, ctx, "login_items", { on_closed = function() calls = calls + 1; error("owner", 0) end })
			helpers.assert_eq(dialog.close("login_items"), true)
			local log = table.concat(drain(ctx), "\n")
			helpers.assert_contains(log, "error The login_items permission dialog owner failed on close: owner")
			helpers.assert_contains(log, "stack traceback")
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("closes only the named permission", function()
		with_dialog(function(dialog, ctx)
			helpers.assert_eq(dialog.close(), true)
			helpers.assert_eq(dialog.close("login_items"), true)
			local window = opened(dialog, ctx)
			helpers.assert_eq(dialog.close("accessibility"), true)
			helpers.assert_eq(window.deletes, 0)
			helpers.assert_eq(dialog.close(), true)
			helpers.assert_eq(window.deletes, 1)
		end)
	end)
end

local function permission_dialog_buttons_and_close_cases_2()
	helpers.it("accepts a deletion that raised after the window reported its close", function()
		with_dialog(function(dialog, ctx)
			opened(dialog, ctx)
			ctx.on_delete = function(window) window.spec.on_close(); error("late", 0) end
			helpers.assert_eq(dialog.close(), true)
			local log = drain(ctx)
			helpers.assert_contains(table.concat(log, "\n"), "deletion raised: late.")
			helpers.assert_eq(ctx.closed, 1)
		end)
	end)

	helpers.it("can be retried after a deletion that raised", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx)
			ctx.on_delete = function() error("busy", 0) end
			helpers.assert_eq(dialog.close(), false)
			ctx.on_delete = nil
			helpers.assert_eq(dialog.close(), true)
			helpers.assert_eq(window.deletes, 2)
		end)
	end)
end

local function permission_dialog_accessibility_guide_cases()
	helpers.it("shows the lone-copy steps and returns their close", function()
		with_dialog(function(dialog, ctx)
			local close = dialog.guide_accessibility(permission(ctx), {})
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			drain(ctx)
			close()
			helpers.assert_eq(dialog.is_open(), false)
			helpers.assert_eq(drain(ctx),
				{ "delete", "release lease1", "info The accessibility permission dialog closed." })
		end)
	end)

	helpers.it("shows the steps naming the other copies", function()
		with_dialog(function(dialog, ctx)
			local close = dialog.guide_accessibility(permission(ctx), { "/old/Old.app" })
			helpers.assert_eq(dialog.is_open("accessibility_copies"), true)
			helpers.assert_contains(ctx.windows[1].spec.html_string, "(/old/Old.app)")
			close()
			helpers.assert_eq(dialog.is_open(), false)
		end)
	end)

	helpers.it("closes no other permission's dialog", function()
		with_dialog(function(dialog, ctx)
			local close = dialog.guide_accessibility(permission(ctx), {})
			dialog.show(ctx.spec("login_items"))
			close()
			helpers.assert_eq(dialog.is_open("login_items"), true)
		end)
	end)

	helpers.it("logs an app it cannot name", function()
		with_dialog(function(dialog, ctx)
			ctx.path_error = "not bundled"
			local close = dialog.guide_accessibility(permission(ctx), {})
			helpers.assert_eq(drain(ctx), { "error The accessibility dialog cannot name the app: not bundled.",
				"warn The accessibility dialog is not shown; the Settings pane and the macOS prompt remain." })
			helpers.assert_eq(type(close), "function")
		end)
	end)

	helpers.it("never raises when opening or closing raises", function()
		with_dialog(function(dialog, ctx)
			local close = dialog.guide_accessibility({ grant_app_path = function() error("boom", 0) end }, {})
			local log = drain(ctx)
			helpers.assert_eq(#log, 1)
			helpers.assert_contains(log[1], "error The accessibility dialog raised while opening: boom")
			dialog.close = function() error("shut", 0) end
			close()
			log = drain(ctx)
			helpers.assert_contains(log[1], "error The accessibility dialog close raised: shut")
		end)
	end)

	helpers.it("refuses copies that are no list", function()
		with_dialog(function(dialog, ctx)
			local ok, err = pcall(function() dialog.guide_accessibility(permission(ctx)) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": permission_dialog.guide_accessibility: copies must be a list")
			helpers.assert_contains(err, "test_permission_dialog_")
		end)
	end)
end

helpers.describe("permission dialog show", function()
	permission_dialog_show_cases_6()
end)

helpers.describe("permission dialog buttons and close", function()
	permission_dialog_buttons_and_close_cases_1()
	permission_dialog_buttons_and_close_cases_2()
end)

helpers.describe("permission dialog Accessibility guide", function()
	permission_dialog_accessibility_guide_cases()
end)
