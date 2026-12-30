--- _shared/tests/lua/apps/program_providers_fixture.lua

--- ==============================================================================
--- MODULE: Program Provider Fixture
--- DESCRIPTION:
--- Descriptor catalogues and a discovery session over recording ports with exact
--- call counts.
--- ==============================================================================

local Shared = require("apps.engine.program_providers")
local Json = require("core.text.engine.json")
local Parameter = require("settings.engine.program_parameter")
local ROOT = "/cfg/scripts"

local function provider(id, mode, extensions, commands, prefix)
	local by_platform = {}
	for platform, list in pairs(commands) do by_platform[platform] = Json.array(list) end
	return { id = id, mode = mode, extensions = Json.array(extensions), commands = by_platform,
		prefix = Json.array(prefix or {}) }
end

local function descriptors()
	return {
		provider("shell", "script", { "sh" }, { linux = { "sh", "dash" }, hs = { "sh" } }),
		provider("tool_x", "script", { "px", "p2" }, { linux = { "px" } }, { "-a", "-b" }),
		provider("native", "executable", {}, { linux = {}, hs = {} }),
		provider("win", "script", { "ahk" }, { ahk = { "AutoHotkey64.exe" } }),
	}
end

local function raw(providers, top)
	local document = { version = 1, providers = Json.array(providers or descriptors()) }
	for key, value in pairs(top or {}) do document[key] = value end
	return assert(Json.encode(document))
end

--- The native ports of a session, each counting its call.
local function make_ports(f)
local function fire(name, argument)
	if f["on_" .. name] then f["on_" .. name](argument) end
end
return {
	route = function() fire("route"); return f.root end,
	list = function(...)
		f.calls.list[#f.calls.list + 1] = { ... }
		fire("list")
		if f.listed ~= nil then return f.listed end
		return { names = f.names, truncated = f.truncated }
	end,
	identity = function(path)
		f.calls.identity[#f.calls.identity + 1] = path
		fire("identity", path)
		local value = f.identities[path]
		if value == nil then return nil, "missing" end
		return value
	end,
	interpreter = function(commands)
		f.calls.interpreter[#f.calls.interpreter + 1] = commands
		fire("interpreter", commands)
		if f.answer then return f.answer(commands) end
		local path = f.interpreters[commands[1]]
		if not path then return nil, "unavailable" end
		return { executable = path, token = f.identities[path].token }
	end,
}
end

local function labels(packet)
	local found = {}
	for _, choice in ipairs(packet.choices) do found[#found + 1] = choice.label .. ":" .. choice.provider end
	return found
end

--- The fixture bound to a driver's helpers.
--- @param helpers table Driver test API.
--- @return table fixture
return function(helpers)
	local function session(options)
		options = options or {}
		local f = { root = ROOT, names = {}, identities = {}, calls = { list = {}, identity = {}, interpreter = {} },
			interpreters = { sh = "/bin/sh", px = "/bin/px" }, truncated = false }
		f.identities[ROOT] = { kind = "directory", token = "dir" }
		for command, path in pairs(f.interpreters) do
			f.identities[path] = { kind = "file", token = "int:" .. command, readable = true, executable = true }
		end
		function f.file(name, readable, executable)
			f.names[#f.names + 1] = name
			f.identities[ROOT .. "/" .. name] = { kind = "file", token = "t:" .. name, readable = readable,
				executable = executable }
		end
		f.ports = make_ports(f)
		f.owner = assert(Shared.new("linux", raw(options.providers), f.ports))
		function f.packet()
			local packet, reason = f.owner.discover()
			helpers.assert_nil(reason)
			return packet
		end
		function f.key(label)
			for _, choice in ipairs(f.packet().choices) do if choice.label == label then return choice.key end end
			error("no choice " .. label)
		end
		return f
	end

	local function failed(value, reason, expected)
		helpers.assert_nil(value)
		helpers.assert_eq(reason, expected)
	end

	return {
		Shared = Shared, Json = Json, Parameter = Parameter, ROOT = ROOT, provider = provider,
		descriptors = descriptors, raw = raw, session = session, labels = labels, failed = failed,
	}
end
