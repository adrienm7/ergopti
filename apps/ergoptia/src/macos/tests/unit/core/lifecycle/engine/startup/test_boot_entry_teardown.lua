--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_teardown.lua

--- ==============================================================================
--- MODULE: Root Teardown Tests
--- DESCRIPTION:
--- The teardown the entry point hands the termination coordinator: the order the
--- local owners are released in, what an owner that cannot stop does to the pass,
--- and that a retry only repeats what failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local STORAGE = "core.fs.adapters.storage"
local GUARD = "core.lifecycle.engine.launcher_guard"
local CRUMB = "diagnostics.adapters.reload_breadcrumb"

local STEPS = {
	STORAGE .. ".set", GUARD .. ".stop", "keyboard.engine.teardown_local",
	"hotstrings.engine.expander.stop", "gestures.engine.stop", "shortcuts.engine.stop",
	"gestures.engine.restore_all_overrides", "metrics.engine.shutdown",
	"core.network.engine.vscode_bridge.stop_server", "ai.ui.menu.terminate_helper_processes",
	"ai.ui.menu.terminate_orphan_mlx_server", "watcher.stop", "diagnostics.ui.report_shortcut.stop",
	"clipboard.engine.history_owner.stop",
	"core.lifecycle.engine.driver_control.stop", "diagnostics.engine.field_run.field_run.stop",
	"menu.ui.stop_watchers",
}

local function answer_true() return true end

--- The owners a session loads later, and the field run the boot started.
local function loaded_owners(overrides)
	local preload = {
		["metrics.engine"] = { shutdown = answer_true },
		["clipboard.engine.history_owner"] = { stop = answer_true },
		["core.network.engine.vscode_bridge"] = { stop_server = answer_true },
		["ai.ui.menu"] = {
			stop_mlx_server = function(done) done(true); return true end,
			retire_owned_ollama = function(done) done(true); return true end,
			terminate_helper_processes = answer_true,
			terminate_orphan_mlx_server = answer_true,
		},
	}
	for name, fields in pairs(overrides or {}) do preload[name] = fields end
	return preload
end

--- A booted driver whose teardown the test runs as the coordinator does.
local function booted(options)
	options = options or {}
	options.env = options.env or { ERGOPTI_FIELD_RUN_ROOT = "/clone" }
	options.preload = options.preload == nil and loaded_owners() or options.preload
	local world = World.booted(options)
	world.env.script_watchers = { { stop = function()
		world:record("watcher.stop")
		return true
	end } }
	world.journal = {}
	world.ready = {}
	return world
end

--- Runs a controlled teardown as the coordinator does: again each time an owner
--- it awaited has answered.
local function teardown(world, kind)
	for _ = 1, 8 do
		local accepted, state = world.coordinator.teardown(kind, function(settled, detail)
			world.ready[#world.ready + 1] = { settled = settled, detail = detail }
			return true
		end)
		if state ~= "pending" then return accepted end
	end
	error("the teardown never left its pending state")
end

helpers.describe("root teardown order", function()
	helpers.it("releases every owner in order when the user quits", function()
		local world = booted()
		helpers.assert_eq(teardown(world, "exit"), true)
		helpers.assert_eq(table.concat(world:order(STEPS), "\n"), table.concat(STEPS, "\n"))
		local ready = world:calls(STORAGE .. ".set")[1]
		helpers.assert_eq(ready[1], "boot_ready")
		helpers.assert_eq(ready[2], false, "the driver is no longer ready")
		helpers.assert_eq(world:calls("hotstrings.engine.expander.stop")[1][1], true)
		local run = world:calls("diagnostics.engine.field_run.field_run.stop")[1][1]
		helpers.assert_eq(run.kind, "reload")
		helpers.assert_eq(run.reason, "probe")
		helpers.assert_true(world:logged("info", "teardown started (exit)") ~= nil)
		helpers.assert_true(world:logged("info", "local owners stopped") ~= nil)
	end)

	helpers.it("keeps the orphan MLX server on a reload and names each step in the breadcrumb", function()
		local world = booted()
		helpers.assert_eq(teardown(world, "reload"), true)
		helpers.assert_eq(world:called("ai.ui.menu.terminate_orphan_mlx_server"), false)
		local named = {}
		for _, args in ipairs(world:calls(CRUMB .. ".record")) do
			helpers.assert_eq(args[1], "reload")
			named[#named + 1] = args[2]
		end
		helpers.assert_eq(table.concat(named, " "), "step_boot-ready-setting step_launcher-guard "
			.. "step_karabiner-local step_keymap step_gestures step_shortcuts step_gesture-overrides "
			.. "step_keystats step_vscode-bridge step_llm-helper-processes step_script-watcher-1 "
			.. "step_report-shortcut step_clipboard-history step_driver-control step_field-run step_menu-watchers "
			.. "step_logger-drain-announcement")
	end)

	helpers.it("has nothing to stop for the owners the session never loaded", function()
		local world = booted({ preload = {}, env = {} })
		helpers.assert_eq(teardown(world, "exit"), true)
		helpers.assert_eq(world:logged("error", ""), nil)
	end)

	helpers.it("announces the start of the teardown once across retries", function()
		local world = booted()
		teardown(world, "reload")
		teardown(world, "reload")
		local started = 0
		for _, line in ipairs(world.logs) do
			if line.text:find("teardown started", 1, true) then started = started + 1 end
		end
		helpers.assert_eq(started, 1)
	end)
end)

--- Owners that cannot stop: the module fields that make each step fail.
local FAILURES = {
	{ step = "boot-ready-setting", modules = { [STORAGE] = { get = function() return nil end,
		set = function(_, value) return value == true end } } },
	{ step = "launcher-guard", modules = { [GUARD] = { stop = function() return false end } } },
	{ step = "launcher-guard", modules = { [GUARD] = { stop = World.ABSENT } },
		detail = "LauncherGuard.stop is unavailable" },
	{ step = "karabiner-local", modules = { ["keyboard.engine"] = { teardown_local = World.ABSENT } },
		detail = "platform.remap.teardown_local is unavailable" },
	{ step = "keymap", modules = { ["hotstrings.engine.expander"] = { stop = World.ABSENT } },
		detail = "keymap.stop is unavailable" },
	{ step = "gestures", modules = { ["gestures.engine"] = { stop = World.ABSENT } },
		detail = "gestures.stop is unavailable" },
	{ step = "shortcuts", modules = { ["shortcuts.engine"] = { stop = World.ABSENT } },
		detail = "shortcuts.stop is unavailable" },
	{ step = "gesture-overrides", modules = { ["gestures.engine"] = { restore_all_overrides = World.ABSENT } },
		detail = "gestures.restore_all_overrides is unavailable" },
	{ step = "keystats", owner = "metrics.engine", fields = {},
		detail = "modules.keystats.shutdown is unavailable" },
	{ step = "vscode-bridge", owner = "core.network.engine.vscode_bridge", fields = {},
		detail = "infra.vscode_bridge.stop_server is unavailable" },
	{ step = "llm-helper-processes", owner = "ai.ui.menu", keep = true,
		fields = { terminate_helper_processes = World.ABSENT }, detail = "terminate_helper_processes is unavailable" },
	{ step = "orphan-mlx-server", owner = "ai.ui.menu", keep = true,
		fields = { terminate_orphan_mlx_server = World.ABSENT },
		detail = "terminate_orphan_mlx_server is unavailable" },
	{ step = "menu-watchers", modules = { ["menu.ui"] = { start = function() return "menubar" end,
		stop_watchers = World.ABSENT } }, detail = "ui.menu.stop_watchers is unavailable" },
	{ step = "report-shortcut", modules = { ["diagnostics.ui.report_shortcut"] = {
		stop = function() return false end } } },
	{ step = "clipboard-history", owner = "clipboard.engine.history_owner",
		fields = { stop = function() return false end } },
	{ step = "driver-control", modules = { ["core.lifecycle.engine.driver_control"] = {
		stop = function() return false end } } },
	{ step = "field-run", modules = { ["diagnostics.engine.field_run.field_run"] = {
		stop = function() return false end } } },
}

helpers.describe("root teardown: owners that cannot stop", function()
	for index, case in ipairs(FAILURES) do
		helpers.it(string.format("reports the %s step, goes on with the others (%d)", case.step, index), function()
			local preload = loaded_owners()
			if case.owner then
				local fields = case.keep and preload[case.owner] or {}
				for key, value in pairs(case.fields) do fields[key] = value ~= World.ABSENT and value or nil end
				preload[case.owner] = fields
			end
			local world = booted({ modules = case.modules, preload = preload })
			helpers.assert_eq(teardown(world, "exit"), false)
			helpers.assert_true(world:logged("error", "step '" .. case.step .. "' failed") ~= nil)
			if case.detail then helpers.assert_true(world:logged("error", case.detail) ~= nil, case.detail) end
			helpers.assert_true(world:logged("error", "remains incomplete and retryable") ~= nil)
			local named = false
			for _, args in ipairs(world:calls(CRUMB .. ".record")) do
				named = named or args[2] == "failed_step_" .. case.step
			end
			helpers.assert_true(named, "the breadcrumb names the failed step")
			if case.step ~= "field-run" then
				helpers.assert_true(world:called("diagnostics.engine.field_run.field_run.stop"),
					"a sibling still stops")
			end
		end)
	end

	helpers.it("retries only the step that failed", function()
		local fails = true
		local world = booted({ modules = { ["gestures.engine"] = {
			stop = function() return not fails end,
		} } })
		helpers.assert_eq(teardown(world, "reload"), false)
		fails = false
		world.journal = {}
		helpers.assert_eq(teardown(world, "reload"), true)
		helpers.assert_eq(world:called("gestures.engine.stop"), true)
		helpers.assert_eq(world:called("shortcuts.engine.stop"), false)
		helpers.assert_eq(world:called("hotstrings.engine.expander.stop"), false)
	end)

	helpers.it("survives a breadcrumb that cannot be written", function()
		local world = booted({ modules = { [CRUMB] = { record = function() error("disk full") end } } })
		helpers.assert_eq(teardown(world, "reload"), true)
	end)
end)

helpers.describe("root teardown: the final drain", function()
	helpers.it("cancels the timers, then closes the log socket", function()
		local world = booted()
		helpers.assert_eq(world.coordinator.finalize_teardown(), true)
		helpers.assert_true(world:position("core.events.timer_scheduler.cancelAll")
			< world:position("core.logger.engine.logger.stop_async_sink"))
	end)

	helpers.it("keeps the log socket when a timer refuses to stop", function()
		local world = booted({ modules = { ["core.events.timer_scheduler"] = {
			cancelAll = function() return false end } } })
		helpers.assert_eq(world.coordinator.finalize_teardown(), false)
		helpers.assert_eq(world:called("core.logger.engine.logger.stop_async_sink"), false)
	end)

	helpers.it("fails when the log socket does not close", function()
		local world = booted({ modules = { ["core.logger.engine.logger"] = {
			stop_async_sink = function() return false end } } })
		helpers.assert_eq(world.coordinator.finalize_teardown(), false)
	end)
end)
