--- tests/unit/core/ui/editors/test_layout_manager_tray_actions.lua

--- ==============================================================================
--- MODULE: Layout Manager Without Its Window (Linux)
--- DESCRIPTION:
--- Field report (AppImage, lgi missing): « Gérer les dispositions clavier »
--- only raised « show(): native window acquisition refused for
--- 'layout_manager' ». The layout manager is core, so its essential actions
--- must not depend on its window (maintainer decision, 2026-11-25): with no
--- native window, opening it offers to install and activate Ergopti through the
--- layout registry and says each step's result (layout-actions-windowless). The
--- tray's Layout menu no longer carries these actions as rows: the layout
--- manager window installs every layout (maintainer decision, 2026-12-20), so
--- the window-less question reads the window's own button words
--- (layout_manager.btn_*) and the menu owner registers no layout_user_install
--- provider (layout-actions-no-tray-rows).
--- Driven through the real webview manager and bridge; the native window
--- creator, the registry, the notifier, the problem list and the question
--- dialog are doubles.
--- ==============================================================================

local helpers = require("tests.helpers")

local ERGOPTI = "ergopti"
local INDEX = { layouts = { { id = ERGOPTI, name = "Ergopti", extension = { id = ERGOPTI } } } }

--- A registry double whose operations answer as configured.
--- @param opts table { installed?, install?, select?, uninstall?, busy?, record_error? }
--- @return table registry, table calls
local function registry_double(opts)
	local calls = {}
	local installed = opts.installed and { [ERGOPTI] = { id = ERGOPTI, extension = { id = ERGOPTI } } } or {}
	local active = ""
	local registry = {
		snapshot = function()
			return { platform = "linux", index = INDEX, installed = installed, busy = opts.busy, active = active,
				record_error = opts.record_error }
		end,
		install = function(id, done)
			calls[#calls + 1] = "install " .. id
			local answer = opts.install or { true, { entry = { id = id } } }
			if answer[1] then installed[id] = { id = id, extension = { id = id } } end
			done((table.unpack or unpack)(answer))
			return answer[1]
		end,
		select = function(id, done)
			calls[#calls + 1] = "select " .. id
			local answer = opts.select or { true, { id = id } }
			if answer[1] then active = id end
			done((table.unpack or unpack)(answer))
			return answer[1]
		end,
		uninstall = function(id, done)
			calls[#calls + 1] = "uninstall " .. id
			local answer = opts.uninstall or { true, { id = id } }
			if answer[1] then installed[id] = nil end
			done((table.unpack or unpack)(answer))
			return answer[1]
		end,
	}
	return registry, calls
end

--- The tray actions with every collaborator a double.
--- @param opts table Registry options, plus answer (the yes/no dialog's), choice (the
--- three-way dialog's: ok, extra, cancel or nil) and notifier_fails.
--- @return table actions, table record
local function actions(opts)
	local registry, calls = registry_double(opts)
	local record = { calls = calls, notices = {}, problems = {}, questions = {}, reloads = 0, restarts = 0, rebuilds = 0 }
	local deps = {
		registry = registry,
		layout_id = ERGOPTI,
		i18n = { get = function(key) return "t:" .. key end },
		notifier = { send = function(message, options)
			record.notices[#record.notices + 1] = { message = message, options = options }
			return true
		end },
		status = { report = function(problem, status_deps)
			record.problems[#record.problems + 1] = problem
			if status_deps and status_deps.notifier then
				status_deps.notifier.send(problem.body, { title = problem.title, level = "error", persistent = true })
			end
			return true
		end },
		ask = function(title, text, ok_label, cancel_label)
			record.questions[#record.questions + 1] = { title = title, text = text, ok = ok_label, cancel = cancel_label }
			return opts.answer
		end,
		choose = function(title, text, ok_label, extra_label, cancel_label)
			record.questions[#record.questions + 1] = { title = title, text = text, ok = ok_label, extra = extra_label,
				cancel = cancel_label }
			return opts.choice
		end,
		daemon_state = {
			on_reload = function() record.restarts = record.restarts + 1; return true end,
			reload_layout_extensions = function() record.reloads = record.reloads + 1; return true end,
			on_config_changed = function() record.rebuilds = record.rebuilds + 1 end,
		},
		emulation = { status = function() return {} end, reload_if_started = function() return true end },
	}
	local Actions = helpers.load_module("layouts.ui.layout_manager.tray_actions")
	Actions._set_deps_for_test(deps)
	return Actions, record, deps
end

--- Opens the layout manager with no native window, as the tray row does.
--- @param body function Receives the webview manager and the error log lines.
local function without_window(body)
	local manager = require("core.ui.ui.webview_manager")
	local Logger = require("core.logger.engine.shim")
	local errors = {}
	local real_create, real_error = manager._create_gtk_window, Logger.error
	manager._create_gtk_window = function() return false, "GTK/WebKit unavailable" end
	manager._set_missing_component_probe_for_test(function() return require("core.ui.engine.gui_stack").LGI_COMPONENT end)
	Logger.error = function(_, fmt, ...)
		local ok, text = pcall(string.format, fmt, ...)
		errors[#errors + 1] = ok and text or tostring(fmt)
	end
	local ok, err = pcall(body, manager, errors)
	Logger.error = real_error
	manager._create_gtk_window = real_create
	manager._set_missing_component_probe_for_test(nil)
	require("layouts.ui.layout_manager.tray_actions")._set_deps_for_test(nil)
	if not ok then error(err, 0) end
end

--- The notices whose message is the translation of key.
--- @param record table
--- @param key string
--- @return table
local function notices_of(record, key)
	local found = {}
	for _, notice in ipairs(record.notices) do
		if notice.message:find("t:" .. key, 1, true) == 1 then found[#found + 1] = notice end
	end
	return found
end

helpers.describe("layout manager without its window (Linux)", function()
	helpers.it("offers to install and activate Ergopti when the window is refused (layout-actions-windowless)", function()
		without_window(function(manager, errors)
			local _, record = actions({ answer = true })
			helpers.assert_eq(manager.show("layout_manager"), false, "no window was opened")
			helpers.assert_eq(#record.questions, 1, "the user is asked once")
			helpers.assert_eq(record.questions[1].ok, "t:layout_manager.btn_install")
			helpers.assert_eq(record.questions[1].cancel, "t:common.cancel")
			helpers.assert_contains(record.questions[1].text, "t:layouts.linux_manager_offer_install")
			helpers.assert_eq(record.calls, { "install ergopti", "select ergopti" },
				"the registry installs, then activates the Ergopti layout")
			local done = notices_of(record, "layouts.linux_ergopti_installed_active")
			helpers.assert_eq(#done, 1, "the result is said in plain words")
			helpers.assert_eq(done[1].options.level, "success")
			helpers.assert_eq(record.reloads, 1, "its hotstring extension loads in place")
			helpers.assert_eq(record.restarts, 0, "the daemon is not restarted for a layout install")
			helpers.assert_eq(#record.problems, 0)
			for _, line in ipairs(errors) do
				helpers.assert_true(not line:find("native window acquisition refused", 1, true),
					"the raw refusal was logged as an error: " .. line)
			end
		end)
	end)

	helpers.it("reports a failed install with a red row and a persistent notice (layout-actions-windowless)", function()
		without_window(function(manager)
			local _, record = actions({ answer = true, install = { false, "download_failed", "HTTP 503" } })
			manager.show("layout_manager")
			helpers.assert_eq(record.calls, { "install ergopti" }, "nothing is activated after a failed install")
			helpers.assert_eq(#record.problems, 1, "a red tray row names the failure")
			local problem = record.problems[1]
			helpers.assert_eq(problem.code, "ergopti_layout_install_failed")
			helpers.assert_eq(problem.label, nil, "the tray names it by its menu.toml row")
			helpers.assert_eq(problem.body, "t:layouts.linux_ergopti_install_failed")
			helpers.assert_true(problem.active(), "the row stays while Ergopti is not installed")
			local failed = notices_of(record, "layouts.linux_ergopti_install_failed")
			helpers.assert_eq(#failed, 1)
			helpers.assert_eq(failed[1].options.persistent, true, "the failure notice stays up")
		end)
	end)

	helpers.it("fills the failure reason with the registry code's own explanation (layout-actions-windowless)", function()
		for code, key in pairs({ python_missing = "layouts.linux_needs_python",
			xorg_session = "layouts.linux_xorg_session", installer_failed = "layout_manager.failure_installer",
			no_source = "layout_manager.failure_other" }) do
			local Actions, record, deps = actions({ install = { false, code, "technical detail" } })
			deps.i18n = { get = function(wanted)
				if wanted == "layouts.linux_ergopti_install_failed" then return "failed: {1}" end
				return "t:" .. wanted
			end }
			Actions.install_and_activate(deps)
			helpers.assert_eq(record.problems[1].body, "failed: t:" .. key, code .. " reads as its explanation")
			helpers.assert_true(not record.problems[1].body:find("technical detail", 1, true),
				"the technical detail stays in the log")
			Actions._set_deps_for_test(nil)
		end
	end)

	helpers.it("explains every failure code the way the layout manager page does (layout-actions-windowless)", function()
		local Actions = helpers.load_module("layouts.ui.layout_manager.tray_actions")
		local fh = assert(io.open(helpers.driver_root() .. "/../_shared/ui/layout_manager/script.js", "rb"))
		local script = fh:read("*a")
		fh:close()
		local block = script:match("const FAILURE_KEYS = Object%.freeze%(%{(.-)%}%);")
		helpers.assert_true(block ~= nil, "the page declares its failure keys")
		local count = 0
		for code, key in block:gmatch("([%w_]+):%s*'([^']+)'") do
			count = count + 1
			helpers.assert_eq(Actions.FAILURE_KEYS[code], key, code .. " reads as on the page")
		end
		helpers.assert_true(count >= 5, "the page's codes were read: " .. count)
	end)

	helpers.it("says an install that could not be activated (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ select = { false, "session_unsupported", "sway" } })
		helpers.assert_true(Actions.install_and_activate(deps), "the install was dispatched")
		helpers.assert_eq(record.calls, { "install ergopti", "select ergopti" })
		helpers.assert_eq(#notices_of(record, "layouts.linux_ergopti_installed_active"), 0)
		helpers.assert_eq(record.problems[1].code, "ergopti_layout_activate_failed")
		helpers.assert_true(record.problems[1].active(), "the row stays while Ergopti is not the active layout")
		helpers.assert_eq(record.reloads, 1, "the installed extension still loads")
		helpers.assert_eq(record.restarts, 0)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("offers to activate an installed Ergopti with the window's Use button (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ installed = true, choice = "ok" })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(record.questions[1].ok, "t:layout_manager.btn_select")
		helpers.assert_eq(record.questions[1].cancel, "t:common.cancel")
		helpers.assert_eq(record.calls, { "select ergopti" }, "only the activation runs")
		helpers.assert_eq(#notices_of(record, "layouts.linux_ergopti_activated"), 1)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("offers Use, Uninstall and Cancel in one question for an installed Ergopti (layout-actions-windowless-uninstall)", function()
		local Actions, record, deps = actions({ installed = true, choice = "extra" })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(#record.questions, 1, "one question, never a second one chained after Cancel")
		helpers.assert_eq(record.questions[1].ok, "t:layout_manager.btn_select")
		helpers.assert_eq(record.questions[1].extra, "t:layout_manager.btn_uninstall")
		helpers.assert_eq(record.questions[1].cancel, "t:common.cancel")
		helpers.assert_eq(record.calls, { "uninstall ergopti" }, "only the removal runs")
		helpers.assert_eq(#notices_of(record, "layouts.linux_ergopti_uninstalled"), 1)
		helpers.assert_eq(record.reloads, 1, "its hotstring extension drops in place")
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("runs nothing when an installed Ergopti's question is cancelled (layout-actions-windowless-uninstall)", function()
		local Actions, record, deps = actions({ installed = true, choice = "cancel" })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(#record.calls, 0)
		helpers.assert_eq(#record.notices, 0)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("says where the actions are when the three-way question has nobody to ask (layout-actions-windowless-uninstall)", function()
		local Actions, record, deps = actions({ installed = true, choice = nil })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(#record.calls, 0, "nothing runs unasked")
		helpers.assert_eq(#notices_of(record, "layouts.linux_manager_use_tray"), 1)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("says where the actions are when no dialog can ask (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ answer = nil })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(#record.calls, 0, "nothing runs unasked")
		local notice = notices_of(record, "layouts.linux_manager_use_tray")[1]
		helpers.assert_true(notice ~= nil, "a notice says where the actions are")
		helpers.assert_eq(notice.options.persistent, true)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("runs nothing when the user declines (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ answer = false })
		helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
		helpers.assert_eq(#record.calls, 0)
		helpers.assert_eq(#record.notices, 0)
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("uninstalls Ergopti and reloads its extension (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ installed = true })
		helpers.assert_true(Actions.uninstall(deps))
		helpers.assert_eq(record.calls, { "uninstall ergopti" })
		helpers.assert_eq(#notices_of(record, "layouts.linux_ergopti_uninstalled"), 1)
		helpers.assert_eq(record.reloads, 1, "its hotstring extension drops in place")
		helpers.assert_eq(record.restarts, 0, "the daemon is not restarted for a layout removal")
		helpers.assert_true(record.rebuilds >= 1, "the tray shows the new state")
		Actions._set_deps_for_test(nil)
	end)

	helpers.it("names a failed uninstall in a red row while Ergopti stays installed (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ installed = true, uninstall = { false, "installer_failed", "exit 2" } })
		Actions.uninstall(deps)
		helpers.assert_eq(record.problems[1].code, "ergopti_layout_uninstall_failed")
		helpers.assert_eq(record.problems[1].body, "t:layouts.linux_ergopti_uninstall_failed")
		helpers.assert_true(record.problems[1].active())
		helpers.assert_eq(record.reloads, 0, "nothing changed, nothing reloads")
		helpers.assert_eq(record.restarts, 0)
		Actions._set_deps_for_test(nil)
	end)
end)

helpers.describe("layout manager window-less question words (Linux)", function()
	--- The English catalogue with its product names filled, as the dialog shows it.
	--- @return table
	local function english()
		local Json = require("core.text.engine.json")
		local fh = assert(io.open(helpers.driver_root() .. "/../_shared/core/i18n/data/locales/en.json", "rb"))
		local catalogue = Json.decode(fh:read("*a"))
		fh:close()
		return require("core.i18n.engine.product_names").fill_catalogue(catalogue)
	end

	helpers.it("asks with the layout manager's own button words, never a removed menu key (layout-actions-windowless)", function()
		local catalogue = english()
		for _, case in ipairs({
			{ opts = { answer = false }, ok = "layout_manager.btn_install" },
			{ opts = { installed = true, choice = "cancel" }, ok = "layout_manager.btn_select",
				extra = "layout_manager.btn_uninstall" },
		}) do
			local Actions, record, deps = actions(case.opts)
			local read = {}
			deps.i18n = { get = function(key)
				read[#read + 1] = key
				helpers.assert_true(type(catalogue[key]) == "string", "the fallback reads a missing key: " .. key)
				return catalogue[key]
			end }
			helpers.assert_true(Actions.offer_without_window({ app_name = "layout_manager" }, deps))
			helpers.assert_eq(record.questions[1].ok, catalogue[case.ok], "the button reads as in the window")
			helpers.assert_eq(record.questions[1].extra, case.extra and catalogue[case.extra] or nil,
				"the second action reads as in the window")
			helpers.assert_eq(record.questions[1].cancel, catalogue["common.cancel"])
			for _, key in ipairs(read) do
				helpers.assert_true(key:find("menu.layout.user_layout_", 1, true) == nil,
					"the fallback reads a removed tray row key: " .. key)
			end
			Actions._set_deps_for_test(nil)
		end
	end)

	helpers.it("names no menu row in the window-less texts, since the tray rows are gone (layout-actions-windowless)", function()
		local Actions, record, deps = actions({ installed = true, choice = "cancel" })
		local asked = {}
		deps.i18n = { get = function(key)
			asked[#asked + 1] = key
			return "t:" .. key
		end }
		Actions.offer_without_window({ app_name = "layout_manager" }, deps)
		helpers.assert_eq(record.questions[1].text, "t:layouts.linux_manager_offer_installed")
		for _, key in ipairs(asked) do
			helpers.assert_true(key ~= "menu.layout.title", "the texts point to no tray menu")
		end
		Actions._set_deps_for_test(nil)
	end)
end)

helpers.describe("layout manager tray rows removed (Linux)", function()
	helpers.it("registers no layout_user_install provider in the Layout menu (layout-actions-no-tray-rows)", function()
		local ManifestMenu = require("menu.engine.manifest_menu")
		local MenuLayouts = require("layouts.ui.menu.layouts")
		local real_build, original_safe = ManifestMenu.build, rawget(_G, "i18n_safe")
		local seen
		ManifestMenu.build = function(key, category, dynamic, builders, ctx, providers)
			if key == "layout_menu" then seen = providers end
			return real_build(key, category, dynamic, builders, ctx, providers)
		end
		rawset(_G, "i18n_safe", function(key) return key end)
		local ok, err = pcall(MenuLayouts.build, {})
		ManifestMenu.build = real_build
		rawset(_G, "i18n_safe", original_safe)
		if not ok then error(err, 0) end
		helpers.assert_type(seen, "table", "the Layout menu was built with its providers")
		helpers.assert_true(seen["active_layouts"] ~= nil, "the providers are the Layout menu's own")
		helpers.assert_nil(seen["layout_user_install"], "the removed tray rows came back as a provider")
		helpers.assert_nil(helpers.load_module("layouts.ui.layout_manager.tray_actions").rows,
			"the removed tray row builder came back")
	end)

	helpers.it("names the layout the window-less actions install in the shared defaults (layout-actions-windowless)", function()
		local Actions = helpers.load_module("layouts.ui.layout_manager.tray_actions")
		Actions._set_deps_for_test(nil)
		local Json = require("core.text.engine.json")
		local fh = assert(io.open(helpers.driver_root() .. "/../_shared/layouts/data/defaults.json", "rb"))
		local defaults = Json.decode(fh:read("*a"))
		fh:close()
		helpers.assert_eq(defaults.registry.ergopti_layout_id, ERGOPTI)
		local index_fh = assert(io.open(helpers.driver_root() .. "/../../../" .. require("core.text.engine.repo_paths").ids["layouts.registry"] .. "/index.json", "rb"))
		local index = Json.decode(index_fh:read("*a"))
		index_fh:close()
		local published = false
		for _, entry in ipairs(index.layouts) do
			if entry.id == ERGOPTI then
				for _, platform in ipairs(entry.platforms) do published = published or platform == "linux" end
			end
		end
		helpers.assert_true(published, "the registry publishes that layout for Linux")
	end)
end)

return true
