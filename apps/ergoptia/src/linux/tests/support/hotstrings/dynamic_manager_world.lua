--- tests/support/hotstrings/dynamic_manager_world.lua

--- ==============================================================================
--- MODULE: Dynamic Manager World (Linux suite)
--- DESCRIPTION:
--- A fresh dynamic hotstrings manager over recording preference, programmable
--- hotstring and injector doubles, with its personal file in a private folder.
--- The shared rule engine, the manifest and the case tables are the real ones.
--- ==============================================================================

local Seams = require("tests.support.hotstrings.seams")

local M = {}

local MODULE = "hotstrings.engine.dynamic.manager"
M.MASTER = "hotstrings.dynamic.enabled"

--- A personal file with one alias per shape the cases need.
M.PERSONAL = [==[
[info]
first_name = "Ada"
last_name = "Byron"
iban = "FR76 1234"
empty = ""

[letters]
p = "first_name"
n = "last_name"
i = "iban"
v = "empty"
x = "missing"
]==]

--- A live text destination, as the daemon captures one.
function M.destination()
	return { current = function() return true end, cached = function() return true end }
end

--- Admits every expansion delay and records what it was asked.
function M.in_time(world)
	return function(group, section, count)
		world.delays[#world.delays + 1] = { group, section, count }
		return world.late ~= true
	end
end

--- The programmable hotstrings double.
local function user_code(world)
	local function record(name, ...)
		world.user[#world.user + 1] = { name, ... }
		local answer = world.user_answers[name]
		if answer == nil then return true end
		return answer
	end
	local double = {
		is_enabled = function() return world.user_enabled == true end,
		count = function() return world.user_count or 0 end,
		time_activation = function() return world.activation end,
		request = function(prefix) record("request", prefix); return world.user_accepts == true end,
		preview = function(buffer) record("preview", buffer); return world.user_preview end,
	}
	for _, name in ipairs({ "start", "stop", "reload", "set_enabled", "source_path", "create_example", "problem",
		"set_time_activation", "scope_snapshot", "scope_current", "scope_adopt", "scope_restore", "invalidate" }) do
		double[name] = function(...) return record(name, ...) end
	end
	return double
end

--- The preference double: every leaf is on unless the case says otherwise.
local function preferences(world)
	return {
		get = function(path)
			local value = world.prefs[path]
			if value == nil then return true end
			return value
		end,
		set = function(path, value)
			world.sets[#world.sets + 1] = { path, value }
			if world.persist == false then return false end
			world.prefs[path] = value
			return true
		end,
	}
end

--- The injector double.
local function injector(world)
	local function answer(kind, ...)
		world.injected[#world.injected + 1] = { kind, ... }
		if world.delivery == nil then return { ok = true } end
		return world.delivery or nil
	end
	return {
		inject = function(...) return answer("inject", ...) end,
		inject_fields = function(...) return answer("fields", ...) end,
	}
end

--- Reads a whole file, or nil.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes a whole file.
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- Runs `body(manager, world)` with a freshly loaded manager.
--- @param options table|nil World switches, set before the module loads; `modules`
---   replaces further modules.
--- @param body function
function M.with(options, body)
	local world = { user = {}, user_answers = {}, prefs = {}, sets = {}, injected = {}, delays = {} }
	for key, value in pairs(options or {}) do world[key] = value end
	local uv = require("luv")
	world.directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/dynamic-manager-XXXXXX"))
	world.path = world.directory .. "/personal_info.toml"
	local stubs = {
		["hotstrings.engine.matcher.preferences"] = preferences(world),
		["hotstrings.engine.dynamic.user_code"] = user_code(world),
		["hotstrings.engine.injector"] = injector(world),
		["settings.engine.paths"] = { config = function(name) return world.directory .. "/" .. name end },
	}
	for name, stub in pairs(world.modules or {}) do stubs[name] = stub end
	local previous = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local ok, failure = pcall(Seams.with_modules, stubs, function() body(require(MODULE), world) end)
	package.loaded[MODULE] = previous
	require("hotstrings.engine.dynamic.core").reset_rules()
	os.execute("rm -rf '" .. world.directory .. "'")
	if not ok then error(failure, 0) end
end

--- Runs `body` with a manager initialised from a personal file, magic key `*`.
--- @param options table|nil As `M.with`, plus `personal` (the file content).
--- @param body function
function M.ready(options, body)
	M.with(options, function(manager, world)
		M.write(world.path, world.personal or M.PERSONAL)
		assert(manager.init({ trigger_char = "*", personal_info_path = world.path }) == true, "the manager must start")
		world.user = {}
		body(manager, world)
	end)
end

--- The calls made to one programmable-hotstring function.
function M.user_calls(world, name)
	local found = {}
	for _, call in ipairs(world.user) do
		if call[1] == name then found[#found + 1] = { unpack(call, 2) } end
	end
	return found
end

return M
