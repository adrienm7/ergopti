--- tests/unit/diagnostics/ui/test_console_manifest_read.lua

--- ==============================================================================
--- MODULE: Debug Console Manifest Read (macOS)
--- DESCRIPTION:
--- The console geometry manifest is closed once read, and a shared tree that
--- cannot locate it is named in the placement's failure line.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.console_window", "core.timing.engine.deferred_work", "core.logger.engine.logger",
	"core.fs.engine.paths", "core.ui.adapters.own_window" }
local MANIFEST = '{"native_windows":{"console":{"width_ratio":0.5,"height_ratio":0.25}}}'

--- Opens the console and runs its deferred placement over `shared_path`.
--- @param shared_path string|nil What the shared path lookup answers.
--- @param body function(world)
local function with_placement(shared_path, body)
	helpers.with_stub_scope(MODULES, function()
		local world = { errors = {}, closed = 0 }
		local queued
		package.loaded["core.timing.engine.deferred_work"] = { after = function(_, callback)
			queued = callback
			return true
		end }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.adapters.own_window"] = {
			console = function()
				return { frame = function() return { x = 0, y = 0, w = 900, h = 700 } end }
			end,
			hide_console_title = function() end,
		}
		local owner = helpers.load_with_stubs("diagnostics.ui.console_window", {
			openConsole = function() end,
			screen = { mainScreen = function()
				return { frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end }
			end },
		})
		package.loaded["core.fs.engine.paths"].shared = function() return shared_path end
		local native_open = io.open
		io.open = function(path, mode)
			if path ~= "/manifest" then return native_open(path, mode) end
			return {
				read = function() return MANIFEST end,
				close = function() world.closed = world.closed + 1 end,
			}
		end
		local ok, err = xpcall(function()
			owner.open()
			queued()
			body(world)
		end, debug.traceback)
		io.open = native_open
		if not ok then error(err, 0) end
	end)
end

helpers.describe("console window: manifest read", function()
	helpers.it("closes the manifest it read", function()
		with_placement("/manifest", function(world)
			helpers.assert_eq(world.errors, {})
			helpers.assert_eq(world.closed, 1)
		end)
	end)

	helpers.it("names a shared manifest path that is unavailable", function()
		with_placement(nil, function(world)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_contains(world.errors[1], "shared UI manifest path is unavailable")
		end)
	end)
end)
