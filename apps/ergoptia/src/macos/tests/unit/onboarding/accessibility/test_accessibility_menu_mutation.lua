--- tests/unit/onboarding/accessibility/test_accessibility_menu_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Wait Menu Behaviour Tests
--- DESCRIPTION:
--- Compares the whole call log of the waiting menu: its rows, the icon, the
--- refusals macOS can answer and the production ports it is built from.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "onboarding.ui.accessibility_menu"
local TAG = "onboarding.accessibility_menu"

local FAKED = { NAME, "core.logger.engine.logger", "core.i18n.engine.i18n", "menu.ui.menubar_logo",
	"tray.adapters.menu", "menu.engine.manifest_reader", "core.fs.engine.paths",
	"updater.adapters.update_launcher", "diagnostics.ui.healthcheck.report" }

local ACTIONS = { "open_settings", "show_steps", "check_updates", "bug_report", "quit" }

local ABSENCE = "startup.permission_missing:permission_assistant.accessibility.name"

local ROWS = {
	{ title = ABSENCE, disabled = true },
	{ title = "startup.permission_missing_effect", disabled = true },
	{ title = "permission_dialog.open_settings" },
	{ title = "menu.global.permissions_assistant" },
	{ title = "-" },
	{ title = "menu.about.check_for_updates" },
	{ title = "menu.debug.report_bug" },
	{ title = "-" },
	{ title = "menu.global.quit_macos" },
}

--- Loads a fresh module over a recording logger and runs the scenario.
local function with_menu(scenario)
	helpers.with_fresh_modules(FAKED, function()
		local ctx = { log = {} }
		local function push(line) ctx.log[#ctx.log + 1] = line end
		ctx.push = push
		local logger = {}
		for _, name in ipairs({ "info", "warn", "error" }) do
			logger[name] = function(tag, message, ...) push(name .. " " .. tag .. " " .. string.format(message, ...)) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		ctx.answers = {}
		local function answer(port)
			if ctx.answers[port] == nil then return true end
			return ctx.answers[port]
		end
		ctx.tray = {}
		for _, name in ipairs({ "setMenu", "setIcon", "setTitle", "setTooltip" }) do
			ctx.tray[name] = function(value) ctx[name] = value; push(name); return answer(name) end
		end
		ctx.image = { setSize = function(self, size) self.size = size; push("setSize") end }
		local actions = {}
		for _, name in ipairs(ACTIONS) do actions[name] = function() push("run " .. name) end end
		ctx.deps = {
			tray = ctx.tray, actions = actions, missing_title = "?",
			text = function(key, value) return value and (key .. ":" .. value) or key end,
			load_logo = function() return ctx.image end,
		}
		scenario(require(NAME), ctx)
	end)
end

--- The rows without their callbacks.
local function shape(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = { title = row.title, disabled = row.disabled } end
	return out
end

local FAILED = "error " .. TAG .. " The menu-bar item of the Accessibility wait did not show: "

local function accessibility_wait_menu_rows_cases_1()
	helpers.it("lists the absence, its effect and the actions in order", function()
		with_menu(function(menu, ctx)
			local rows = menu.rows(ctx.deps)
			helpers.assert_eq(shape(rows), ROWS)
			local with_callback = {}
			for index, row in ipairs(rows) do
				if row.fn then with_callback[#with_callback + 1] = index; row.fn() end
			end
			helpers.assert_eq(with_callback, { 3, 4, 6, 7, 9 })
			helpers.assert_eq(ctx.log, { "run open_settings", "run show_steps", "run check_updates",
				"run bug_report", "run quit" })
		end)
	end)

	helpers.it("logs a raising row with its name and traceback", function()
		with_menu(function(menu, ctx)
			ctx.deps.actions.bug_report = function() error("no window", 0) end
			menu.rows(ctx.deps)[7].fn()
			helpers.assert_eq(#ctx.log, 1)
			helpers.assert_contains(ctx.log[1],
				"error " .. TAG .. " The waiting menu's 'bug_report' row failed: no window")
			helpers.assert_contains(ctx.log[1], "stack traceback")
		end)
	end)

	helpers.it("draws rows, icon and tooltip, then says so", function()
		with_menu(function(menu, ctx)
			helpers.assert_eq(menu.ICON_SIDE, 19)
			helpers.assert_eq(menu.show(ctx.deps), true)
			helpers.assert_eq(shape(ctx.setMenu), ROWS)
			helpers.assert_eq(ctx.image.size, { w = 19, h = 19 })
			helpers.assert_true(rawequal(ctx.setIcon.imageData, ctx.image))
			helpers.assert_eq(ctx.setIcon.title, "")
			helpers.assert_eq(ctx.setTooltip, ABSENCE)
			helpers.assert_eq(ctx.log, { "setMenu", "setSize", "setIcon", "setTooltip",
				"info " .. TAG .. " The menu-bar item names the missing Accessibility permission." })
		end)
	end)

	helpers.it("writes the missing-logo sign as the title", function()
		with_menu(function(menu, ctx)
			ctx.image = nil
			helpers.assert_eq(menu.show(ctx.deps), true)
			helpers.assert_eq(ctx.setTitle, "?")
			helpers.assert_eq(ctx.setIcon, nil)
		end)
	end)

	for _, case in ipairs({
		{ "setMenu", false, { "setMenu" } }, { "setMenu", 1, { "setMenu" } },
		{ "setIcon", false, { "setMenu", "setSize", "setIcon" } },
		{ "setIcon", 1, { "setMenu", "setSize", "setIcon" } },
		{ "setTooltip", false, { "setMenu", "setSize", "setIcon", "setTooltip" } },
		{ "setTooltip", 1, { "setMenu", "setSize", "setIcon", "setTooltip" } },
	}) do
		helpers.it("is not shown when " .. case[1] .. " answers " .. tostring(case[2]), function()
			with_menu(function(menu, ctx)
				ctx.answers[case[1]] = case[2]
				helpers.assert_eq(menu.show(ctx.deps), false)
				local expected = case[3]
				expected[#expected + 1] = FAILED .. "false."
				helpers.assert_eq(ctx.log, expected)
				ctx.log = {}
				menu.starting(ctx.deps.text)
				helpers.assert_eq(ctx.log, {}, "a refused item is not closed later")
			end)
		end)
	end
end

local function accessibility_wait_menu_rows_cases_2()
	helpers.it("is not shown when the missing-logo title is refused", function()
		with_menu(function(menu, ctx)
			ctx.image = nil
			ctx.answers.setTitle = false
			helpers.assert_eq(menu.show(ctx.deps), false)
		end)
	end)

	helpers.it("is not shown when the tray raises, and logs the cause", function()
		with_menu(function(menu, ctx)
			ctx.tray.setMenu = function() error("tray gone", 0) end
			helpers.assert_eq(menu.show(ctx.deps), false)
			helpers.assert_eq(#ctx.log, 1)
			helpers.assert_contains(ctx.log[1], FAILED .. "tray gone")
			helpers.assert_contains(ctx.log[1], "stack traceback")
		end)
	end)

	for _, name in ipairs(ACTIONS) do
		helpers.it("refuses a missing " .. name .. " action before touching the tray", function()
			with_menu(function(menu, ctx)
				ctx.deps.actions[name] = "not a function"
				local ok, err = pcall(function() menu.show(ctx.deps) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": accessibility_menu.show: actions." .. name .. " must be a function")
				helpers.assert_contains(err, "test_accessibility_menu_mutation", "blamed on the caller")
				helpers.assert_eq(ctx.log, {})
			end)
		end)
	end
end

helpers.describe("accessibility wait menu rows", function()
	accessibility_wait_menu_rows_cases_1()
	accessibility_wait_menu_rows_cases_2()
end)

local WARNING = "warn " .. TAG .. " The waiting menu could not be closed; the full menu replaces it."

local function accessibility_wait_menu_handover_cases()
	helpers.it("greys the item once, only after it was shown", function()
		with_menu(function(menu, ctx)
			menu.starting(ctx.deps.text)
			helpers.assert_eq(ctx.log, {})
			menu.show(ctx.deps)
			ctx.log = {}
			menu.starting(ctx.deps.text)
			helpers.assert_eq(ctx.setMenu, { { title = "startup.permission_granted_starting", disabled = true } })
			helpers.assert_eq(ctx.setTooltip, "startup.permission_granted_starting")
			helpers.assert_eq(ctx.log, { "setMenu", "setTooltip" })
			ctx.log = {}
			menu.starting(ctx.deps.text)
			helpers.assert_eq(ctx.log, {})
		end)
	end)

	for _, case in ipairs({ { "setMenu", { "setMenu", WARNING } }, { "setTooltip", { "setMenu", "setTooltip", WARNING } } }) do
		for _, refusal in ipairs({ false, 1 }) do
			helpers.it("warns when closing gets " .. tostring(refusal) .. " from " .. case[1], function()
				with_menu(function(menu, ctx)
					menu.show(ctx.deps)
					ctx.answers[case[1]] = refusal
					ctx.log = {}
					menu.starting(ctx.deps.text)
					helpers.assert_eq(ctx.log, case[2])
				end)
			end)
		end
	end
end

helpers.describe("accessibility wait menu handover", function()
	accessibility_wait_menu_handover_cases()
end)

local function accessibility_wait_menu_production_ports_cases()
	helpers.it("wires the real tray, texts, paused logo and rows", function()
		with_menu(function(menu, ctx)
			local tray, get = {}, function() end
			local loaded, chosen = {}, {}
			local exists = function() end
			package.loaded["tray.adapters.menu"] = tray
			package.loaded["core.i18n.engine.i18n"] = { get = get }
			package.loaded["menu.ui.menubar_logo"] = {
				MISSING_TITLE = "missing-sign",
				file_exists = exists,
				choose = function(...) chosen[#chosen + 1] = { ... }; return ctx.logo end,
				load_image = function(path) loaded[#loaded + 1] = path; return "image of " .. path end,
			}
			package.loaded["menu.engine.manifest_reader"] = { default_for = function(key)
				helpers.assert_eq(key, require("settings.engine.keys").KEY.UI_MENUBAR_ICON)
				return "variant-x"
			end }
			package.loaded["core.fs.engine.paths"] = { shared = function(rel) return ctx.root and (ctx.root .. rel) end }
			package.loaded["updater.adapters.update_launcher"] = { request_check = function() return "checked" end }
			local reports = {}
			package.loaded["diagnostics.ui.healthcheck.report"] = {
				report_bug = function(options) reports[#reports + 1] = options; return "reported" end,
			}
			local mine = { open_settings = function() end, show_steps = function() end, quit = function() end }
			local deps = menu.production_deps(mine)
			helpers.assert_true(rawequal(deps.tray, tray))
			helpers.assert_true(rawequal(deps.text, get))
			helpers.assert_eq(deps.missing_title, "missing-sign")
			helpers.assert_true(rawequal(deps.actions.open_settings, mine.open_settings))
			helpers.assert_true(rawequal(deps.actions.show_steps, mine.show_steps))
			helpers.assert_true(rawequal(deps.actions.quit, mine.quit))
			helpers.assert_eq(deps.actions.check_updates(), "checked")
			helpers.assert_eq(deps.actions.bug_report(), "reported")
			helpers.assert_eq(reports, { {} })
			ctx.root, ctx.logo = "/shared/", "/shared/tray/data/logo.png"
			helpers.assert_eq(deps.load_logo(), "image of /shared/tray/data/logo.png")
			helpers.assert_eq(chosen[1][1], "/shared/tray/data/")
			helpers.assert_eq(chosen[1][2], "variant-x")
			helpers.assert_eq(chosen[1][3], true, "the paused logo")
			helpers.assert_true(rawequal(chosen[1][4], exists))
			ctx.root, ctx.logo = nil, nil
			helpers.assert_eq(deps.load_logo(), nil)
			helpers.assert_eq(chosen[2][1], "")
			helpers.assert_eq(#loaded, 1, "no logo, no image load")
		end)
	end)
end

helpers.describe("accessibility wait menu production ports", function()
	accessibility_wait_menu_production_ports_cases()
end)
