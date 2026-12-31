--- tests/unit/keyboard/tap_hold/test_start_refused.lua

--- ==============================================================================
--- MODULE: A Start Without The Tap-Hold Engine
--- DESCRIPTION:
--- An engine that cannot start costs the remapping, never the application, as on
--- macOS: nothing of it stays in the keyboard hook, the menu grays what needs it,
--- and the user is told once. Only an engine the hook will not give back ends the
--- start.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["tests.support.keyboard.engine.tap_hold_manager_fixture"] = nil
local Fixture = require("tests.support.keyboard.engine.tap_hold_manager_fixture")

--- Starts a fresh real manager over a hook double.
--- @param change function|nil change(hook, options) before the start.
--- @param body function body(world)
local function starting(change, body)
	helpers.load_module("keyboard.engine.layers.nav_layer")
	local Manager = helpers.load_module("tap_hold.engine.manager")
	local errors, shim = {}, package.loaded["core.logger.engine.shim"]
	local logger = helpers.make_logger_stub()
	logger.error = function(module, format, ...)
		helpers.assert_eq(module, "tap_hold.engine.start", "each line names the part that wrote it")
		errors[#errors + 1] = string.format(format, ...)
	end
	package.loaded["core.logger.engine.shim"] = logger
	local Start = helpers.load_module("tap_hold.engine.start")
	package.loaded["core.logger.engine.shim"] = shim
	local writer_start = package.loaded["tap_hold.engine.writer_start"]
	local user_path = os.tmpname()
	Fixture.write(user_path, "")
	local world = { manager = Manager, hook = Fixture.fake_hook(), notices = {}, written = 0, errors = errors }
	world.options = { keyboard_hook = world.hook, execute_action = function() end,
		action_names = require("gestures.engine.manager").get_executable_action_names,
		on_text_injected = function() end, defaults_path = Fixture.DEFAULTS, user_path = user_path,
		config_path = require("tests.support.keyboard.tap_hold_fixture").config_path(user_path) }
	package.loaded["tap_hold.engine.writer_start"] = function(manager)
		helpers.assert_eq(manager, Manager)
		world.written = world.written + 1
	end
	if change then change(world.hook, world.options) end
	local shown = true
	function world.start()
		return Start.run(Manager, world.options, function(text, options)
			world.notices[#world.notices + 1] = { text = text, title = options.title, level = options.level }
			if world.notice_fails then error("no desktop") end
			return shown
		end)
	end
	local ok, err = xpcall(function() body(world) end, debug.traceback)
	package.loaded["tap_hold.engine.writer_start"] = writer_start
	pcall(Manager.withdraw)
	os.remove(user_path)
	os.remove(world.options.config_path)
	if not ok then error(err, 0) end
end

helpers.describe("tap-hold start (linux)", function()
	helpers.it("starts the engine and its writer, and says nothing", function()
		starting(nil, function(world)
			helpers.assert_eq(world.start(), "started")
			helpers.assert_true(world.manager.is_initialized() and world.hook.engine ~= nil)
			helpers.assert_eq({ world.written, #world.notices }, { 1, 0 })
		end)
	end)

	for _, case in ipairs({
		{ "a hook that refuses the engine", function(hook)
			local install = hook.set_remapper
			hook.set_remapper = function(engine, on_tap)
				if engine then return false end
				return install(engine, on_tap)
			end
		end, "refused" },
		{ "settings nobody can read", function(_, options) options.defaults_path = "/nonexistent/defaults.toml" end, "/nonexistent/defaults.toml" },
		{ "a hook that fails once the engine is in", function(hook)
			local install = hook.set_remapper
			hook.set_remapper = function(engine, on_tap)
				install(engine, on_tap)
				if engine then error("half installed") end
				return true
			end
		end, "half installed" },
	}) do
		helpers.it("goes on without the engine after " .. case[1], function()
			starting(case[2], function(world)
				helpers.assert_eq(world.start(), "absent")
				helpers.assert_eq(world.hook.engine, nil, "nothing of it stays in the hook")
				helpers.assert_eq({ world.manager.is_initialized(), world.manager.is_active() }, { false, false })
				helpers.assert_eq(world.manager.feature_enabled(), nil)
				helpers.assert_eq(world.written, 0, "no writer serves an engine that is not there")
				local I18n = require("core.i18n.engine.i18n")
				helpers.assert_eq(world.notices, { { text = I18n.get("startup.remap_unavailable"),
					title = I18n.get("startup.remap_unavailable_title"), level = "error" } })
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_contains(world.errors[1], case[3], "the log says why")
			end)
		end)
	end

	helpers.it("can start again later", function()
		local refuse = true
		starting(function(hook)
			local install = hook.set_remapper
			hook.set_remapper = function(engine, on_tap)
				if engine and refuse then return false end
				return install(engine, on_tap)
			end
		end, function(world)
			helpers.assert_eq(world.start(), "absent")
			refuse = false
			helpers.assert_eq(world.start(), "started")
			helpers.assert_true(world.hook.engine ~= nil)
		end)
	end)

	helpers.it("goes on when the user cannot be told, and logs it", function()
		starting(function(_, options) options.defaults_path = "/nonexistent/defaults.toml" end, function(world)
			world.notice_fails = true
			helpers.assert_eq(world.start(), "absent")
			helpers.assert_contains(world.errors[2], "The missing-remapping notice was not shown")
		end)
	end)

	for _, case in ipairs({ { "answers no", function() return false end }, { "fails", function() error("stuck") end } }) do
		helpers.it("says that the engine is stuck when the hook " .. case[1], function()
			starting(function(hook) hook.set_remapper = case[2] end, function(world)
				helpers.assert_eq(world.start(), "stuck")
				helpers.assert_eq(#world.errors, 2, "the refusal, then what stays")
				helpers.assert_eq(#world.notices, 0, "the start ends: nobody is told that the rest works")
				world.hook.set_remapper = function() return true end
			end)
		end)
	end
end)

helpers.describe("the menu without the tap-hold engine", function()
	helpers.it("grays what needs the engine although the capture is grabbed", function()
		local Capabilities = require("menu.engine.capabilities")
		local RemapCapability = require("tap_hold.ui.remap_capability")
		Capabilities._reset_for_test(); RemapCapability._reset_for_test()
		local started = false
		local ok, err = pcall(function()
			RemapCapability.register({ isRunning = function() return true end, get_mode = function() return "intercept" end },
				{ is_initialized = function() return started end })
			helpers.assert_eq(Capabilities.read("remap_runtime"), false)
			started = true
			helpers.assert_eq(Capabilities.read("remap_runtime"), true)
			for _, manager in ipairs({ false, {} }) do
				local called, refusal = pcall(function()
					RemapCapability.register({ isRunning = function() end, get_mode = function() end }, manager)
				end)
				helpers.assert_eq(called, false)
				helpers.assert_true(tostring(refusal):find("test_start_refused.lua:", 1, true) ~= nil,
					"the refusal points at the caller: " .. tostring(refusal))
				helpers.assert_true(tostring(refusal):find("needs the tap-hold manager", 1, true) ~= nil, tostring(refusal))
			end
		end)
		Capabilities._reset_for_test(); RemapCapability._reset_for_test()
		if not ok then error(err, 0) end
	end)
end)
