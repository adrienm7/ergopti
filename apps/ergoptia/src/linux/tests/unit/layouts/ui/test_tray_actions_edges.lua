--- tests/unit/layouts/ui/test_tray_actions_edges.lua

--- ==============================================================================
--- MODULE: Window-less Layout Actions, Edge Behaviour (Linux)
--- DESCRIPTION:
--- What layouts/ui/layout_manager/tray_actions.lua answers when a collaborator
--- refuses, raises or is missing: the dispatch result, the red row's own
--- predicate, the notices and the rebuilds, and the daemon collaborators it
--- resolves when no test supplies them.
--- ==============================================================================

local helpers = require("tests.helpers")

local ID = "ergopti"
local MODULE = "layouts.ui.layout_manager.tray_actions"

--- Appends the arguments of a call as one entry.
--- @param list table
--- @return function
local function into(list)
	return function(...) list[#list + 1] = { ... }; return true end
end

--- A recording world whose registry answers what its fields say.
--- @param settings table|nil World fields.
--- @return table actions
--- @return table world
--- @return table deps
local function open(settings)
	local world = { sent = {}, reported = {}, applied = {}, errors = {}, rebuilds = 0, dispatch = true,
		answers = {}, installed = {}, recorded = true }
	for key, value in pairs(settings or {}) do world[key] = value end
	local function operation(name)
		return function(_, done)
			local answer = world.answers[name] or { true }
			done((table.unpack or unpack)(answer, 1, 3))
			return world.dispatch
		end
	end
	local deps = {
		layout_id = ID,
		registry = {
			snapshot = function()
				if world.snapshot_raises then error("unreadable record") end
				if world.snapshot_missing then return nil end
				return { busy = world.busy, record_error = world.record_error, installed = world.installed,
					active = world.active, index = { layouts = { { id = ID, extension = world.extension } } } }
			end,
			install = operation("install"),
			select = operation("select"),
			uninstall = operation("uninstall"),
		},
		i18n = { get = function(key)
			if world.i18n_raises then error("no catalogue") end
			if world.texts and world.texts[key] ~= nil then return world.texts[key] end
			return "t:" .. key
		end },
		notifier = { send = function(...)
			if world.notifier_raises then error("no notification service") end
			return into(world.sent)(...)
		end },
		status = { report = function(problem)
			world.reported[#world.reported + 1] = problem
			return world.recorded
		end },
		ask = function() return world.answer end,
		choose = function() return world.choice end,
		daemon_state = world.daemon_state ~= false and {
			on_config_changed = function()
				world.rebuilds = world.rebuilds + 1
				if world.rebuild_raises then error("tray gone") end
			end,
			reload_layout_extensions = function() return true end,
		} or nil,
		emulation = { status = function() return {} end },
	}
	return helpers.load_module(MODULE), world, deps
end

--- Runs a body with the shim's error lines collected and the change module recorded.
--- @param world table
--- @param body function
local function observed(world, body)
	local Logger = require("core.logger.engine.shim")
	local real_error, name = Logger.error, "layouts.ui.layout_manager.change"
	local real_change = package.loaded[name]
	Logger.error = into(world.errors)
	package.loaded[name] = { apply = into(world.applied) }
	local ok, err = pcall(body)
	Logger.error, package.loaded[name] = real_error, real_change
	assert(ok, err)
end

helpers.describe("window-less layout state", function()
	helpers.it("reads busy before unreadable before installed", function()
		local cases = {
			{ { busy = true, record_error = "x", installed = { [ID] = {} } }, "busy" },
			{ { record_error = false, installed = { [ID] = {} } }, "unreadable" },
			{ { installed = { [ID] = {} } }, "installed" },
			{ { installed = { other = {} } }, "not_installed" },
			{ { installed = false }, "not_installed" },
		}
		for _, case in ipairs(cases) do
			local Actions, _, deps = open(case[1])
			local state, snapshot = Actions.state(deps)
			helpers.assert_eq(state, case[2])
			helpers.assert_type(snapshot, "table")
		end
	end)

	helpers.it("asks nothing while a step runs, and only says where to act", function()
		for _, settings in ipairs({ { busy = true }, { record_error = "torn" } }) do
			local Actions, world, deps = open(settings)
			deps.ask = function() error("no question while busy") end
			deps.choose = deps.ask
			helpers.assert_eq(Actions.offer_without_window(nil, deps), true)
			helpers.assert_eq(world.sent, { { "t:layouts.linux_manager_use_tray",
				{ title = "t:layouts.linux_ergopti_title", level = "warning", persistent = true } } })
		end
	end)

	helpers.it("treats a three-way cancel as an answer and keeps a raising notice to itself", function()
		local Actions, world, deps = open({ installed = { [ID] = {} }, choice = "cancel" })
		helpers.assert_eq(Actions.offer_without_window("layout_manager", deps), true)
		helpers.assert_eq(world.sent, {})
		Actions, world, deps = open({ notifier_raises = true })
		observed(world, function() helpers.assert_eq(Actions.offer_without_window({}, deps), true) end)
		helpers.assert_eq(#world.errors, 1)
	end)
end)

--- Runs one step and returns the world it left.
--- @param step string Function name of the module.
--- @param settings table World fields.
--- @return table world
--- @return boolean dispatched
local function run(step, settings)
	local Actions, world, deps = open(settings)
	local dispatched
	observed(world, function() dispatched = Actions[step](deps) end)
	return world, dispatched
end

helpers.describe("window-less layout steps", function()
	helpers.it("answers whether the registry accepted the step", function()
		for _, step in ipairs({ "activate", "install_and_activate", "uninstall" }) do
			local _, accepted = run(step)
			helpers.assert_eq(accepted, true, step)
			local _, refused = run(step, { dispatch = false })
			helpers.assert_eq(refused, false, step)
			local _, vague = run(step, { dispatch = "yes" })
			helpers.assert_eq(vague, false, step)
		end
	end)

	helpers.it("says each success once and rebuilds the tray", function()
		local cases = { { "activate", "layouts.linux_ergopti_activated" },
			{ "uninstall", "layouts.linux_ergopti_uninstalled" },
			{ "install_and_activate", "layouts.linux_ergopti_installed_active" } }
		for _, case in ipairs(cases) do
			local world = run(case[1])
			helpers.assert_eq(world.sent,
				{ { "t:" .. case[2], { title = "t:layouts.linux_ergopti_title", level = "success" } } }, case[1])
			helpers.assert_eq(world.rebuilds, 1, case[1])
			helpers.assert_eq(world.reported, {}, case[1])
		end
	end)

	helpers.it("reports each failure once, with no second notice when the row recorded it", function()
		local cases = { { "activate", "select" }, { "uninstall", "uninstall" }, { "install_and_activate", "install" } }
		for _, case in ipairs(cases) do
			local world = run(case[1], { answers = { [case[2]] = { false, "busy", "detail" } } })
			helpers.assert_eq(#world.reported, 1, case[1])
			helpers.assert_eq(world.sent, {}, case[1])
			helpers.assert_eq(world.rebuilds, 1, case[1])
		end
	end)

	helpers.it("still says a failure the tray already holds a row for", function()
		local world = run("activate", { recorded = false, answers = { select = { false } },
			texts = { ["layouts.linux_ergopti_activate_failed"] = "no: {1}" } })
		helpers.assert_eq(world.sent, { { "no: t:layout_manager.failure_other",
			{ title = "t:layouts.linux_ergopti_title", level = "error", persistent = true } } })
	end)

	helpers.it("keeps a raising notifier or tray from stopping the step", function()
		local world = run("uninstall", { notifier_raises = true, rebuild_raises = true })
		helpers.assert_eq(#world.errors, 2)
		helpers.assert_eq(#world.applied, 1, "the layout change still applies")
		local failed = run("activate", { notifier_raises = true, recorded = false, answers = { select = { false } } })
		helpers.assert_eq(failed.rebuilds, 1)
		helpers.assert_eq(#failed.errors, 2, "the failed step and the notice it could not post")
	end)

	helpers.it("shows the key when the catalogue raises or has no text", function()
		for _, settings in ipairs({ { i18n_raises = true }, { texts = { ["layouts.linux_ergopti_activated"] = false,
			["layouts.linux_ergopti_title"] = 7 } } }) do
			local world = run("activate", settings)
			helpers.assert_eq(world.sent[1], { "layouts.linux_ergopti_activated",
				{ title = "layouts.linux_ergopti_title", level = "success" } })
		end
	end)

	helpers.it("applies the change in place only after a step that changed the files", function()
		local world = run("install_and_activate", { extension = { id = ID } })
		helpers.assert_eq(#world.applied, 1)
		helpers.assert_eq({ world.applied[1][3], world.applied[1][4] }, { ID, true })
		helpers.assert_eq(run("uninstall").applied[1][4], false, "no extension to reload")
		helpers.assert_eq(run("uninstall", { answers = { uninstall = { false } } }).applied, {})
		helpers.assert_eq(run("install_and_activate", { answers = { install = { false } } }).applied, {})
	end)

	helpers.it("does without a daemon state, saying only that the change was not applied", function()
		local world = run("uninstall", { daemon_state = false })
		helpers.assert_eq(world.applied, {})
		helpers.assert_eq(#world.errors, 1)
		helpers.assert_eq(#world.sent, 1)
	end)
end)

helpers.describe("window-less failure rows", function()
	helpers.it("stay while the failed goal is unmet and leave once it holds", function()
		local cases = {
			{ step = "install_and_activate", op = "install", met = { installed = { [ID] = {} } },
				unmet = { installed = {} } },
			{ step = "activate", op = "select", met = { active = ID }, unmet = { active = "us" } },
			{ step = "uninstall", op = "uninstall", met = { installed = {} }, unmet = { installed = { [ID] = {} } } },
		}
		for _, case in ipairs(cases) do
			local world = run(case.step, { answers = { [case.op] = { false } } })
			local active = world.reported[1].active
			for key, value in pairs(case.unmet) do world[key] = value end
			helpers.assert_eq(active(), true, case.step .. " unmet")
			for key, value in pairs(case.met) do world[key] = value end
			helpers.assert_eq(active(), false, case.step .. " met")
			world.snapshot_raises = true
			helpers.assert_eq(active(), true, case.step .. " unreadable keeps the problem")
			world.snapshot_raises, world.snapshot_missing = false, true
			helpers.assert_eq(active(), true, case.step .. " missing keeps the problem")
		end
	end)
end)

--- Counts the shim lines of each level a body emits.
--- @param body function
--- @return table counts Level to number of lines.
local function levels(body)
	local Logger = require("core.logger.engine.shim")
	local counts, saved = {}, {}
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		saved[level] = Logger[level]
		Logger[level] = function() counts[level] = (counts[level] or 0) + 1 end
	end
	local ok, err = pcall(body)
	for level, real in pairs(saved) do Logger[level] = real end
	assert(ok, err)
	return counts
end

helpers.describe("window-less layout log lines", function()
	helpers.it("opens and closes each step's lines", function()
		for _, step in ipairs({ "activate", "install_and_activate", "uninstall" }) do
			local Actions, world, deps = open({ recorded = false })
			local counts
			observed(world, function() counts = levels(function() Actions[step](deps) end) end)
			helpers.assert_eq(counts, { start = 1, success = 1 }, step)
		end
	end)

	helpers.it("warns about the missing window and notes only a declined offer", function()
		local cases = {
			{ settings = { answer = false }, counts = { warn = 1, info = 1 } },
			{ settings = { installed = { [ID] = {} }, choice = "cancel" }, counts = { warn = 1, info = 1 } },
			{ settings = { installed = { [ID] = {} }, choice = "other" }, counts = { warn = 1 } },
			{ settings = { busy = true }, counts = { warn = 1 } },
		}
		for index, case in ipairs(cases) do
			local Actions, _, deps = open(case.settings)
			local counts = levels(function() Actions.offer_without_window(7, deps) end)
			helpers.assert_eq(counts, case.counts, "case " .. index)
		end
	end)

	helpers.it("adds no error for a failure notice that was posted", function()
		local world = run("activate", { recorded = false, answers = { select = { false } } })
		helpers.assert_eq(#world.errors, 1)
	end)
end)

--- Resolves the daemon's collaborators over a stubbed defaults file.
--- @param raw string|nil File content.
--- @param step string|nil Function name of the module, activate when absent.
--- @return boolean ok
--- @return any result The error, or the ids the registry was asked to act on.
local function resolve_over(raw, step)
	local selected = {}
	local function act(id) selected[#selected + 1] = id; return true end
	local stubs = {
		["layouts.engine.registry.registry"] = { select = act, install = act, uninstall = act,
			snapshot = function() return { installed = { from_defaults = {} } } end },
		["core.fs.adapters.file_system"] = { read = function() return raw end },
		["core.ui.ui.webview_manager"] = { get_daemon_state = function() return {} end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["platform.system.notifier"] = {},
		["core.ui.engine.component_status"] = {},
		["menu.ui.builder.dialogs"] = {},
		["layouts.engine.registry.emulation"] = {},
	}
	local saved = {}
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	local Actions = helpers.load_module(MODULE)
	Actions._set_deps_for_test(nil)
	local ok, err = pcall(Actions[step or "activate"])
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	return ok, ok and selected or err, err
end

helpers.describe("window-less layout collaborators", function()
	helpers.it("acts on the layout the shared defaults name", function()
		local ok, selected = resolve_over('{"registry":{"ergopti_layout_id":"from_defaults"}}')
		helpers.assert_eq({ ok, selected }, { true, { "from_defaults" } })
	end)

	helpers.it("resolves them for every step and for the state", function()
		local raw = '{"registry":{"ergopti_layout_id":"from_defaults"}}'
		for _, step in ipairs({ "install_and_activate", "uninstall" }) do
			local ok, asked, dispatched = resolve_over(raw, step)
			helpers.assert_eq({ ok, asked, dispatched }, { true, { "from_defaults" }, true }, step)
		end
		local ok, asked, state = resolve_over(raw, "state")
		helpers.assert_eq({ ok, asked, state }, { true, {}, "installed" })
	end)

	helpers.it("refuses a defaults file that names no layout", function()
		for index, raw in ipairs({ "not json", "[1]", '{"registry":{}}', '{"registry":{"ergopti_layout_id":""}}',
			'{"registry":{"ergopti_layout_id":4}}', '{"registry":"x"}' }) do
			local ok, err = resolve_over(raw)
			helpers.assert_eq(ok, false, "case " .. index)
			helpers.assert_eq(err, "_shared/layouts/data/defaults.json declares no registry.ergopti_layout_id")
		end
	end)
end)

return true
