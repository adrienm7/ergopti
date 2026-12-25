--- tests/unit/onboarding/permission_windows/test_permission_assistant_page_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Window Behaviour Tests, page
--- DESCRIPTION:
--- Drives the assistant window over a fake window factory, controller pool,
--- drag panel and flow: the strings and rows it draws, the page it renders,
--- the drag icon that follows the window, the bridge actions and the offer
--- made once per install.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_assistant_mutation_fixture")

local Json = F.Json
local APP = F.APP
local APP_PATH = F.APP_PATH
local with_assistant = F.with_assistant
local drain = F.drain
local row = F.row
local view = F.view
local show = F.show
local drawn = F.drawn
local SWITCH = F.SWITCH
local ALLOW = F.ALLOW
local DRAG = F.DRAG
local PLUS = F.PLUS
local STYLE = F.STYLE
local SCRIPT = F.SCRIPT
local SLOT = F.SLOT
local slot_with = F.slot_with

local function permissions_assistant_strings_and_rows_cases_1()
	helpers.it("translates every text of the page", function()
		with_assistant(function(assistant)
			local function t(key) return "[permission_assistant." .. key .. "]" end
			local rows, status = {}, {}
			for _, id in ipairs({ "accessibility", "input_monitoring", "screen_recording", "driver_extension",
				"remap_input_monitoring" }) do
				rows[id] = { name = t(id .. ".name"), why = t(id .. ".why") }
			end
			for _, name in ipairs({ "granted", "missing", "failed", "unknown", "checking" }) do
				status[name] = t("status." .. name)
			end
			helpers.assert_eq(assistant.strings("My App"), {
				heading = t("heading") .. "(My App)", intro = t("intro"), allow = t("allow"), retry = t("retry"),
				open = "[permission_dialog.open_settings]", optional = t("optional"), done = t("done"),
				restart_body = t("restart_body"), restart = t("restart_button"), close = "[common.close]",
				status = status, rows = rows, watchdog_ms = 1235,
			})
		end)
	end)

	helpers.it("refuses a catalogue entry without strings", function()
		with_assistant(function(assistant, ctx)
			ctx.flow_module.PERMISSIONS = { { id = "camera" } }
			local ok, err = pcall(function() assistant.strings("App") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": permission_assistant: no strings for permission camera")
			helpers.assert_contains(err, "test_permission_assistant_", "blamed on the caller")
		end)
	end)

	helpers.it("names the app by its display name and another entry by its bundle", function()
		with_assistant(function(assistant, ctx)
			local name, path = assistant.entry("app")
			helpers.assert_eq(name, APP)
			helpers.assert_eq(path, APP_PATH)
			name, path = assistant.entry("remap_core")
			helpers.assert_eq(name, "Core Helper")
			helpers.assert_eq(path, "/Library/Remap/Core Helper.app")
			for _, target in ipairs({ function() return 7 end, function() error("unresolved", 0) end }) do
				ctx.target = target
				name, path = assistant.entry("app")
				helpers.assert_eq(name, APP)
				helpers.assert_eq(path, nil)
				name, path = assistant.entry("remap_core")
				helpers.assert_eq(name, "remap_core")
				helpers.assert_eq(path, nil)
			end
		end)
	end)

	helpers.it("gives each row its one action", function()
		with_assistant(function(assistant)
			local result = assistant.decorate(view({
				row("accessibility", "missing", { drag = true }),
				row("input_monitoring", "missing", { drag = false }),
				row("screen_recording", "checking", { drag = false, action = "old", drag_label = "old",
					fallback = "old" }),
				row("remap_input_monitoring", "unknown", { drag = true }),
				row("driver_extension", "missing", { action = "old", fallback = "old", drag_label = "old" }),
			}))
			helpers.assert_eq(result.rows, {
				row("accessibility", "missing", { drag = true, action = SWITCH, drag_label = DRAG, fallback = PLUS }),
				row("input_monitoring", "missing", { drag = false, action = ALLOW }),
				row("screen_recording", "checking", { drag = false }),
				row("remap_input_monitoring", "unknown", { drag = true,
					action = "[permission_assistant.action.switch](Core Helper)", drag_label = DRAG,
					fallback = "[permission_assistant.plus_fallback](/Library/Remap/Core Helper.app)" }),
				row("driver_extension", "missing"),
			})
		end)
	end)
end

local function permissions_assistant_strings_and_rows_cases_2()
	helpers.it("asks nothing of a granted or unreadable grant", function()
		with_assistant(function(assistant)
			for _, status in ipairs({ "granted", "failed" }) do
				local result = assistant.decorate(view({ row("accessibility", status,
					{ drag = true, action = "old", drag_label = "old", fallback = "old" }) }))
				helpers.assert_eq(result.rows, { row("accessibility", status, { drag = true }) })
			end
		end)
	end)

	helpers.it("keeps the + path alone once the icon gave up, and no path it cannot resolve", function()
		with_assistant(function(assistant, ctx)
			ctx.gave_up = true
			helpers.assert_eq(assistant.decorate(view({ row("accessibility", "missing", { drag = true }) })).rows,
				{ row("accessibility", "missing", { drag = true, action = SWITCH, fallback = PLUS }) })
			ctx.gave_up, ctx.target = false, function() return nil end
			helpers.assert_eq(assistant.decorate(view({ row("accessibility", "missing", { drag = true }) })).rows,
				{ row("accessibility", "missing", { drag = true, action = SWITCH, drag_label = DRAG }) })
		end)
	end)

	helpers.it("places the drag slot below the title bar", function()
		with_assistant(function(assistant, ctx)
			local frame = { x = 100, y = 50, w = 400, h = 528 }
			helpers.assert_eq({ assistant.slot_point(frame, { x = 12, y = 30, height = 500 }) }, { 112, 108 })
			helpers.assert_eq({ assistant.slot_point(frame, { x = 0, y = 0, height = 528 }) }, { 100, 50 })
			helpers.assert_eq({ assistant.slot_point(frame, { x = 1, y = 2, height = 600 }) }, { 101, 52 })
			helpers.assert_eq(assistant.bridge_name, "permission_assistant_bridge")
			helpers.assert_eq(ctx.factory("port"), { port = "port" })
			helpers.assert_true(rawequal(ctx.pool_logger, ctx.logger))
		end)
	end)
end

local function permissions_assistant_page_script_cases()
	helpers.it("renders the escaped heading, the styles, the script and its first view", function()
		with_assistant(function(assistant, ctx)
			ctx.locale = "a\"b"
			local strings = { heading = "<H & 'h'>", intro = "\"I\"</script>" }
			local first = view({ row("accessibility", "missing", { action = "</x>" }) })
			local function embedded(value) return (Json.encode(value):gsub("</", "<\\/")) end
			helpers.assert_eq(assistant.render(strings, first),
				"<!doctype html><html lang=\"a&quot;b\" dir=\"auto\"><head><meta charset=\"utf-8\"><style>" .. STYLE
				.. "</style></head><body><h1>&lt;H &amp; &#39;h&#39;&gt;</h1><p class=\"intro\">&quot;I&quot;&lt;/script&gt;</p>"
				.. "<div id=\"rows\"></div><div class=\"footer\" id=\"footer\"></div><script>var STRINGS="
				.. embedded(strings) .. ";" .. SCRIPT .. "draw(" .. embedded(first)
				.. ");send({action:'ready'});</script></body></html>")
		end)
	end)
end

local function permissions_assistant_window_cases_1()
	helpers.it("opens one ordinary window beside Settings", function()
		with_assistant(function(assistant, ctx)
			local window, ports = show(assistant, ctx, { row("accessibility", "missing") })
			helpers.assert_eq(drain(ctx), { "reserve permission_assistant", "window", "attach lease1", "commit lease1" })
			helpers.assert_eq(ctx.app, "permission_dialog")
			local spec = window.spec
			helpers.assert_eq(spec.frame, { beside = { width = 460, height = 520 } })
			helpers.assert_eq(spec.title, "[permission_assistant.window_title]")
			helpers.assert_eq(spec.usercontent, { id = "content1" })
			helpers.assert_eq(spec.inject_i18n, false)
			helpers.assert_eq(spec.delete_on_close, true)
			helpers.assert_eq(spec.focus, true)
			helpers.assert_eq(spec.chrome, nil)
			helpers.assert_true(rawequal(ctx.attached, window))
			helpers.assert_contains(spec.html_string, "[permission_assistant.heading](" .. APP .. ")")
			helpers.assert_contains(spec.html_string, ALLOW)
			helpers.assert_eq(window.scripts, {}, "nothing is drawn before the page is ready")
			helpers.assert_eq(ports.show_window(view(), false), true)
			helpers.assert_eq(#ctx.windows, 1)
		end)
	end)

	helpers.it("floats unfocused before Accessibility", function()
		with_assistant(function(assistant, ctx)
			local window = show(assistant, ctx, {}, true)
			helpers.assert_eq(window.spec.focus, false)
			helpers.assert_true(rawequal(window.spec.chrome, ctx.builder.PERMISSION_DIALOG_CHROME))
		end)
	end)

	helpers.it("draws the latest view once the page is ready, then every update", function()
		with_assistant(function(assistant, ctx)
			local window, ports = show(assistant, ctx, { row("accessibility", "checking") })
			ports.update_window(view({ row("accessibility", "missing") }))
			helpers.assert_eq(window.scripts, {})
			drain(ctx)
			ctx.post({ action = "ready" })
			helpers.assert_eq(drain(ctx), { "info The assistant page is ready; drawing the current statuses." })
			helpers.assert_eq(#window.scripts, 1)
			helpers.assert_eq(drawn(window.scripts[1]).rows[1], row("accessibility", "missing", { action = ALLOW }))
			ports.update_window(view({ row("accessibility", "granted") }, "done"))
			helpers.assert_eq(drawn(window.scripts[2]), view({ row("accessibility", "granted") }, "done"))
			ctx.evaluate = function() error("page gone", 0) end
			ports.update_window(view())
			helpers.assert_eq(drain(ctx), { "warn The assistant could not redraw: page gone." })
		end)
	end)

	helpers.it("draws a page that was ready before its window was recorded", function()
		with_assistant(function(assistant, ctx)
			ctx.build = function(window) ctx.post({ action = "ready" }); return window end
			local window = show(assistant, ctx, { row("accessibility", "missing") })
			helpers.assert_eq(#window.scripts, 1)
			helpers.assert_eq(drawn(window.scripts[1]).rows[1].action, ALLOW)
		end)
	end)

	helpers.it("shows nothing without a geometry or a bridge", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			ctx.refuse.geometry = true
			helpers.assert_eq(ports.show_window(view(), false), false)
			helpers.assert_eq(drain(ctx), {})
			ctx.refuse.geometry, ctx.refuse.reserve = false, true
			helpers.assert_eq(ports.show_window(view(), false), false)
			helpers.assert_eq(drain(ctx),
				{ "reserve permission_assistant", "error The assistant bridge could not be created: no controller." })
		end)
	end)
end

local function permissions_assistant_window_cases_2()
	for _, case in ipairs({
		{ "the factory answers no window", function(ctx) ctx.build = function() return nil end end, "no window" },
		{ "the factory raises", function(ctx) ctx.build = function() error("factory", 0) end end, "factory" },
		{ "the bridge does not bind", function(ctx) ctx.refuse.bind = true end,
			": bridge binding did not commit: bound elsewhere" },
	}) do
		helpers.it("releases the bridge when " .. case[1], function()
			with_assistant(function(assistant, ctx)
				local ports = assistant.production_ports()
				case[2](ctx)
				helpers.assert_eq(ports.show_window(view(), false), false)
				local log = drain(ctx)
				helpers.assert_contains(log[#log], "error The assistant window could not be created: ")
				helpers.assert_contains(log[#log], case[3])
				if case[3] == "no window" then helpers.assert_contains(log[#log], "created: no window.") end
				helpers.assert_contains(table.concat(log, "\n"), "release lease1")
				ctx.build, ctx.refuse = nil, {}
				helpers.assert_eq(ports.show_window(view(), false), true)
				helpers.assert_eq(ctx.windows[#ctx.windows].spec.usercontent, { id = "content2" })
			end)
		end)
	end

	for _, stage in ipairs({ "attach", "commit" }) do
		helpers.it("deletes a window whose bridge " .. stage .. " is refused", function()
			with_assistant(function(assistant, ctx)
				assistant.open()
				local ports = ctx.flows[1].ports
				ctx.refuse[stage] = true
				ctx.on_delete = function(window) window.spec.on_close(); error("late", 0) end
				helpers.assert_eq(ports.show_window(view(), false), false)
				local log = table.concat(drain(ctx), "\n")
				helpers.assert_contains(log, "delete\nhide\nreset\nrelease lease1")
				helpers.assert_eq(log:find("flow close", 1, true), nil, "a refused opening is no user close")
				ctx.refuse, ctx.on_delete = {}, nil
				helpers.assert_eq(ports.show_window(view(), false), true)
			end)
		end)
	end

	helpers.it("releases and tells the flow when the user closes the window", function()
		with_assistant(function(assistant, ctx)
			assistant.open()
			local ports = ctx.flows[1].ports
			ports.show_window(view(), false)
			local window = ctx.windows[1]
			drain(ctx)
			window.spec.on_close()
			helpers.assert_eq(drain(ctx), { "hide", "reset", "release lease1", "flow close window closed true" })
			ports.update_window(view())
			ports.raise_window()
			ports.close_window()
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(window.shows, 0)
			helpers.assert_eq(ports.show_window(view(), false), true)
			helpers.assert_eq(#ctx.windows, 2)
		end)
	end)

	helpers.it("releases its bridge once when the close is reported twice", function()
		with_assistant(function(assistant, ctx)
			local window = show(assistant, ctx)
			drain(ctx)
			window.spec.on_close()
			drain(ctx)
			window.spec.on_close()
			helpers.assert_eq(drain(ctx), { "hide", "reset" })
		end)
	end)
end

local function permissions_assistant_window_cases_3()
	helpers.it("releases a window closed by the user before any flow exists", function()
		with_assistant(function(assistant, ctx)
			local window = show(assistant, ctx)
			drain(ctx)
			window.spec.on_close()
			helpers.assert_eq(drain(ctx), { "hide", "reset", "release lease1" })
		end)
	end)

	helpers.it("closes its own window without telling the flow", function()
		with_assistant(function(assistant, ctx)
			assistant.open()
			local ports = ctx.flows[1].ports
			ports.show_window(view(), false)
			drain(ctx)
			ctx.on_delete = function(window) window.spec.on_close() end
			ports.close_window()
			helpers.assert_eq(drain(ctx), { "hide", "delete", "hide", "reset", "release lease1" })
			ports.close_window()
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("logs a deletion that raises and a release that is refused", function()
		with_assistant(function(assistant, ctx)
			local _, ports = show(assistant, ctx)
			drain(ctx)
			ctx.on_delete = function() error("busy", 0) end
			ctx.refuse.release = true
			ports.close_window()
			helpers.assert_eq(drain(ctx), { "hide", "delete", "error The assistant window deletion raised: busy.",
				"hide", "reset", "release lease1", "error The assistant bridge release did not commit: unref refused." })
		end)
	end)

	helpers.it("raises the open window and logs a refusal", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			ports.raise_window()
			ports.close_window()
			ports.update_window(view())
			helpers.assert_eq(drain(ctx), {})
			ports.show_window(view(), false)
			drain(ctx)
			ports.raise_window()
			helpers.assert_eq(ctx.windows[1].shows, 1)
			helpers.assert_eq(drain(ctx), {})
			ctx.on_show = function() error("hidden", 0) end
			ports.raise_window()
			helpers.assert_eq(drain(ctx), { "warn The assistant could not be raised: hidden." })
		end)
	end)

	helpers.it("ignores window operations while the window is being built", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			ctx.build = function(window)
				ports.raise_window()
				ports.update_window(view())
				return window
			end
			helpers.assert_eq(ports.show_window(view(), false), true)
			helpers.assert_eq(ctx.windows[1].shows, 0)
			helpers.assert_eq(ctx.windows[1].scripts, {})
			helpers.assert_eq(table.concat(drain(ctx), "\n"):find("warn", 1, true), nil)
		end)
	end)
end

local function permissions_assistant_drag_icon_cases_1()
	helpers.it("places the icon over the slot and follows the window", function()
		with_assistant(function(assistant, ctx)
			show(assistant, ctx)
			drain(ctx)
			ctx.post(SLOT)
			helpers.assert_eq(ctx.drags, { { path = APP_PATH, x = 112, y = 108 } })
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(ctx.timers[1].interval, 0.25)
			ctx.frame = function() return { x = 0, y = 0, w = 400, h = 500 } end
			ctx.timers[1].fire()
			helpers.assert_eq(ctx.drags[2], { path = APP_PATH, x = 12, y = 30 })
			ctx.post(slot_with("x", 40))
			helpers.assert_eq(ctx.drags[3].x, 40)
			helpers.assert_eq(#ctx.timers, 1, "one follow timer")
			helpers.assert_eq(drain(ctx), {})
			ctx.post({ action = "slot" })
			helpers.assert_eq(drain(ctx), { "hide" })
			helpers.assert_true(rawequal(ctx.cancelled[1], ctx.timers[1]))
			ctx.timers[1].fire()
			helpers.assert_eq(#ctx.drags, 3, "a dropped slot is not placed again")
		end)
	end)

	for _, case in ipairs({
		{ "no id", slot_with("id", nil) }, { "a numeric id", slot_with("id", 3) },
		{ "an unknown id", slot_with("id", "camera") }, { "a textual x", slot_with("x", "1") },
		{ "a textual y", slot_with("y", "1") }, { "no height", slot_with("height", nil) },
		{ "a list taking no app", slot_with("id", "driver_extension") },
	}) do
		helpers.it("hides the icon for a slot with " .. case[1], function()
			with_assistant(function(assistant, ctx)
				show(assistant, ctx)
				drain(ctx)
				ctx.post(case[2])
				helpers.assert_eq(drain(ctx), { "hide" })
				helpers.assert_eq(ctx.drags, {})
				helpers.assert_eq(ctx.timers, {})
			end)
		end)
	end

	for _, frame in ipairs({
		{ function() error("no frame", 0) end, "no frame" }, { function() return 4 end, "4" },
	}) do
		helpers.it("places nothing when the frame answers " .. frame[2], function()
			with_assistant(function(assistant, ctx)
				show(assistant, ctx)
				drain(ctx)
				ctx.frame = frame[1]
				ctx.post(SLOT)
				helpers.assert_eq(drain(ctx), { "warn The assistant frame could not be read: " .. frame[2] .. "." })
				helpers.assert_eq(ctx.drags, {})
			end)
		end)
	end

	helpers.it("logs a missing app to drag", function()
		with_assistant(function(assistant, ctx)
			show(assistant, ctx)
			ctx.target = function() return nil end
			drain(ctx)
			ctx.post(SLOT)
			helpers.assert_eq(drain(ctx), { "error No app to drag for accessibility." })
			helpers.assert_eq(ctx.drags, {})
		end)
	end)
end

helpers.describe("permissions assistant strings and rows", function()
	permissions_assistant_strings_and_rows_cases_1()
	permissions_assistant_strings_and_rows_cases_2()
end)

helpers.describe("permissions assistant page script", function()
	permissions_assistant_page_script_cases()
end)

helpers.describe("permissions assistant window", function()
	permissions_assistant_window_cases_1()
	permissions_assistant_window_cases_2()
	permissions_assistant_window_cases_3()
end)

helpers.describe("permissions assistant drag icon", function()
	permissions_assistant_drag_icon_cases_1()
end)
