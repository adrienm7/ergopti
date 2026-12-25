--- tests/unit/menu/linux_menu_mut/test_menu_status_rows_mut.lua

--- ==============================================================================
--- MODULE: Problem Rows, Shortcut Hints, Notices And Timed Build (Linux)
--- DESCRIPTION:
--- The declared command of each component problem, the hint composed beside
--- Suspend, Reload and Quit, the notice ports and the menu rebuild timing.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_status_rows_mut_fixture")
local CODES = Fixture.CODES
local TOP_LEVEL = Fixture.TOP_LEVEL
local build_rows = Fixture.build_rows
local ROWS = Fixture.ROWS
local with_hint = Fixture.with_hint
local lookup = Fixture.lookup
local with_notice = Fixture.with_notice
local TAG = Fixture.TAG
local with_timed = Fixture.with_timed

helpers.describe("component problem rows: declared commands", function()
	helpers.it("draws the declared command of every code, then the boundary (menu-mut)", function()
		for code, command in pairs(CODES) do
			local rows, seen, lines = build_rows({ { code = code, title = "T", body = "B" } },
				{ top = TOP_LEVEL, show_result = true, boundary = { "end" } })
			helpers.assert_eq(seen.commands[1].id, command, code)
			helpers.assert_eq(seen.commands[1].menu, "linux_component_problems")
			helpers.assert_eq(seen.array, "top_level")
			helpers.assert_eq(rows[1].label, "R Label of " .. command)
			helpers.assert_eq(rows[2], "end")
			helpers.assert_eq(#rows, 2)
			helpers.assert_eq(seen.templates[1], "linux_component_problems_end")
			seen.commands[1].commands[command]()
			helpers.assert_eq(seen.shown[1], "T|B")
			helpers.assert_eq(#lines, 0)
		end
	end)

	helpers.it("draws nothing, not even the renderer's questions, when no problem holds (menu-mut)", function()
		local rows, seen = build_rows({}, { top = TOP_LEVEL, boundary = { "end" } })
		helpers.assert_eq(#rows, 0)
		helpers.assert_eq(seen.array, nil)
		helpers.assert_eq(#seen.templates, 0)
	end)

	helpers.it("shows no dot for a degraded problem and strips the joining space (menu-mut)", function()
		local rows, seen = build_rows({ { code = "windows_lgi", degraded = true } }, { top = TOP_LEVEL })
		helpers.assert_eq(seen.commands[1].getters.linux_component_health_dot(), "")
		helpers.assert_eq(rows[1].label, "Label of component_problem_windows_lgi")
		helpers.assert_eq(#rows, 1)
	end)

	helpers.it("logs a menu that declares no unreachable dot and shows none (menu-mut)", function()
		for _, top in ipairs({ false, {}, { { id = "llm", health_dot = { unreachable = "" } } },
			{ { id = "llm", health_dot = { unreachable = 3 } } } }) do
			local rows, _, lines = build_rows({ { code = "windows_lgi" } }, { top = top or nil })
			helpers.assert_eq(rows[1].label, "Label of component_problem_windows_lgi")
			helpers.assert_eq(lines[1], "error|" .. ROWS .. "|The menu declares no unreachable health dot; "
				.. "the problem rows show none.")
		end
	end)

	helpers.it("logs a status window that could not open (menu-mut)", function()
		local _, seen, lines = build_rows({ { code = "windows_webkit", title = "T", body = "B" } },
			{ top = TOP_LEVEL, show_result = false })
		seen.commands[1].commands.component_problem_windows_webkit()
		helpers.assert_eq(lines[1],
			"error|" .. ROWS .. "|Status window for 'windows_webkit' could not open; the explanation is in the log.")
	end)

	helpers.it("reports a problem without a row and adds no boundary alone (menu-mut)", function()
		local rows, seen, lines = build_rows({ { code = "no_such_code" } }, { top = TOP_LEVEL, boundary = { "end" } })
		helpers.assert_eq(#rows, 0)
		helpers.assert_eq(#seen.commands, 0)
		helpers.assert_eq(#seen.templates, 0)
		helpers.assert_eq(lines[1], "error|" .. ROWS .. "|Problem no_such_code has no linux_component_problems row; "
			.. "only its notice and log line remain.")
		rows = build_rows({ { code = "windows_lgi" } }, { top = TOP_LEVEL, refuse = true })
		helpers.assert_eq(#rows, 0)
	end)

	helpers.it("keeps the rows when the boundary template is refused (menu-mut)", function()
		local rows = build_rows({ { code = "windows_lgi" }, { code = "screen_vision_ocr" } }, { top = TOP_LEVEL })
		helpers.assert_eq(#rows, 2)
	end)
end)


helpers.describe("component problem rows: declared commands", function()
	helpers.it("reads the daemon's status and status window without dependencies (menu-mut)", function()
		local shown, built = {}, nil
		doubles.with_modules({
			["core.ui.engine.component_status"] = { current = function()
				return { { code = "windows_lgi", title = "Daemon", body = "Why" } }
			end },
			["tray.adapters.menu"] = { showStatusWindow = function(title, body)
				shown[#shown + 1] = title .. "|" .. body
				return true
			end },
			["menu.engine.manifest_menu"] = {
				get_array = function() return TOP_LEVEL end,
				command_row = function(_, id, commands) built = { id = id, commands = commands }; return { label = "x" } end,
				template_rows = function() return {} end,
			},
		}, function()
			local Rows = helpers.fresh_module("menu.ui.builder.component_status_rows")
			helpers.assert_eq(#Rows.build(), 1)
			helpers.assert_eq(#Rows.build("ignored"), 1)
			built.commands[built.id]()
		end)
		helpers.assert_eq(shown[1], "Daemon|Why")
	end)
end)


helpers.describe("tray shortcut hints: composing and decorating", function()
	helpers.it("fills label and chord as data and falls back without a catalogue (menu-mut)", function()
		with_hint(function() end, function(Hint)
			helpers.assert_eq(Hint.compose(lookup("{1}【{2}】{3}"), "A%1{2}", "B%2"), "A%1{2}【B%2】{3}")
			helpers.assert_eq(Hint.compose(lookup("{2}:{1}"), "a", "b"), "b:a")
			helpers.assert_eq(Hint.compose(function(key) return key end, "Reload", "AltGr"), "Reload (AltGr)")
		end)
	end)

	helpers.it("refuses a template without both slots, blaming the caller (menu-mut)", function()
		with_hint(function() end, function(Hint)
			for _, template in ipairs({ "only {1}", "only {2}", 12 }) do
				local ok, err = pcall(function()
					local text = Hint.compose(lookup(template), "a", "b")
					return text
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("test_menu_status_rows_mut", 1, true) ~= nil, tostring(err))
				helpers.assert_true(tostring(err):find("locale key menu.global.shortcut_hint does not hold {1} and {2}: "
					.. tostring(template), 1, true) ~= nil, tostring(err))
			end
		end)
	end)

	helpers.it("appends the chord to the drawn rows that have one (menu-mut)", function()
		local actions = {}
		with_hint(function(action)
			actions[#actions + 1] = action
			if action == "script_reload" then return "slot_a" end
			return nil
		end, function(Hint, lines)
			local rows = { { title = "<k.suspend>" }, { title = "<k.reload>" }, { title = "<k.quit>" } }
			helpers.assert_true(rawequal(Hint.decorate(rows, lookup("{1} [{2}]")), rows))
			helpers.assert_eq(rows[1].title, "<k.suspend>")
			helpers.assert_eq(rows[2].title, "<k.reload> [<sg_labels.slot_a>]")
			helpers.assert_eq(rows[3].title, "<k.quit>", "a row of another platform is not hinted")
			helpers.assert_eq(table.concat(actions, ","), "script_pause_toggle,script_reload")
			helpers.assert_eq(#lines, 0)
			helpers.assert_eq(Hint.decorate("no rows", lookup("{1}{2}")), "no rows")
			helpers.assert_eq(Hint.decorate(nil, lookup("{1}{2}")), nil)
		end)
	end)

	helpers.it("logs chords that cannot be read and leaves the rows (menu-mut)", function()
		with_hint(function() error("no chords", 0) end, function(Hint, lines)
			local rows = { { title = "<k.reload>" } }
			Hint.decorate(rows, lookup("{1} [{2}]"))
			helpers.assert_eq(rows[1].title, "<k.reload>")
			helpers.assert_eq(lines[1], "error|menu.ui.builder.shortcut_hint|The script chords could not be read — "
				.. "the 'script_reload' row shows no shortcut: no chords.")
		end)
	end)
end)


helpers.describe("menu notices: driver ports", function()
	helpers.it("sends a feature switch with its level and logs it (menu-mut)", function()
		with_notice(true, function(Notice, sent, lines)
			Notice.feature("Gestures", true)
			Notice.feature("Metrics", false)
			helpers.assert_eq(sent[1][1], "Gestures")
			helpers.assert_eq(sent[1][2].level, "success")
			helpers.assert_eq(sent[2][2].level, "error")
			helpers.assert_eq(lines[1], "info" .. TAG .. "Feature toggled from the menu: 'Gestures' → enabled.")
			helpers.assert_eq(#lines, 2)
		end)
	end)

	helpers.it("sends the start at login and quit refusal texts (menu-mut)", function()
		with_notice(false, function(Notice, sent, lines)
			local function translate(key) return "<" .. key .. ">" end
			Notice.start_at_login(translate, true)
			Notice.quit_refused(translate)
			helpers.assert_eq(sent[1][1], "<notify.start_at_login.enabled>")
			helpers.assert_eq(sent[2][1], "<notify.quit_refused>")
			helpers.assert_eq(lines[2], "warn" .. TAG .. "Start at login notification was not shown.")
			helpers.assert_eq(lines[3], "warn" .. TAG .. "Quit was refused; the user is notified.")
		end)
	end)
end)


helpers.describe("timed tray build", function()
	helpers.it("records, logs and judges the rebuild of the decorated tree (menu-mut)", function()
		with_timed(function(Timed, world, lines)
			local tree = { {}, {}, {} }
			local got = Timed.run(function(ctx) world.ctx = ctx; return tree end, "context")
			helpers.assert_true(rawequal(got, tree))
			helpers.assert_eq(world.ctx, "context")
			helpers.assert_true(rawequal(world.decorated, tree))
			helpers.assert_eq(world.lookup("x"), "g")
			helpers.assert_eq(world.stops[1][1], "menu.rebuild")
			helpers.assert_eq(world.stops[1][2], "t0")
			helpers.assert_eq(lines[1],
				"info|menu.ui.builder.timed_build|Menu tree rebuilt in 12.3 ms (3 top-level item(s)).")
			helpers.assert_eq(world.judged.n, 5)
			helpers.assert_true(rawequal(world.judged[1], world.logger))
			helpers.assert_eq(world.judged[2], "menu.ui.builder.timed_build")
			helpers.assert_eq(world.judged[3], "menu.rebuild")
			helpers.assert_eq(world.judged[4], 12.34)
			helpers.assert_eq(world.judged[5](), "budgets.menu_rebuild_ms")
		end)
	end)

	helpers.it("counts no item for a non table tree and records nothing on a failure (menu-mut)", function()
		with_timed(function(Timed, world, lines)
			Timed.run(function() return "broken" end)
			helpers.assert_eq(lines[1],
				"info|menu.ui.builder.timed_build|Menu tree rebuilt in 12.3 ms (0 top-level item(s)).")
			local ok, err = pcall(Timed.run, function() error("builder down", 0) end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "builder down")
			helpers.assert_eq(#world.stops, 1)
		end)
	end)
end)
