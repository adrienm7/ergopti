--- tests/support/menu/menu_uninstall_handoff_mut_fixture.lua

--- ==============================================================================
--- MODULE: Uninstall Handoff Exact Commands (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu uninstall handoff mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

-- Loaded with the real path owner, before the cases replace it.
require("core.lifecycle.engine.installation")

local ROOT = "/opt/e/lib/ergopti/linux"

local SYSTEMCTL = "/bin-x/systemctl"

--- A /proc/self/stat line whose field 22 (the start time) is `started`.
--- @param pid string
--- @param started string
--- @return string
local function stat_line(pid, started)
	local fields = { "S" }
	for index = 2, 19 do fields[#fields + 1] = tostring(index * 11) end
	fields[#fields + 1] = started
	fields[#fields + 1] = "77"
	return pid .. " (ergopti (x) daemon) " .. table.concat(fields, " ")
end

--- Runs the body with the uninstall module over fake resolver, shell and log.
--- @param body function (Uninstall, world)
local function with_uninstall(body)
	local logger, lines = doubles.logger()
	local world = { lines = lines, has_setsid = true, default_run = {}, asked = {} }
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["core.process.adapters.shell_runner"] = {
			quote = function(value) return "'" .. value .. "'" end,
			run = function(command) world.default_run[#world.default_run + 1] = command; return true end,
		},
		["core.process.engine.system_commands"] = {
			path = function(name) return "/bin-x/" .. name end,
			has = function(name) return name == "setsid" and world.has_setsid end,
		},
		["core.ui._generated.window_titles"] = { compose = function(title) return "W:" .. title end },
		["core.fs._generated.app_dirs"] = { linux = { folder_name = "ergo" }, migration = { former_linux = { "old1", "old2" } } },
		["ai.engine.settings.api_token_store"] = { APPLICATION_ATTRIBUTES = { "application", "ergo-secret" } },
		["core.fs.engine.paths"] = { driver_root = function() return ROOT end },
	}, function() body(helpers.fresh_module("menu.ui.transactions.uninstall"), world) end)
end

--- Options with every port faked; world records the calls.
--- @param world table
--- @param changes table|nil Overrides; a value of false removes the port.
local function options(world, changes)
	world.commands, world.failed, world.quits = {}, {}, 0
	world.answers = { erase = false, show = true }
	local paths = {
		get_config_dir = function() return "/h/config" end,
		data = function() return "/h/data" end,
		get_logs_dir = function() return "/h/logs" end,
		state = function() return "/h/state" end,
		cache = function() return "/h/cache" end,
	}
	local opts = {
		root = ROOT, version_source = "build",
		title = "Remove", confirmation = "P={1};L={2};I={3};C={4}", failure = "Sorry", missing_program = "Need {1}",
		run = function(command)
			world.commands[#world.commands + 1] = command
			if command:find("show-environment", 1, true) then return world.answers.show end
			return true
		end,
		read = function(path) world.read_path = path; return stat_line("41", "5550") end,
		getenv = function(key) return world.env and world.env[key] end,
		confirm = function(title, text) world.confirmation = { title, text }; return true end,
		i18n = { get = function(key) return "<" .. key .. ">" end },
		paths = paths,
		ask = function(title, text, ok, cancel, default_cancel)
			world.question = { title, text, ok, cancel, default_cancel }
			return world.answers.erase
		end,
		fail = function(message) world.failed[#world.failed + 1] = message end,
		quit = function() world.quits = world.quits + 1 end,
	}
	for key, value in pairs(changes or {}) do
		if value == false then opts[key] = nil else opts[key] = value end
	end
	return opts
end

local BASE = "/bin/bash '" .. ROOT .. "/uninstall.sh' --prefix '/opt/e'"

local WORKER = BASE .. " --yes --wait-owner '41:5550' --gui 'W:Remove' 'Sorry' 'Need {1}'"

local ERASE = " --erase-names 'ergo:old1:old2' --erase-secrets 'application' 'ergo-secret'"

	.. " --erase-incomplete '<dialog.uninstall.erase_incomplete>' --erase-data '/h/config' --erase-data '/h/data'"

	.. " --erase-data '/h/logs' --erase-data '/h/state' --erase-data '/h/cache'"

local CHECK_ENV = SYSTEMCTL .. " --user show-environment >/dev/null 2>&1"

local LAUNCHER = "/bin-x/systemd-run --user --collect --quiet --service-type=exec --unit='ergopti-uninstall-41-5550'"

--- Path ports answering five folders in the module's order.
local function folders(config, data, logs, state, cache)
	return { get_config_dir = function() return config end, data = function() return data end,
		get_logs_dir = function() return logs end, state = function() return state end,
		cache = function() return cache end }
end

local M = {}
M.stat_line = stat_line
M.with_uninstall = with_uninstall
M.options = options
M.BASE = BASE
M.WORKER = WORKER
M.ERASE = ERASE
M.CHECK_ENV = CHECK_ENV
M.LAUNCHER = LAUNCHER
M.folders = folders

return M
