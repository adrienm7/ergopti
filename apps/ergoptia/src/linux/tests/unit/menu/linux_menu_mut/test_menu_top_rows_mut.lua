--- tests/unit/menu/linux_menu_mut/test_menu_top_rows_mut.lua

--- ==============================================================================
--- MODULE: Menu Top Level Rows (Linux)
--- DESCRIPTION:
--- The typing trainer, keyboard map, layout editor, Quit, Reload, Suspend and
--- « Anti-veille » rows: what each declares to the shared renderer and what its
--- click does with the daemon's ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.menu_top_rows_mut_fixture")
local assert_line = Fixture.assert_line
local manifest_double = Fixture.manifest_double
local with_part = Fixture.with_part
local without_manifest = Fixture.without_manifest
local WINDOW_ROWS = Fixture.WINDOW_ROWS
local click_quit = Fixture.click_quit
local click_reload = Fixture.click_reload
local REQUESTED = Fixture.REQUESTED
local auto_click_double = Fixture.auto_click_double

helpers.describe("menu top rows: rows that open a window", function()
	for _, case in ipairs(WINDOW_ROWS) do
		helpers.it(case.id .. " declares its command and opens through the webview manager (menu-mut)", function()
			local manifest, calls = manifest_double()
			local opened = {}
			with_part(case.part, {
				["menu.engine.manifest_menu"] = manifest,
				[case.target] = { [case.method] = function(webview) opened[#opened + 1] = webview; return "opened" end },
			}, function(part, lines)
				local webview = { show = function() end }
				local row = part.build({ webview = webview })
				helpers.assert_eq(row.id, case.id)
				helpers.assert_eq(calls[1].menu, "top_level")
				helpers.assert_eq(calls[1].id, case.id)
				helpers.assert_eq(calls[1].commands[case.id](), "opened")
				helpers.assert_true(rawequal(opened[1], webview))
				helpers.assert_eq(#lines, 0)
			end)
		end)

		helpers.it(case.id .. " refuses aloud without a usable webview manager (menu-mut)", function()
			local opened = 0
			for _, ctx in ipairs({ "none", {}, { webview = "x" }, { webview = {} }, { webview = { show = true } } }) do
				local manifest, calls = manifest_double()
				with_part(case.part, {
					["menu.engine.manifest_menu"] = manifest,
					[case.target] = { [case.method] = function() opened = opened + 1; return true end },
				}, function(part, lines)
					part.build(ctx)
					helpers.assert_eq(calls[1].commands[case.id](), false)
					assert_line(lines[1], case.log)
					helpers.assert_eq(#lines, 1)
				end)
			end
			helpers.assert_eq(opened, 0)
		end)

		helpers.it(case.id .. " draws nothing and says why without the renderer (menu-mut)", function()
			for _, broken in ipairs({ false, "not a table" }) do
				without_manifest(case.part, broken, function(part, lines)
					helpers.assert_eq(part.build({}), nil)
					assert_line(lines[1], case.gone)
				end)
			end
		end)
	end

	helpers.it("keyboard_map opens the shared page by its command id (menu-mut)", function()
		local manifest, calls = manifest_double()
		local opened = {}
		with_part("menu.ui.keyboard_map", {
			["menu.engine.manifest_menu"] = manifest,
			["core.ui.ui.webview_manager"] = { open_app = function(id) opened[#opened + 1] = id; return "shown" end },
		}, function(part, lines)
			helpers.assert_eq(part.build().id, "keyboard_map")
			helpers.assert_eq(calls[1].menu, "top_level")
			helpers.assert_eq(calls[1].commands.keyboard_map(), "shown")
			helpers.assert_eq(table.concat(opened, ","), "keyboard_map")
			helpers.assert_eq(#lines, 0)
		end)
		for _, broken in ipairs({ false, "not a table" }) do
			without_manifest("menu.ui.keyboard_map", broken, function(part, lines)
				helpers.assert_eq(part.build(), nil)
				helpers.assert_eq(lines[1],
					"error|menu.ui.keyboard_map|The menu manifest is unavailable — the keyboard map row is not drawn.")
			end)
		end
	end)
end)


helpers.describe("menu top rows: quit", function()
	helpers.it("logs the request and asks nothing when the daemon has no quit port (menu-mut)", function()
		local seen = click_quit(nil, { answer = false })
		helpers.assert_eq(seen.lines[1], "info|menu.ui.builder.quit|Quit requested via tray menu.")
		helpers.assert_eq(seen.runs, 0)
		helpers.assert_eq(#seen.refused, 0)
	end)

	helpers.it("hands the confirmation its ask, get and quit ports (menu-mut)", function()
		local quit = function() end
		local seen = click_quit(quit, { answer = true })
		helpers.assert_eq(seen.runs, 1)
		helpers.assert_true(rawequal(seen.ports.quit, quit))
		helpers.assert_true(rawequal(seen.ports.get, seen.i18n_safe))
		helpers.assert_eq(seen.reply, "asked")
		helpers.assert_eq(seen.asked.n, 4)
		helpers.assert_eq(table.concat(seen.asked, "|", 1, 4), "Title|<Text>|Quit|Cancel")
		helpers.assert_eq(#seen.refused, 0)
	end)

	helpers.it("announces only an explicit refusal, never a cancelled question (menu-mut)", function()
		local refused = click_quit(function() end, { answer = false })
		helpers.assert_eq(#refused.refused, 1)
		helpers.assert_true(rawequal(refused.refused[1], refused.i18n_safe))
		helpers.assert_eq(#click_quit(function() end, { answer = nil }).refused, 0)
	end)
end)


helpers.describe("menu top rows: reload", function()
	helpers.it("marks its row as joining a reload that already ran (menu-mut)", function()
		local calls = 0
		rawset(_G, "pending", nil)
		local lines, notices, row = click_reload({ on_reload = function() calls = calls + 1; return true end })
		helpers.assert_eq(rawget(_G, "pending"), nil, "the reload state stays local")
		helpers.assert_eq(row.joins_reload, true)
		helpers.assert_eq(calls, 1)
		helpers.assert_eq(notices, 0)
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1], REQUESTED)
	end)

	helpers.it("keeps a row the renderer refused as nothing (menu-mut)", function()
		local manifest = { command_row = function() return nil end }
		with_part("menu.ui.builder.reload", { ["menu.engine.manifest_menu"] = manifest }, function(part)
			helpers.assert_eq(part.build({}), nil)
		end)
	end)

	helpers.it("says so when the daemon has no reload port (menu-mut)", function()
		local lines, notices = click_reload({})
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1], "error|menu.ui.builder.reload|Reload requested but ctx.on_reload is absent"
			.. " — the menu cannot reload the daemon.")
		helpers.assert_eq(notices, 0)
	end)

	helpers.it("reports a refusal and shows its notice (menu-mut)", function()
		local lines, notices = click_reload({ on_reload = function() return false end })
		helpers.assert_eq(notices, 1)
		helpers.assert_eq(lines[2], "error|menu.ui.builder.reload|Reload request was refused: false.")
		helpers.assert_eq(#lines, 2)
	end)

	helpers.it("reports a raised reload even while one is in flight (menu-mut)", function()
		local lines, notices = click_reload({
			on_reload = function() error("boom", 0) end, reload_in_flight = function() return true end,
		})
		helpers.assert_eq(notices, 1)
		helpers.assert_eq(lines[2], "error|menu.ui.builder.reload|Reload request was refused: boom.")
	end)

	helpers.it("asks whether a reload runs only after a false answer (menu-mut)", function()
		local asked = 0
		local function in_flight() asked = asked + 1; return true end
		click_reload({ on_reload = function() return true end, reload_in_flight = in_flight })
		click_reload({ on_reload = function() error("boom", 0) end, reload_in_flight = in_flight })
		helpers.assert_eq(asked, 0)
		rawset(_G, "pending", nil)
		click_reload({ on_reload = function() return false end, reload_in_flight = in_flight })
		local leaked = rawget(_G, "pending")
		rawset(_G, "pending", nil)
		helpers.assert_eq(asked, 1)
		helpers.assert_eq(leaked, nil, "the reload state stays local")
	end)

	helpers.it("treats a false answer during a running reload as pending (menu-mut)", function()
		local lines, notices = click_reload({
			on_reload = function() return false end, reload_in_flight = function() return true end,
		})
		helpers.assert_eq(notices, 0)
		helpers.assert_eq(#lines, 1)
	end)

	helpers.it("refuses when the in-flight question is unanswered or says no (menu-mut)", function()
		for _, in_flight in ipairs({
			function() return false end, function() return "yes" end, function() error("unknown") end,
		}) do
			local _, notices = click_reload({ on_reload = function() return false end, reload_in_flight = in_flight })
			helpers.assert_eq(notices, 1)
		end
	end)
end)


helpers.describe("menu top rows: reload", function()
	helpers.it("accepts any answer other than false as a started reload (menu-mut)", function()
		local lines, notices = click_reload({ on_reload = function() return nil end })
		helpers.assert_eq(notices, 0)
		helpers.assert_eq(#lines, 1)
	end)

	helpers.it("warns when the refusal notice cannot be shown (menu-mut)", function()
		for _, notify in ipairs({ function() return false end, function() error("no bus") end }) do
			local lines = click_reload({ on_reload = function() return false end }, notify)
			helpers.assert_eq(lines[3], "warn|menu.ui.builder.reload|Reload refusal notification could not be shown.")
		end
		local lines = click_reload({ on_reload = function() return false end }, function() return nil end)
		helpers.assert_eq(#lines, 2)
	end)
end)


helpers.describe("menu top rows: suspend", function()
	helpers.it("declares a check row ticked only while paused (menu-mut)", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			local manifest, calls = manifest_double()
			with_part("menu.ui.builder.suspend", { ["menu.engine.manifest_menu"] = manifest }, function(part)
				helpers.assert_eq(part.build({ paused = case[1] }).id, "suspend")
				helpers.assert_eq(calls[1].kind, "check")
				helpers.assert_eq(calls[1].menu, "top_level")
				helpers.assert_eq(calls[1].id, "suspend")
				helpers.assert_eq(calls[1].getters.script_paused(), case[2])
			end)
		end
	end)

	helpers.it("toggles the pause through the daemon port and returns its answer (menu-mut)", function()
		local manifest, calls = manifest_double()
		local toggles = 0
		with_part("menu.ui.builder.suspend", { ["menu.engine.manifest_menu"] = manifest }, function(part, lines)
			part.build({ on_toggle_pause = function() toggles = toggles + 1; return "toggled" end })
			helpers.assert_eq(calls[1].commands.suspend(), "toggled")
			helpers.assert_eq(toggles, 1)
			helpers.assert_eq(lines[1], "info|menu.ui.builder.suspend|Pause toggle requested from the tray menu…")
		end)
	end)

	helpers.it("refuses aloud without a pause port (menu-mut)", function()
		local manifest, calls = manifest_double()
		with_part("menu.ui.builder.suspend", { ["menu.engine.manifest_menu"] = manifest }, function(part, lines)
			part.build({})
			helpers.assert_eq(calls[1].commands.suspend(), false)
			helpers.assert_eq(lines[1],
				"error|menu.ui.builder.suspend|Pause requested but ctx.on_toggle_pause is absent — nothing paused.")
		end)
	end)

	helpers.it("draws nothing and says why without the renderer (menu-mut)", function()
		for _, broken in ipairs({ false, "not a table" }) do
			without_manifest("menu.ui.builder.suspend", broken, function(part, lines)
				helpers.assert_eq(part.build({}), nil)
				helpers.assert_eq(lines[1],
					"error|menu.ui.builder.suspend|Manifest renderer unavailable — the Suspendre row is not drawn.")
			end)
		end
	end)
end)


helpers.describe("menu top rows: keep awake submenu", function()
	helpers.it("renders the declared keep_awake_menu with its commands, getters and lists (menu-mut)", function()
		local auto, calls = auto_click_double()
		local seen, opened = {}, 0
		local manifest = {
			template_rows = function(menu, commands, getters, lists)
				seen.template = { menu = menu, commands = commands, getters = getters, lists = lists }
				return { "admitted" }
			end,
			render_rows = function(rows, menu) seen.rendered = { rows = rows, menu = menu }; return { "drawn" } end,
		}
		with_part("menu.ui.builder.keep_awake", {
			["menu.engine.manifest_menu"] = manifest,
			["shortcuts.engine.actions.auto_click"] = auto,
			["core.ui.ui.keep_awake_library_bridge"] = { open = function() opened = opened + 1; return "library" end },
		}, function(part)
			helpers.assert_eq(part.build()[1], "drawn")
			local template = seen.template
			helpers.assert_eq(template.menu, "keep_awake_menu")
			helpers.assert_eq(seen.rendered.menu, "keep_awake_menu")
			helpers.assert_eq(seen.rendered.rows[1], "admitted")
			helpers.assert_eq(template.commands.keep_awake_switch(), "toggled keep_awake")
			helpers.assert_eq(template.commands.keep_awake_auto_click(), "toggled auto_click")
			helpers.assert_eq(template.commands.keep_awake_library(), "library")
			helpers.assert_eq(opened, 1)
			helpers.assert_eq(template.getters.keep_awake_switch_on(), true)
			helpers.assert_eq(template.getters.keep_awake_auto_click_on(), false)
			helpers.assert_eq(template.getters.keep_awake_auto_click_available(), "available")
			helpers.assert_eq(template.lists.keep_awake_presets(), "presets")
			helpers.assert_eq(template.lists.keep_awake_status(), "statuses")
			helpers.assert_eq(table.concat(calls, ","), "toggle:keep_awake,toggle:auto_click,on:keep_awake,on:auto_click")
		end)
	end)

	helpers.it("renders nothing when the declaration is refused (menu-mut)", function()
		local rendered = 0
		with_part("menu.ui.builder.keep_awake", {
			["menu.engine.manifest_menu"] = {
				template_rows = function() return nil end,
				render_rows = function() rendered = rendered + 1; return {} end,
			},
			["shortcuts.engine.actions.auto_click"] = auto_click_double(),
		}, function(part) helpers.assert_eq(part.build(), nil) end)
		helpers.assert_eq(rendered, 0)
		for _, broken in ipairs({ false, "not a table" }) do
			without_manifest("menu.ui.builder.keep_awake", broken, function(part)
				helpers.assert_eq(part.build(), nil)
			end)
		end
	end)
end)
