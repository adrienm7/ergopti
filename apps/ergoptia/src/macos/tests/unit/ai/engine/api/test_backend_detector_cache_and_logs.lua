--- tests/unit/ai/engine/api/test_backend_detector_cache_and_logs.lua

--- ==============================================================================
--- MODULE: Backend Detector — One Probe And A Traceable Decision
--- DESCRIPTION:
--- The architecture is probed once for the process, and every decision is logged
--- with what decided it, on the detector's own channel.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the detector over scripted probes and a recording logger.
--- @param options table arch, stored, refuses
--- @param body function fn(detector, world)
local function with_detector(options, body)
	helpers.with_stub_scope({ "ai.engine.api.backend_detector", "core.logger.engine.logger",
		"core.fs.adapters.storage", "platform.system.info" }, function()
		local world = { lines = {}, probes = 0 }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "error" }) do
			logger[level] = function(channel, format, ...)
				world.lines[#world.lines + 1] = level .. " " .. channel .. " " .. string.format(format, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.storage"] = {
			get = function() return options.stored end,
			set = function() return options.refuses ~= true end,
		}
		package.loaded["platform.system.info"] = { arch = function()
			world.probes = world.probes + 1
			return options.arch
		end }
		package.loaded["ai.engine.api.backend_detector"] = nil
		body(helpers.load_with_stubs("ai.engine.api.backend_detector",
			{ execute = function() return "15.1" end }), world)
	end)
end

local function logged(world, line)
	for _, found in ipairs(world.lines) do
		if found == line then return true end
	end
	return false
end

local function assert_logged(world, line)
	helpers.assert_true(logged(world, line), line .. " is missing from: " .. table.concat(world.lines, " | "))
end

helpers.describe("backend detector probe", function()
	helpers.it("asks for the architecture once", function()
		for _, arch in ipairs({ "arm64", "x86_64" }) do
			with_detector({ arch = arch }, function(detector, world)
				helpers.assert_eq(detector.auto_default(), arch == "arm64" and "mlx" or "ollama")
				detector.auto_default()
				helpers.assert_eq(world.probes, 1, arch)
			end)
		end
	end)
end)

helpers.describe("backend detector log", function()
	helpers.it("names what decided the backend", function()
		with_detector({ arch = "arm64" }, function(detector, world)
			detector.auto_default()
			assert_logged(world, "debug backend_detector Auto-default = mlx (arm64, macOS major=15).")
			detector.effective_backend("api")
			assert_logged(world, "debug backend_detector Effective backend = api (config.toml).")
		end)
		with_detector({ arch = "x86_64", stored = "api" }, function(detector, world)
			detector.auto_default()
			assert_logged(world, "debug backend_detector Auto-default = ollama (arm=false, macOS major=15).")
			detector.effective_backend(nil)
			assert_logged(world, "debug backend_detector Effective backend = api (user-saved).")
		end)
	end)

	helpers.it("reports what it saved or refused to save", function()
		with_detector({ arch = "arm64" }, function(detector, world)
			detector.set_backend("mlx")
			assert_logged(world, "debug backend_detector Backend preference saved: mlx.")
			detector.set_backend("gpu")
			assert_logged(world,
				"error backend_detector set_backend: invalid backend 'gpu' — refusing to persist.")
		end)
	end)
end)

return true
