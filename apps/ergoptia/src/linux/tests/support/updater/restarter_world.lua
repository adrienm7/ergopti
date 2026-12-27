--- tests/support/updater/restarter_world.lua

--- ==============================================================================
--- MODULE: Restarter World
--- DESCRIPTION:
--- A private copy of the restarter with a recording logger, and the fixed
--- identities its tests hand to a restart, so every log line, its tag and every
--- command can be asserted without touching the real service manager.
--- ==============================================================================

local COMMAND = require("updater.engine.public_names").COMMAND

local M = {}

local LOG = "updater.engine.restarter"
M.BOOT_ID = "01234567-89ab-cdef-0123-456789abcdef"
M.UNIT_CGROUP = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/" .. COMMAND .. ".service\n"
local PLAIN_CGROUP = "0::/user.slice/session.scope\n"

local LEVELS = { "trace", "debug", "info", "start", "success", "done", "warn", "error" }

--- Runs fn while package.loaded holds the stubs.
--- @param stubs table Module name to stub.
--- @param fn function
function M.with_modules(stubs, fn)
	local held = {}
	for name, stub in pairs(stubs) do held[name], package.loaded[name] = { package.loaded[name] }, stub end
	local ok, detail = pcall(fn)
	for name, value in pairs(held) do package.loaded[name] = value[1] end
	if not ok then error(detail, 0) end
end

--- A restarter of its own and what it logged, one "level tag text" per line.
--- @return table restarter
--- @return table lines
function M.load()
	local lines, logger = {}, {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = level .. " " .. tostring(tag) .. " " .. string.format(message, ...)
		end
	end
	local module
	M.with_modules({ ["core.logger.engine.shim"] = logger }, function()
		local held = package.loaded["updater.engine.restarter"]
		package.loaded["updater.engine.restarter"] = nil
		module = require("updater.engine.restarter")
		package.loaded["updater.engine.restarter"] = held
	end)
	return module, lines
end

--- The line a restarter logs, as load() records it.
--- @param level string
--- @param text string
--- @return string
function M.line(level, text) return level .. " " .. LOG .. " " .. text end

--- Options of a restart outside the unit with a known identity.
--- @param change table|nil Fields to add or replace; false removes one.
--- @param ran table|nil Receives every command; each is acknowledged.
--- @return table
function M.options(change, ran)
	local made = { wrapper = "/opt/bin/app", args = {}, cgroup = PLAIN_CGROUP, pid = 4242,
		start_tick = "7", boot_id = M.BOOT_ID,
		run = function(command) if ran then ran[#ran + 1] = command end return true end }
	for key, value in pairs(change or {}) do
		if value == false then made[key] = nil else made[key] = value end
	end
	return made
end

--- A new empty token folder, named as mkdtemp would name it.
--- @param suffix string|nil The random part, "abc" when nil.
--- @return string dir
function M.token_folder(suffix)
	local base = os.tmpname()
	os.remove(base)
	local dir = base .. ".ergopti-boot-ready." .. (suffix or "abc")
	assert(os.execute("mkdir -p '" .. dir .. "'"))
	return dir
end

--- @param path string
--- @return boolean
function M.exists(path)
	local ok = os.execute("test -e '" .. path .. "'")
	return ok == true or ok == 0
end

return M
