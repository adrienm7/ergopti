--- tests/unit/updater/engine/check/manager_a_fixture.lua

--- ==============================================================================
--- MODULE: Fixture of the manager_a Tests
--- DESCRIPTION:
--- A fresh updater loaded over chosen stand-ins, a driven clock and scheduler,
--- and a way to stand in for one function for the length of one block.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")
local Transport = require("tests.support.updater.release_transport")

local M = {}

local ABSENT = {}

--- Runs body with owner[name] replaced, then puts the original back.
function M.with(owner, name, value, body)
	local real = owner[name]
	owner[name] = value
	local passed, err = pcall(body)
	owner[name] = real
	assert(passed, err)
end

local function recorder(lines)
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger
end

local function real_fs_with(reads, read)
	local real = require("core.fs.adapters.file_system")
	return setmetatable({ read = function(path)
		reads[#reads + 1] = tostring(path)
		if read then
			local handled, content = read(path)
			if handled then return content end
		end
		return real.read(path)
	end }, { __index = real })
end

--- Loads a fresh manager.
--- @param options table|nil { defaults = text of defaults.json or false for unreadable,
---   no_defaults_path, no_storage, no_timer, storage, timer }
--- @return table h { manager, error, lines, reads, storage }
function M.load(options)
	options = options or {}
	local h = { lines = {}, reads = {}, storage = options.storage or Fakes.storage() }
	local read = function(path)
		if options.defaults ~= nil and tostring(path):find("updater/data/defaults.json", 1, true) then
			return true, options.defaults or nil
		end
		return false
	end
	local stubs = {
		["core.logger.engine.shim"] = recorder(h.lines),
		["core.fs.adapters.file_system"] = real_fs_with(h.reads, read),
		["core.fs.adapters.storage"] = not options.no_storage and h.storage or ABSENT,
		["core.events.timer_scheduler"] = not options.no_timer and options.timer or ABSENT,
	}
	if options.no_defaults_path then
		local Paths = require("core.fs.engine.paths")
		stubs["core.fs.engine.paths"] = setmetatable({ shared = function(path)
			if path == "updater/data/defaults.json" then return nil end
			return Paths.shared(path)
		end }, { __index = Paths })
	end
	local held, preloaded = {}, {}
	for name, stub in pairs(stubs) do
		held[name], preloaded[name] = package.loaded[name], package.preload[name]
		if stub == ABSENT then
			package.loaded[name] = nil
			package.preload[name] = function() error("unavailable here") end
		else
			package.loaded[name] = stub
		end
	end
	local previous = package.loaded["updater.engine.manager"]
	package.loaded["updater.engine.manager"] = nil
	local loaded, manager = pcall(require, "updater.engine.manager")
	package.loaded["updater.engine.manager"] = previous
	for name in pairs(stubs) do package.loaded[name], package.preload[name] = held[name], preloaded[name] end
	if loaded then h.manager = manager else h.error = tostring(manager) end

	function h.said(level, text)
		for _, line in ipairs(h.lines) do
			if line.level == level and line.text:find(text, 1, true) then return true end
		end
		return false
	end

	function h.count(level)
		local found = 0
		for _, line in ipairs(h.lines) do
			if line.level == level then found = found + 1 end
		end
		return found
	end

	return h
end

--- A scheduler whose timers fire only when the test says so.
function M.timer()
	local timer = { HAS_ASYNC = true, armed = {}, cancelled = 0 }
	function timer.after(delay, fn)
		local handle = { armed = true, delay = delay, fire = fn }
		timer.armed[#timer.armed + 1] = handle
		return handle
	end
	function timer.cancel() timer.cancelled = timer.cancelled + 1; return true end
	return timer
end

--- A standalone v1.0.0 installation on the main channel over the held transport,
--- with a signing policy that names a key. h.check records each answer.
function M.boot(setup)
	local h = Transport.boot(setup)
	local m = h.manager
	for name, value in pairs({ current_version = "v1.0.0", installed_channel = "main",
		_resolve_installation = { kind = "standalone" } }) do
		m[name] = function() return value end
	end
	m._signature_gate = { has_key = function() return true end, signature_name = function() return "bundle.sig" end }
	h.answers = {}
	function h.check(channel)
		local function record(available, release, err, result)
			table.insert(h.answers, { available = available, release = release, error = err, result = result })
		end
		return m.check_for_updates(channel, record)
	end
	return h, m
end

--- One release of the list, with the Linux bundle and its checksum.
function M.release_list(m, tag)
	local assets = {}
	for _, name in ipairs({ m.LINUX_ASSET_NAME, m.LINUX_CHECKSUM_ASSET_NAME }) do
		local url = table.concat({ m.releases_page_url(), "download", tag, name }, "/")
		assets[#assets + 1] = { name = name, size = 1, browser_download_url = url }
	end
	return (require("core.text.engine.json").encode({ { tag_name = tag, assets = assets } }))
end

return M
