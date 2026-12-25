--- tests/support/ai/settings_outcome_world.lua

--- ==============================================================================
--- MODULE: AI Settings Outcome World
--- DESCRIPTION:
--- Loads one AI settings owner over a recording preference port, a recording
--- logger and a recording outdated-entry sink, then restores every module.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local PREFERENCES = "ai.engine.preferences"
local OUTDATED = "settings.engine.migration.outdated"
local LOGGER = "core.logger.engine.shim"
local MANIFEST = "menu.engine.manifest_reader"

--- The read side of the recording port.
local function add_readers(port, log)
	function port.get(path) log("get", path); return port.stored[path] end
	function port.get_with_status(path)
		log("get_with_status", path)
		if port.status then return port.stored[path], port.status end
		return port.stored[path], port.stored[path] == nil and "absent" or "ok"
	end
	function port.get_many(paths)
		log("get_many", paths[1])
		local values = {}
		for _, path in ipairs(paths) do values[path] = port.stored[path] end
		return values, port.source
	end
	function port.mark_config_read(document, path, mark, accepts)
		if document[path] ~= nil and (not accepts or accepts(document[path])) then mark(path) end
	end
end

--- The write side: every call is kept, then answered by port.accept.
local function add_writers(port, log)
	local function answer()
		if port.during_write then port.during_write() end
		return port.accept
	end
	function port.set(path, value) log("set", path, value); return answer() end
	function port.delete(path) log("delete", path); return answer() end
	function port.set_with_notice(path, value, notice)
		log("set_with_notice", path, value, notice)
		if port.notify then notice() end
		return answer()
	end
	function port.set_many(values, source, admission) log("set_many", values, source, admission); return answer() end
	function port.set_many_with_notice(values, source, admission, notice)
		log("set_many_with_notice", values, source, admission, notice)
		if port.notify then notice.acknowledge() end
		return answer()
	end
end

--- A preference port that records its calls with their arguments.
--- @param stored table|nil Initial values by path.
--- @return table port
function M.preferences(stored)
	local port = { stored = stored or {}, calls = {}, source = { status = "ok", content = "a" }, accept = true }
	local function log(...) port.calls[#port.calls + 1] = { ... } end
	add_readers(port, log)
	add_writers(port, log)
	function port.writes()
		local out = {}
		for _, call in ipairs(port.calls) do
			if not call[1]:match("^get") then out[#out + 1] = call end
		end
		return out
	end
	return port
end

--- Runs a body and restores the named modules and the preference preload.
--- @param names table Module names the body may replace.
--- @param body function
function M.isolated(names, body)
	local previous, preload = {}, package.preload[PREFERENCES]
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local ok, err = xpcall(body, debug.traceback)
	package.preload[PREFERENCES] = preload
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- Installs the recording logger and outdated sink into the running world.
--- @return table world { reports, errors, warnings }
function M.sinks()
	local world = { reports = {}, errors = {}, warnings = {} }
	local function sink(list)
		return function(_, message, ...) list[#list + 1] = { message = message, ... } end
	end
	package.loaded[OUTDATED] = { REFUSED = "refused",
		report = function(path, detail) world.reports[#world.reports + 1] = { path, detail } end }
	package.loaded[LOGGER] = setmetatable({ error = sink(world.errors), warn = sink(world.warnings) },
		{ __index = function() return function() end end })
	return world
end

--- Builds an `it` that loads a fresh owner for each case.
--- @param module_name string Owner under test.
--- @param make_port function (stored) -> preference port.
--- @return function it (name, options { stored, manifest, no_storage, storage_value }, body(owner, port, world))
function M.cases(module_name, make_port)
	return function(name, options, body)
		helpers.it(name, function()
			M.isolated({ module_name, OUTDATED, LOGGER, PREFERENCES, MANIFEST }, function()
				local world = M.sinks()
				world.port = make_port(options.stored)
				if options.manifest then package.loaded[MANIFEST] = options.manifest end
				if options.no_storage then
					package.loaded[PREFERENCES] = nil
					package.preload[PREFERENCES] = function() error("no storage") end
				else
					package.loaded[PREFERENCES] = options.storage_value or world.port
				end
				package.loaded[module_name] = nil
				body(require(module_name), world.port, world)
			end)
		end)
	end
end

return M
