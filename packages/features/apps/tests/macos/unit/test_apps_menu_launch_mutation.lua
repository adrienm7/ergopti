--- tests/unit/apps/test_apps_menu_launch_mutation.lua

--- ==============================================================================
--- MODULE: Applications Launch Guards
--- DESCRIPTION:
--- Launch argv, task ownership and bring-to-front of apps/ui/menu/apps.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.apps_menu_mutation_fixture")

local with_menu, bundles, messages = Fixture.with_menu, Fixture.bundles, Fixture.messages
local rows_of, APPS = Fixture.rows_of, Fixture.APPS





-- ============================
-- ============================
-- ======= 1/ Launching =======
-- ============================
-- ============================

--- Builds one bundle row and runs its action.
local function open_bundle(menu, world, ctx, display)
	bundles(world, "a.app")
	world.plists[APPS .. "/a.app"] = { CFBundleName = display or "Tool" }
	local row = rows_of(menu, world, ctx)[1]
	world.lines = {}
	return row.action()
end

local function launch_request_cases()
	helpers.it("opens the bundle with the locale environment and pins the task", function()
		with_menu(function(menu, world, ctx)
			helpers.assert_eq(open_bundle(menu, world, ctx), true)
			local task = world.tasks[1]
			helpers.assert_eq(task.label, "Bundled app launch")
			helpers.assert_eq(task.path, "/usr/bin/open")
			helpers.assert_eq(task.stream(), false)
			helpers.assert_eq(task.arguments, { "-n", "--env", "ERGOPTI_LOCALE=de", "--env",
				"ERGOPTI_LOCALES_DIR=/shared/locales", APPS .. "/a.app" })
			helpers.assert_eq(world.shared_rel, "core/i18n/data/locales")
			helpers.assert_eq(world.started, { task, "Bundled app launch" })
			helpers.assert_eq(menu._active_tasks[task], true)
			helpers.assert_eq(messages(world, "info"), { "Opening bundled app 'Tool'…" })
			helpers.assert_eq(world.offers, {})
		end)
	end)

	helpers.it("derives the locale from the system, then English", function()
		local cases = {
			{ locale = "", host = "fr_FR@currency=EUR", expected = "fr" },
			{ locale = false, host = "pt-BR", expected = "pt" },
			{ locale = false, host = "F", expected = "en" },
			{ locale = false, host = false, expected = "en" },
		}
		for _, case in ipairs(cases) do
			with_menu(function(menu, world, ctx)
				world.locale = case.locale or nil
				world.host_locale = case.host or nil
				world.locales_dir = nil
				open_bundle(menu, world, ctx)
				helpers.assert_eq(world.tasks[1].arguments[3], "ERGOPTI_LOCALE=" .. case.expected)
				helpers.assert_eq(world.tasks[1].arguments[5], "ERGOPTI_LOCALES_DIR=")
			end)
		end
	end)

	helpers.it("survives a missing locale getter and host API", function()
		with_menu(function(menu, world, ctx)
			package.loaded["core.i18n.engine.i18n"].get_locale = nil
			_G.hs.host = nil
			open_bundle(menu, world, ctx)
			helpers.assert_eq(world.tasks[1].arguments[3], "ERGOPTI_LOCALE=en")
		end)
		with_menu(function(menu, world, ctx)
			world.locale = nil
			_G.hs.host = {}
			open_bundle(menu, world, ctx)
			helpers.assert_eq(world.tasks[1].arguments[3], "ERGOPTI_LOCALE=en")
		end)
	end)

	helpers.it("routes App Cloner through the Python offer with its extra environment", function()
		with_menu(function(menu, world, ctx)
			helpers.assert_eq(open_bundle(menu, world, ctx, "App Cloner"), "offered")
			helpers.assert_eq(world.tasks, {})
			helpers.assert_eq(world.offers[1][1], "pyobjc-owner")
			helpers.assert_eq(world.offers[1][2]({ "A=1", "B=2" }), true)
			helpers.assert_eq(world.tasks[1].arguments, { "-n", "--env", "ERGOPTI_LOCALE=de", "--env",
				"ERGOPTI_LOCALES_DIR=/shared/locales", "--env", "A=1", "--env", "B=2", APPS .. "/a.app" })
		end)
	end)
end

local function launch_outcome_cases()
	helpers.it("unpins a finished task and brings a successful one to the front", function()
		with_menu(function(menu, world, ctx)
			open_bundle(menu, world, ctx)
			local task = world.tasks[1]
			local fronted = {}
			menu._bring_to_front = function(path) fronted[#fronted + 1] = path end
			task.done(0, "", "")
			helpers.assert_eq(menu._active_tasks[task], nil)
			helpers.assert_eq(fronted, { APPS .. "/a.app" })
			task.done(2, "", "no such app")
			helpers.assert_eq(#fronted, 1)
			helpers.assert_eq(messages(world, "error"), { "open 'Tool' exited 2: no such app." })
		end)
	end)

	helpers.it("answers false when no task can be created", function()
		with_menu(function(menu, world, ctx)
			world.no_task = true
			helpers.assert_eq(open_bundle(menu, world, ctx), false)
			helpers.assert_eq(world.started, nil)
		end)
	end)

	helpers.it("rolls back a task that does not start", function()
		local cases = {
			{ running = false, pinned = false, terminated = 0 },
			{ running = true, pinned = true, terminated = 1 },
			{ running = "raise", pinned = true, terminated = 1 },
			{ running = nil, pinned = true, terminated = 1 },
		}
		for _, case in ipairs(cases) do
			with_menu(function(menu, world, ctx)
				world.start_result = false
				world.is_running = case.running
				helpers.assert_eq(open_bundle(menu, world, ctx), false)
				local task = world.tasks[1]
				helpers.assert_eq(menu._active_tasks[task] ~= nil, case.pinned)
				helpers.assert_eq(#world.terminated, case.terminated)
				if case.terminated == 1 then
					helpers.assert_eq(world.terminated[1], { task, "Bundled app launch rollback" })
				end
			end)
		end
	end)

	helpers.it("does not terminate a task whose completion already unpinned it", function()
		with_menu(function(menu, world, ctx)
			world.start_result = false
			package.loaded["core.process.adapters.task_lifecycle"].start = function(task)
				menu._active_tasks[task] = nil
				return false
			end
			world.is_running = true
			-- The module captured the adapter table, so the replaced start is the one it calls.
			helpers.assert_eq(open_bundle(menu, world, ctx), false)
			helpers.assert_eq(world.terminated, {})
		end)
	end)
end

helpers.describe("applications launch", function()
	launch_request_cases()
	launch_outcome_cases()
end)





-- =================================
-- =================================
-- ======= 2/ Bring To Front =======
-- =================================
-- =================================

--- A running-application double.
local function app(path, pid, activates)
	local double = { activations = {} }
	function double:path() if path == "raise" then error("gone") end return path end
	function double:pid() return pid end
	function double:activate(all)
		self.activations[#self.activations + 1] = all
		if activates == "raise" then error("refused") end
		return activates
	end
	return double
end

helpers.describe("applications bring to front", function()
	helpers.it("keeps the documented retry budget", function()
		with_menu(function(menu)
			helpers.assert_eq(menu.FRONT_ATTEMPTS, 20)
			helpers.assert_eq(menu.FRONT_INTERVAL_SECONDS, 0.1)
		end)
	end)

	helpers.it("activates the newest running copy of that bundle", function()
		with_menu(function(menu, world)
			local old, new, older = app("/A/x.app", 5, true), app("/A/x.app//", 9, true), app("/A/x.app", 3, true)
			world.running = { app("/A/other.app", 50, true), app("raise", 60, true), app(nil, 70, true), old, new, older }
			menu._bring_to_front("/A/x.app///")
			helpers.assert_eq(new.activations, { true })
			helpers.assert_eq(old.activations, {})
			helpers.assert_eq(older.activations, {})
			helpers.assert_eq(world.after, {})
			helpers.assert_eq(messages(world, "debug"), { "'/A/x.app' brought to the front after 1 attempt(s)." })
		end)
	end)

	helpers.it("retries through the scheduler until the app registers", function()
		with_menu(function(menu, world)
			world.running = nil
			menu._bring_to_front("/A/x.app")
			helpers.assert_eq(world.after[1][1], 0.1)
			local refused = app("/A/x.app", 1, false)
			world.running = { refused }
			world.after[1][2]()
			helpers.assert_eq(#world.after, 2)
			world.running = { app("/A/x.app", 1, "raise") }
			world.after[2][2]()
			world.running = { app("/A/x.app", 1, true) }
			world.after[3][2]()
			helpers.assert_eq(#world.after, 3)
			helpers.assert_eq(messages(world, "debug"), { "'/A/x.app' brought to the front after 4 attempt(s)." })
			helpers.assert_eq(messages(world, "warn"), {})
		end)
	end)

	helpers.it("gives up after the last attempt with a warning", function()
		with_menu(function(menu, world)
			local delays, attempts = {}, 0
			local queue
			menu._bring_to_front("/A/x.app", {
				running = function() attempts = attempts + 1; return {} end,
				after = function(seconds, fn) delays[#delays + 1] = seconds; queue = fn end,
			})
			while queue do
				local fn = queue
				queue = nil
				fn()
			end
			helpers.assert_eq(attempts, 20)
			helpers.assert_eq(#delays, 19)
			helpers.assert_eq(messages(world, "warn"), { "'/A/x.app' was opened but could not be brought to the front." })
		end)
	end)
end)
