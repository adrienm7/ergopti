--- tests/support/core/lifecycle/driver_control_session.lua

--- ==============================================================================
--- MODULE: Driver Control Session Fixture
--- DESCRIPTION:
--- Runs one real driver control session over in-memory files and scripted native
--- ports, and builds the request and result texts its tests compare.
---
--- FEATURES & RATIONALE:
--- 1. Every port is replaced field by field: a case breaks one native answer and
---    leaves the others healthy.
--- 2. The deferred work only runs when the test calls it, as a real timer's does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Policy = require("diagnostics.engine.control_driver_control")

local MODULE = "core.lifecycle.engine.driver_control"
local LOGGER = "core.logger.engine.logger"
local FOLDER, PID = "/private/control", 777
local SESSION, REQUEST, RESULT = FOLDER .. "/session.json", FOLDER .. "/reload.request", FOLDER .. "/reload.result"
local TOKEN = ("0123456789abcdef"):rep(4)

local M = { FOLDER = FOLDER, PID = PID, TOKEN = TOKEN, SESSION = SESSION, REQUEST = REQUEST, RESULT = RESULT }

local function read_shared(path)
	local file = assert(io.open(helpers.shared(path), "rb"))
	local text = file:read("a")
	file:close()
	return text
end

M.SPEC = Policy.validate(Json.decode(read_shared("diagnostics/data/control/driver_control.json")))

--- Runs a case over a fresh module and one session whose ports the case scripts.
--- @param callback function Receives (session, world, DriverControl); world.ports
---   may be replaced field by field before a call.
function M.run(callback)
	helpers.with_fresh_modules({ MODULE, LOGGER }, function()
		local world = { files = {}, log = {}, timers = {}, cancelled = {}, reloads = {}, watcher_stops = 0, writes = 0 }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "info", "success" }) do
			logger[level] = function(module, message, ...)
				world.log[#world.log + 1] = level .. " " .. module .. ": " .. string.format(message, ...)
			end
		end
		package.loaded[LOGGER] = logger
		world.watcher = {
			start = function(self) return self end,
			stop = function(self) world.watcher_stops = world.watcher_stops + 1; return self end,
		}
		world.ports = {
			private_dir = function(path) world.private = path; return true end,
			read = function(path)
				if world.files[path] == nil then return nil, "absent" end
				return world.files[path], "ok"
			end,
			write = function(path, text)
				world.writes = world.writes + 1
				world.files[path] = text
				return true
			end,
			remove = function(path) world.files[path] = nil; return true end,
			remove_session = function(path) world.files[path] = nil; return true end,
			exists = function(path) return world.files[path] ~= nil end,
			random_hex = function(digits) helpers.assert_eq(digits, 64); return TOKEN end,
			watch = function(path, deliver) world.watched, world.deliver = path, deliver; return world.watcher end,
			defer = function(run)
				local timer = { run = run }
				world.timers[#world.timers + 1] = timer
				return timer, true
			end,
			-- TimerScheduler.cancel answers true for a missing handle too.
			cancel = function(timer) world.cancelled[#world.cancelled + 1] = timer; return true end,
		}
		local DriverControl = require(MODULE)
		local session = DriverControl.new({ spec = M.SPEC, folder = FOLDER, pid = PID, ports = world.ports,
			request_reload = function(reason, on_aborted)
				world.reloads[#world.reloads + 1] = reason
				if world.reload then return world.reload(on_aborted) end
				return true
			end })
		callback(session, world, DriverControl)
	end)
end

--- Starts the session and empties the log.
function M.start(session, world)
	session:start()
	world.log = {}
end

function M.request_text(id, token)
	return string.format('{"schema":1,"token":"%s","request_id":"%s"}', token or TOKEN, id)
end

--- Writes one request, delivers its folder event and runs the deferred work.
function M.ring(world, text)
	world.files[REQUEST] = text
	world.deliver({ REQUEST })
	local timer = table.remove(world.timers)
	timer.run()
	return timer
end

function M.refused(id, reason)
	return string.format('{"schema":1,"request_id":%s,"state":"refused","driver_pid":777,"reason":"%s"}\n',
		id and '"' .. id .. '"' or "null", reason)
end

function M.assert_log(world, ...)
	local expected = { ... }
	helpers.assert_eq(#world.log, #expected, table.concat(world.log, "\n"))
	for index, fragment in ipairs(expected) do
		helpers.assert_contains(world.log[index], fragment)
		helpers.assert_contains(world.log[index], " driver_control: ")
	end
end

return M
