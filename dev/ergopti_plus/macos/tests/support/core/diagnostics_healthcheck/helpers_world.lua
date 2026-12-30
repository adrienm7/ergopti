--- tests/support/core/diagnostics_healthcheck/helpers_world.lua

--- ==============================================================================
--- MODULE: Healthcheck Collectors Fixture (macOS)
--- DESCRIPTION:
--- Every native source the real collectors read, controlled through one world
--- table, with the previous modules and globals restored after each case.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.ui.healthcheck.helpers"

local SCOPE = {
	MODULE, "core.logger.engine.logger", "settings.engine.paths", "diagnostics.engine.reports.crash_reporter",
	"diagnostics.adapters.boot_fatal", "platform.system.info", "diagnostics.engine.reports.snapshot", "updater.engine",
	"vendor.karabiner-elements.manifest", "core.fs.adapters.file_system", "keyboard.adapters.karabiner.ke_paths",
	"platform.input.key_state", "shortcuts.engine.script_control", "keyboard.adapters.karabiner.lease_controller",
	"core.logger.engine.key_event_health", "ai.engine", "menu.engine.manifest_reader", "core.text.engine.toml_codec",
	"core.network.adapters.info", "diagnostics.engine.healthcheck.unavailable", "onboarding.adapters.accessibility_permission",
	"platform.system.screen_capture", "keyboard.engine",
}

--- A native raise with a recognisable message.
--- @return nil
local function boom()
	error("native refusal", 0)
end

--- A screen double.
--- @param id number
--- @param mode table|nil
--- @return table
local function screen(id, mode)
	return { id = function() return id end, currentMode = function() return mode end }
end

--- A running application double.
--- @param kind number
--- @param name any
--- @return table
local function app(kind, name)
	return { kind = function() return kind end, name = function() return name end }
end

--- A fresh world with every native answer healthy.
--- @return table
local function new_world()
	local world = {
		warns = {}, env = {}, paths_ready = true, installed = true, keys = {}, pressed = {}, altgr = false,
		paused = false, lease_ready = true, lease_status = "running", exists = {}, screens = {},
		apps = {}, usb = {}, llm = true, commit = "abc1234", commit_source = "build",
		vm = { memSize = 8000, pagesFree = 3, pageSize = 4096 }, os_version = "15.1", runtime = "1.0.0",
	}
	return world
end

--- The Hammerspoon surface, the logger and the path sources.
--- @param world table
--- @param saved_getenv function
local function install_native(world, saved_getenv)
	hs = {
		configdir = "/bundle/config",
		host = {
			vmStat = function() return world.vm end,
			locale = { current = function() return "fr_FR" end },
		},
		screen = {
			mainScreen = function() return world.main end,
			allScreens = function() return world.screens end,
		},
		application = { runningApplications = function() return world.apps end },
		usb = { attachedDevices = function() return world.usb end },
		timer = { absoluteTime = function() return 2500000 end },
	}
	package.loaded["core.logger.engine.logger"] = {
		warn = function(log, message, ...)
			assert(log == "healthcheck", "every warning is filed under the healthcheck")
			world.warns[#world.warns + 1] = string.format(message, ...)
		end,
		logs_dir = function() return world.logs_dir end,
		today_log_path = function() return "/logs/today.log" end,
		today_errors_path = function() return "/logs/errors.log" end,
	}
	world.logs_dir = "/logs"
	package.loaded["settings.engine.paths"] = {
		is_initialized = function() return world.paths_ready end,
		get_config_dir = function() return "/cfg/" end,
		get = function(key) return "/resolved/" .. key end,
	}
	package.loaded["diagnostics.engine.reports.crash_reporter"] = { reports_dir = function() return "/crash" end }
	package.loaded["diagnostics.adapters.boot_fatal"] = { LAUNCHER_LOG_ENV = "TEST_LAUNCHER_LOG" }
	os.getenv = function(name)
		if name == "TEST_LAUNCHER_LOG" then return world.env.launcher end
		return saved_getenv(name)
	end
end

--- The version and system sources.
--- @param world table
local function install_versions(world)
	package.loaded["platform.system.info"] = {
		runtime_version = function() return world.runtime end,
		os_version = function() return world.os_version end,
		arch = function() return "arm64" end,
		keyboard_layout = function() return "Test layout" end,
		elevated = function() return world.elevated or "false" end,
	}
	package.loaded["diagnostics.engine.reports.snapshot"] = {
		resolve_commit = function() return world.commit, world.commit_source end,
	}
	package.loaded["updater.engine"] = {
		current_version = function() return "2.4.0" end,
		installed_channel = function() return "beta" end,
	}
	package.loaded["vendor.karabiner-elements.manifest"] = { version = "15.3.0" }
	package.loaded["core.fs.adapters.file_system"] = {
		exists = function(path)
			world.exists[#world.exists + 1] = path
			return world.installed
		end,
	}
	package.loaded["keyboard.adapters.karabiner.ke_paths"] = { CLI = "/ke/cli" }
end

--- The input, feature, AI and permission sources.
--- @param world table
local function install_services(world)
	package.loaded["platform.input.key_state"] = {
		isDown = function(name) return world.pressed[name] == true end,
		is_right_altgr_held = function() return world.altgr end,
		capslock_on = function() return world.caps, world.caps_error end,
	}
	world.caps = false
	package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return world.paused end }
	package.loaded["keyboard.adapters.karabiner.lease_controller"] = {
		is_initialized = function() return world.lease_ready end,
		status = function() return world.lease_status, { phase = "other" } end,
	}
	package.loaded["core.logger.engine.key_event_health"] = {
		counts = function()
			if world.health == nil then boom() end
			return world.health
		end,
	}
	package.loaded["ai.engine"] = {
		get_runtime_llm_enabled = function() return world.llm end,
		get_backend = function() return "ollama" end,
		get_current_model = function() return "model-a" end,
		get_active_profile = function() return "profile-b" end,
	}
	package.loaded["menu.engine.manifest_reader"] = { features = function() return { "from-manifest" } end }
	package.loaded["core.text.engine.toml_codec"] = { decode = function() end }
	package.loaded["core.network.adapters.info"] = { getSignalStrength = function() return world.signal end }
	package.loaded["diagnostics.engine.healthcheck.unavailable"] = {
		collect = function(reader) return { reader = reader } end,
	}
	package.loaded["onboarding.adapters.accessibility_permission"] = {
		is_trusted = function() return table.unpack(world.accessibility or { true }, 1, 2) end,
	}
	package.loaded["platform.system.screen_capture"] = {
		permission_state = function() return table.unpack(world.screen_recording or { true }, 1, 2) end,
	}
	package.loaded["keyboard.engine"] = nil
end

--- Runs body over the real module and a fully controlled world.
--- @param body function(H, world)
local function with_helpers(body)
	local saved_getenv = os.getenv
	local ok, err = pcall(helpers.with_stub_scope, SCOPE, function()
		local world = new_world()
		install_native(world, saved_getenv)
		install_versions(world)
		install_services(world)
		body(require(MODULE), world)
	end)
	os.getenv = saved_getenv
	if not ok then error(err, 0) end
end

--- One case over a fresh world.
--- @param name string
--- @param body function(H, world)
local function case(name, body)
	helpers.it(name, function() with_helpers(body) end)
end

return { boom = boom, screen = screen, app = app, case = case }
