--- tests/unit/core/lifecycle/engine/driver_control/test_owner_and_native_ports.lua

--- ==============================================================================
--- MODULE: Driver Control Owner And Native Ports
--- DESCRIPTION:
--- Runs the one owner init.lua starts over modelled native adapters, and pins the
--- exact calls its default ports make: the private folder, the random token, the
--- deferred work and the folder watcher.
---
--- FEATURES & RATIONALE:
--- 1. The folder holds the token that authorises a reload: any mode other than
---    0700, or a folder that is not one, must refuse the whole session.
--- 2. A start that failed must leave the owner free, or the driver could not be
---    controlled again before its next boot.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")
local Json = require("core.text.engine.json")
local Policy = require("diagnostics.engine.control_driver_control")
local Paths = require("core.fs.engine.paths")

local MODULE = "core.lifecycle.engine.driver_control"
local LOGGER = "core.logger.engine.logger"
local FILE_SYSTEM = "core.fs.adapters.file_system"
local SHELL = "core.process.adapters.shell_runner"
local SCHEDULER = "core.events.timer_scheduler"
local RANDOM = "core.crypto.engine.random_source"
local HOME = "/Users/o'neil"
local SUPPORT = "/" .. AppDirs.macos.support_relative .. "/control"
local FOLDER = HOME .. SUPPORT
local SESSION = FOLDER .. "/session.json"

local function read_file(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("a")
	file:close()
	return text
end

local DECLARATION = Paths.shared("diagnostics/data/control/driver_control.json")
local SPEC_TEXT = read_file(DECLARATION)

--- Runs a case over a fresh module and modelled native adapters.
--- @param callback function Receives (DriverControl, world); world.start(fields)
---   starts the owner with pid 777.
local function with_owner(callback)
	helpers.with_stub_scope({ MODULE, LOGGER, FILE_SYSTEM, SHELL, SCHEDULER, RANDOM }, function()
		local world = { files = {}, log = {}, commands = {}, delays = {}, cancelled = {}, home = HOME,
			attributes = { mode = "directory", permissions = "rwx------" }, bytes = "\0\10\171" .. ("x"):rep(29) }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "info", "start", "success" }) do
			logger[level] = function(module, message, ...)
				local line = level .. " " .. module .. ": " .. string.format(message, ...)
				world.log[#world.log + 1] = line
				if world.on_log then world.on_log(line) end
			end
		end
		package.loaded[LOGGER] = logger
		world.file_system = {
			read = function(path)
				if path == DECLARATION then return world.declaration or SPEC_TEXT end
				return world.files[path]
			end,
			read_with_status = function(path)
				if world.files[path] == nil then return nil, "absent" end
				return world.files[path], "ok"
			end,
			write = function(path, text)
				if world.write_result ~= nil then return world.write_result end
				world.files[path] = text
				return true
			end,
			delete = function(path) world.files[path] = nil; return true end,
			remove_if_unchanged = function(path) world.files[path] = nil; return true end,
			exists = function(path) return world.files[path] ~= nil end,
		}
		package.loaded[FILE_SYSTEM] = world.file_system
		package.loaded[SHELL] = { exec = function(command) world.commands[#world.commands + 1] = command; return "" end }
		package.loaded[SCHEDULER] = {
			after = function(delay, run)
				world.delays[#world.delays + 1] = delay
				world.run = run
				return world, true
			end,
			cancel = function(handle) world.cancelled[#world.cancelled + 1] = rawequal(handle, world); return true end,
		}
		package.loaded[RANDOM] = { bytes = function(count) world.count = count; return world.bytes end }
		_G.hs = {
			fs = { attributes = function(path) world.inspected = path; return world.attributes end },
			pathwatcher = { new = function(path, deliver)
				world.watched, world.deliver, world.watching = path, deliver, false
				world.watcher = {
					start = function(self) world.watching = true; return self end,
					stop = function(self)
						if world.stop_refused then return false end
						world.watching = false
						return self
					end,
				}
				return world.watcher
			end },
		}
		local module = require(MODULE)
		world.start = function(fields)
			local options = { pid = 777, request_reload = function() return true end }
			for key, value in pairs(fields or {}) do options[key] = value end
			local started = module.start(options)
			return started
		end
		local original = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return world.home end
			return original(name)
		end
		local ok, err = xpcall(callback, debug.traceback, module, world)
		os.getenv = original
		if not ok then error(err, 0) end
	end)
end

--- The default ports, as a session built without injected ones holds them.
local function native_ports(DriverControl)
	return DriverControl.new({ spec = Policy.validate(Json.decode(SPEC_TEXT)), folder = FOLDER, pid = 1,
		request_reload = function() end }).ports
end

helpers.describe("driver control owner: a complete start", function()
	helpers.it("reads the shared declaration and publishes the session in its private folder", function()
		with_owner(function(DriverControl, world)
			helpers.assert_eq(world.start(), true)
			local quoted = "'/Users/o'\\''neil" .. SUPPORT .. "'"
			helpers.assert_eq(world.commands, { "/bin/mkdir -p " .. quoted .. " && /bin/chmod 700 " .. quoted })
			helpers.assert_eq(world.inspected, FOLDER)
			helpers.assert_eq(world.watched, FOLDER)
			helpers.assert_eq(world.count, 32)
			helpers.assert_eq(world.files[SESSION], '{"schema":1,"driver":"macos","pid":777,"token":"000aab'
				.. ("78"):rep(29) .. '"}\n')
			helpers.assert_eq(world.log, { "start driver_control: Starting the local reload control…",
				"success driver_control: Local reload control ready." })
			world.deliver({ FOLDER .. "/reload.request" })
			helpers.assert_eq(world.delays, { 0 })
			helpers.assert_eq(DriverControl.stop(), true)
			helpers.assert_eq(world.cancelled, { true })
			helpers.assert_eq(world.watching, false)
			helpers.assert_nil(world.files[SESSION])
			helpers.assert_eq(world.log[3], "info driver_control: Local reload control retired.")
		end)
	end)

	helpers.it("has one owner at a time, and blames the caller of a second", function()
		with_owner(function(DriverControl, world)
			world.start()
			local ok, err = pcall(function()
				DriverControl.start({ pid = 777, request_reload = function() end })
				return true
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_owner_and_native_ports.lua:")
			helpers.assert_contains(err, "already has an owner")
			helpers.assert_eq(DriverControl.stop(), true)
			helpers.assert_eq(DriverControl.stop(), true, "nothing is left to stop")
			helpers.assert_eq(#world.log, 3, "a stop without an owner is not a retirement")
			helpers.assert_eq(world.start(), true, "a stopped owner can be replaced")
		end)
	end)

	helpers.it("keeps the owner, unlogged, until its stop settles", function()
		with_owner(function(DriverControl, world)
			world.start()
			world.stop_refused = true
			helpers.assert_eq(DriverControl.stop(), false)
			helpers.assert_contains(world.log[#world.log], "watcher could not stop")
			world.stop_refused = false
			helpers.assert_eq(DriverControl.stop(), true)
			helpers.assert_eq(world.watching, false)
		end)
	end)
end)

helpers.describe("driver control owner: a refused start", function()
	for _, case in ipairs({
		{ "the declaration cannot be read", function(world) world.file_system.read = function() return nil end end,
			"the declaration could not be read: " .. DECLARATION .. "." },
		{ "the home folder is unknown", function(world) world.home = nil end, "HOME is not set." },
		{ "it is retired while it starts", function(world, DriverControl)
			world.on_log = function(line)
				if line:find("^start ") then helpers.assert_eq(DriverControl.stop(), false) end
			end
		end, "the local reload control startup was retired." },
		{ "it is retired as it becomes ready", function(world, DriverControl)
			world.on_log = function(line)
				if line:find("^success ") then helpers.assert_eq(DriverControl.stop(), true) end
			end
		end, "the local reload control startup was retired." },
	}) do
		helpers.it("logs the exact reason and frees the owner when " .. case[1], function()
			with_owner(function(DriverControl, world)
				local healthy_read = world.file_system.read
				case[2](world, DriverControl)
				helpers.assert_eq(world.start(), false)
				helpers.assert_eq(world.log[#world.log],
					"error driver_control: Local reload control could not start: " .. case[3])
				helpers.assert_nil(world.files[SESSION])
				helpers.assert_eq(world.watching == true, false)
				world.on_log, world.home, world.file_system.read = nil, HOME, healthy_read
				helpers.assert_eq(world.start(), true)
			end)
		end)
	end

	helpers.it("keeps a failed session that could not be stopped, and frees one that could", function()
		with_owner(function(DriverControl, world)
			world.write_result = false
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(world.watching, false)
			world.stop_refused = true
			helpers.assert_eq(world.start(), false, "the first failure left the owner free")
			helpers.assert_eq(world.watching, true)
			local ok, err = pcall(world.start)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "already has an owner")
			world.stop_refused, world.write_result = false, nil
			helpers.assert_eq(DriverControl.stop(), true)
			helpers.assert_eq(world.start(), true)
		end)
	end)

	for name, attributes in pairs({
		["is missing"] = false,
		["is a file"] = { mode = "file", permissions = "rwx------" },
		["can be read by others"] = { mode = "directory", permissions = "rwxr-xr-x" },
	}) do
		helpers.it("publishes no token when the folder " .. name, function()
			with_owner(function(_, world)
				world.attributes = attributes or nil
				helpers.assert_eq(world.start(), false)
				helpers.assert_contains(world.log[#world.log], "the control folder could not be made private: " .. FOLDER)
				helpers.assert_nil(world.files[SESSION])
				helpers.assert_nil(world.watched)
			end)
		end)
	end

	helpers.it("publishes no token when the random source fails", function()
		with_owner(function(_, world)
			world.bytes = nil
			helpers.assert_eq(world.start(), false)
			helpers.assert_contains(world.log[#world.log], "the system random generator gave no token")
			helpers.assert_nil(world.files[SESSION])
		end)
	end)
end)

helpers.describe("driver control owner: native ports", function()
	helpers.it("answers exact values from the adapters", function()
		with_owner(function(DriverControl, world)
			local ports = native_ports(DriverControl)
			helpers.assert_eq(ports.private_dir(FOLDER), true)
			world.attributes = nil
			helpers.assert_eq(ports.private_dir(FOLDER), false)
			helpers.assert_eq(ports.random_hex(5):sub(1, 4), "000a")
			helpers.assert_eq(world.count, 2, "an odd length asks for whole bytes")
			world.write_result = "written"
			helpers.assert_eq(ports.write("/f", "text"), false, "only true is a proven write")
			world.write_result = nil
			helpers.assert_eq(ports.write("/f", "text"), true)
			helpers.assert_eq(table.pack(ports.read("/f")), { n = 2, "text", "ok" })
			helpers.assert_eq(ports.exists("/f"), true)
			helpers.assert_eq(ports.remove("/f"), true)
			helpers.assert_eq(ports.exists("/f"), false)
		end)
	end)
end)

return true
