--- tests/meta/shutdown/test_menu_quit_karabiner_ownership.lua

--- ==============================================================================
--- MODULE: Menubar Quit Uses the Exact-Fence Coordinator
--- DESCRIPTION:
--- Menubar Quit must delegate a stable reason to the root lifecycle transaction.
--- It may not call os.exit, tear down consumers, or acquire stock/personal
--- Karabiner process authority itself.
--- ==============================================================================

local helpers = require("tests.helpers")

local function quit_action_body()
	local source, err = helpers.read_driver_unit("local function safe_require")
	helpers.assert_true(source ~= nil, "menu.ui.init source must be unique: " .. tostring(err))
	local start_at = source:find("quit%s*=%s*function%(%)")
	local end_at = source:find("open_logs%s*=", start_at or 1)
	helpers.assert_true(start_at ~= nil and end_at ~= nil, "quit action must be locatable")
	-- The row asks its question, then hands over to the quit itself, right above
	-- the action table.
	local quit_at = source:find("local function quit_from_menu()", 1, true)
	local quit_end = source:find("local actions = {", quit_at or 1, true)
	helpers.assert_true(quit_at ~= nil and quit_end ~= nil, "the menu's own quit must be locatable")
	return source:sub(quit_at, quit_end - 1) .. source:sub(start_at, end_at - 1)
end

--- Loads the real ui.menu.init action table over narrow pure doubles.
--- @return function quit_action
--- @return table exit_calls
--- @return table stock_calls
local function load_menu_quit_action()
	-- Reset the shared hs double before installing module doubles captured by
	-- ui.menu.init at require time.
	helpers.load_with_stubs("core.logger.engine.logger")
	local exit_calls = {}
	local exit_mode = { value = "true" }
	local stock_calls = { execute = 0, launch = 0, notifications = {}, timers = {}, clock = 0 }
	local real_scheduler = require("core.events.timer_scheduler")
	package.loaded["core.events.timer_scheduler"] = setmetatable({
		after = function(_, callback)
			stock_calls.timers[#stock_calls.timers + 1] = callback
			return {}, true
		end,
	}, { __index = real_scheduler })
	_G.hs.timer.absoluteTime = function() return stock_calls.clock * 1e9 end
	_G.hs.execute = function()
		stock_calls.execute = stock_calls.execute + 1
		return "", true
	end
	_G.hs.application.launchOrFocus = function()
		stock_calls.launch = stock_calls.launch + 1
		return true
	end

	package.loaded["core.ui.engine.notifications"] = {
		notify = function(message)
			stock_calls.notifications[#stock_calls.notifications + 1] = message
		end,
	}
	-- Menu startup loads optional user code; the quit contract must never acquire
	-- a real personal configuration file or its persistent cooperative lock.
	package.loaded["shortcuts.engine.personal_shortcuts"] = { load = function() return true end }
	package.loaded["menu.ui.transactions.global_actions_transaction"] = {
		create = function(deps)
			return {
				is_exclusive_blocked = function() return stock_calls.writer_blocked == true end,
				run_exclusive = function(_, callback)
					if deps.terminal_pending() then return false end
					local ok, result = xpcall(callback, debug.traceback)
					return ok and result == true
				end,
			}
		end,
	}
	package.loaded["hotstrings.ui.hotstring_editor"] = {}
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.text.engine.utils"] = {
		shell_quote = function(value) return tostring(value) end,
		escape_gsub_replacement = function(value) return tostring(value) end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["menu.engine.ui_restore"] = {}
	package.loaded["settings.engine.preferences.preferences"] = {
		build_initial_state = function()
			return {
				hotstrings = {},
				trigger_char = "★",
				script_control_enabled = false,
				script_control_shortcuts = {},
			}
		end,
		load = function() return {}, "present" end,
		merge_saved_data = function() end,
		get_group_name = function() return "group" end,
		save = function() return true end,
	}
	package.loaded["menu.ui.builder.builder"] = { generate = function() return {} end }
	package.loaded["hotstrings.ui.menu.counter"] = { invalidate_cache = function() end }
	package.loaded["settings.ui.menu.paths"] = {
		is_initialized = function() return true end,
		get = function() return "/virtual/config.toml" end,
		get_config_dir = function() return "/virtual" end,
	}
	package.loaded["settings.engine.factory_reset_journal"] = {
		path_for = function(config_path)
			if type(config_path) ~= "string" or config_path == "" then return nil end
			return config_path .. ".ergopti-reset-journal-v1.json"
		end,
		create = function(journal_path)
			if type(journal_path) ~= "string" or journal_path == "" then
				return nil, "journal path must be a non-empty string"
			end
			return {
				prepare = function() return true end,
				mark_commit = function() return true end,
				mark_prepared = function() return true end,
				clear = function() return true end,
			}
		end,
	}
	package.loaded["menu.ui.builder.state"] = {
		sync_state_to_modules = function() return true end,
	}
	package.loaded["menu.ui.builder.watchers"] = {
		start_config_watcher = function() return {} end,
		start_theme_watcher = function() return {} end,
	}
	package.loaded["updater.engine"] = {
		get_check_interval = function() return 3600 end,
		start_background_checks = function() end,
	}
	package.loaded["tray.adapters.menu"] = {
		adopt = function() end,
		setMenu = function() return true end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = {
		publication_pending = function() return stock_calls.publication_blocked == true end,
		terminal_admission_blocked = function() return stock_calls.publication_blocked == true end,
	}
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		is_pending = function() return exit_mode.kind ~= nil end,
		pending_kind = function() return exit_mode.kind end,
		request_user_exit = function(reason)
			exit_calls[#exit_calls + 1] = { reason = reason }
			if exit_mode.value == "throw" then error("coordinated exit fault") end
			if exit_mode.value == "nil" then return nil end
			if exit_mode.value == "false" then return false end
			return true
		end,
	}

	for _, module_name in ipairs({
		"gestures.ui.menu.gestures", "shortcuts.ui.menu.shortcuts", "layouts.ui.menu.keyboard_layout",
		"hotstrings.ui.menu.hotstrings", "ai.ui.menu", "metrics.ui.menu.metrics",
		"tap_hold.ui.menu_tap_holds", "apps.ui.menu.apps", "updater.ui.menu_about",
		"ai.engine", "metrics.engine", "hotstrings.engine.dynamic", "gestures.engine",
	}) do
		package.loaded[module_name] = {}
	end
	local captured_actions = nil
	package.loaded["shortcuts.engine"] = {
		is_paused = function() return false end,
		set_extras = function(actions) captured_actions = actions end,
	}

	package.loaded["menu.ui.init"] = nil
	local menu = require("menu.ui.init")
	local program_admission
	local gestures = { configure_program_admission = function(callback)
		helpers.assert_type(callback, "function")
		program_admission = callback
		return true
	end }
	local started, start_err = pcall(menu.start, ".", {}, gestures, nil, nil, {}, nil, {})
	helpers.assert_true(started, "menu.ui.init must start over the quit harness: " .. tostring(start_err))
	helpers.assert_type(program_admission, "function", "quit startup retains its required program admission callback")
	helpers.assert_true(type(captured_actions) == "table" and type(captured_actions.quit) == "function",
		"the real menu start must publish its quit action")
	return captured_actions.quit, exit_calls, stock_calls, exit_mode
end

helpers.describe("menu Quit uses exact lease revocation", function()
	helpers.it("does not write personal configuration while constructing the quit fixture", function()
		local original_open = io.open
		local write_attempts = {}
		io.open = function(path, mode, ...)
			if type(mode) == "string" and mode:find("[wa+]") then
				write_attempts[#write_attempts + 1] = tostring(path)
				return nil, "quit fixture must not write persistent files", 13
			end
			return original_open(path, mode, ...)
		end
		local ok, err = xpcall(function()
			local quit, exits = load_menu_quit_action()
			helpers.assert_true(quit())
			helpers.assert_eq(#exits, 1, "the real quit action must remain executable")
		end, debug.traceback)
		io.open = original_open
		if not ok then error(err, 0) end
		helpers.assert_eq(write_attempts, {},
			"the quit harness must isolate personal-shortcuts initialization from the real filesystem")
	end)

	helpers.it("requests one coordinated menu_quit exit", function()
		local body = quit_action_body()
		helpers.assert_true(body:find('TerminationCoordinator.request_user_exit("menu_quit")', 1, true) ~= nil,
			"menu Quit must arm the bounded user-exit watchdog (hs-quit-never-blocks)")
		helpers.assert_true(body:find("os.exit", 1, true) == nil,
			"only the root coordinator may exit after STOPPED")
		helpers.assert_true(body:find("karabiner.shutdown", 1, true) == nil,
			"the menu must not duplicate the lease transaction")
	end)

	helpers.it("contains no direct Karabiner reset or stock-process authority", function()
		local body = quit_action_body()
		for _, retired in ipairs({
			"run_total_reset", "is_hs_owned_bridge", "KILL_CMD",
			"karabiner.kill", "pgrep", "pkill", "launchctl",
		}) do
			helpers.assert_true(body:find(retired, 1, true) == nil,
				"menu Quit must not regain stock-process authority: " .. retired)
		end
	end)

	helpers.it("refuses a second Quit while an exit already owns the process, with the one notice", function()
		local quit_action, exit_calls, stock_calls, exit_mode = load_menu_quit_action()
		exit_mode.kind = "exit"
		helpers.assert_eq(quit_action(), false)
		helpers.assert_eq(#exit_calls, 0, "no second exit request reaches the coordinator")
		helpers.assert_eq(stock_calls.notifications, { "notify.quit_refused" })
	end)

	helpers.it("lets Quit win over a reload in flight: it asks the coordinator at once (quit-wins-over-reload)", function()
		local quit_action, exit_calls, stock_calls, exit_mode = load_menu_quit_action()
		exit_mode.kind = "reload"
		helpers.assert_eq(quit_action(), true, "the reload is abandoned, not refused")
		helpers.assert_eq(#exit_calls, 1)
		helpers.assert_eq(exit_calls[1].reason, "menu_quit")
		helpers.assert_eq(stock_calls.notifications, {}, "no refusal notice")
	end)

	helpers.it("waits for a running write or publication, then exits once (quit-waits-for-writer)", function()
		for _, field in ipairs({ "writer_blocked", "publication_blocked" }) do
			local quit_action, exit_calls, stock_calls = load_menu_quit_action()
			stock_calls[field] = true
			stock_calls.timers = {} -- menu start armed its own timers; only Quit's poll counts
			helpers.assert_eq(quit_action(), true, field .. ": Quit is accepted as waiting")
			helpers.assert_eq(#exit_calls, 0, field .. ": the write is not cut")
			helpers.assert_eq(#stock_calls.timers, 1, field .. ": one poll is armed")
			stock_calls.clock = 1
			table.remove(stock_calls.timers, 1)()
			helpers.assert_eq(#exit_calls, 0, field .. ": still running")
			stock_calls[field] = false
			stock_calls.clock = 2
			table.remove(stock_calls.timers, 1)()
			helpers.assert_eq(#exit_calls, 1, field .. ": exits once the write settled")
			helpers.assert_eq(stock_calls.notifications, {})
		end
	end)

	helpers.it("gives up with the refusal notice when the write outlasts the quit deadline", function()
		local quit_action, exit_calls, stock_calls = load_menu_quit_action()
		stock_calls.writer_blocked = true
		stock_calls.timers = {}
		quit_action()
		stock_calls.clock = 1000
		table.remove(stock_calls.timers, 1)()
		helpers.assert_eq(#exit_calls, 0)
		helpers.assert_eq(stock_calls.notifications, { "notify.quit_refused" })
	end)

	helpers.it("fails closed when coordinated exit throws, returns nil, or explicitly refuses", function()
		local quit_action, exit_calls, stock_calls, exit_mode = load_menu_quit_action()
		local saved_exit = os.exit
		local direct_exits = 0
		local results = {}
		local stock_execute_before = stock_calls.execute
		local stock_launch_before = stock_calls.launch
		os.exit = function() direct_exits = direct_exits + 1 end

		for _, case in ipairs({
			{ label = "throw" },
			{ label = "nil" },
			{ label = "false" },
		}) do
			exit_mode.value = case.label
			local before = #exit_calls
			local ok, accepted = pcall(quit_action)
			local call = exit_calls[#exit_calls]
			results[#results + 1] = {
				label = case.label,
				ok = ok,
				accepted = accepted,
				before = before,
				after = #exit_calls,
				reason = call and call.reason,
				notified = stock_calls.notifications[#stock_calls.notifications],
			}
		end

		os.exit = saved_exit
		for _, result in ipairs(results) do
			helpers.assert_true(result.ok,
				result.label .. " coordinator failure must not escape the menu callback")
			helpers.assert_eq(result.after, result.before + 1,
				result.label .. " must attempt the coordinated exit exactly once")
			helpers.assert_eq(result.reason, "menu_quit")
			helpers.assert_eq(result.accepted, false,
				result.label .. " must not acknowledge an uncommitted exit")
			helpers.assert_eq(result.notified, "notify.quit_refused",
				result.label .. " refusal must be visible to the user (hs-quit-never-blocks)")
		end
		helpers.assert_eq(direct_exits, 0)
		helpers.assert_eq(stock_calls.execute, stock_execute_before,
			"quit fallbacks must perform no shell/process operation")
		helpers.assert_eq(stock_calls.launch, stock_launch_before,
			"quit fallbacks must never launch the stock Karabiner GUI")
	end)
end)
