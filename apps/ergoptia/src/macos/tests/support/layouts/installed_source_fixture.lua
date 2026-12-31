--- tests/support/layouts/installed_source_fixture.lua

--- ==============================================================================
--- MODULE: Installed Physical Source Fixture
--- DESCRIPTION:
--- A recording native owner and hand-run timer behind the port of
--- layouts/adapters/installed_physical_source.lua, for its edge tests.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "layouts.adapters.installed_physical_source"
local APP = require("core.text._generated.repo_paths").products["app.file_stem"]
local LAUNCHER = "/Apps/E.app/Contents/MacOS/" .. APP

--- Loads a fresh port module with a logger that counts its errors.
--- @return table Source
--- @return table errors List of error log calls.
local function fresh_source()
	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(...) errors[#errors + 1] = { ... } end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded[NAME] = nil
	return require(NAME), errors
end

--- Builds a recording world: a timer whose callbacks are run by hand and a
--- native owner whose answers are fields of the world.
--- @return table world
local function new_world()
	local world = { log = {}, armed = {}, cancelled = {}, delays = {}, commits = true,
		chunk = "", accept = math.huge, code = nil, retired = false, acquisitions = 0 }
	local function note(entry) world.log[#world.log + 1] = entry end
	local function arm(delay, callback)
		local entry = { delay = delay, run = callback }
		world.delays[#world.delays + 1] = delay
		if world.commits then world.armed[#world.armed + 1] = entry end
		return entry, world.commits
	end
	world.timer = {
		after = arm,
		every = arm,
		cancel = function(entry) world.cancelled[#world.cancelled + 1] = entry or "nil" end,
	}
	function world.tick()
		for _, entry in ipairs(world.armed) do entry.run() end
	end
	function world.count(name)
		local total = 0
		for _, entry in ipairs(world.log) do
			if entry == name then total = total + 1 end
		end
		return total
	end
	world.owner = {
		start = function() note("start"); return world.start_refused ~= true end,
		read = function()
			note("read")
			if world.read_raises then error("native read") end
			return world.chunk
		end,
		write = function(_, bytes)
			note("write:" .. bytes)
			if world.write_answer ~= nil then return world.write_answer end
			local taken = math.min(world.accept, #bytes)
			world.accept = world.accept - taken
			return taken
		end,
		request_stop = function()
			note("request_stop")
			if world.stop_raises then error("native stop") end
		end,
		retired = function() note("retired"); return world.retired end,
		completion = function() note("completion"); return world.code end,
		clock = function() return { numer = 1 } end,
		shutdown = function() note("shutdown") end,
		closed = function() return true end,
	}
	world.native = { acquire = function()
		world.acquisitions = world.acquisitions + 1
		if world.refusal then return nil, world.refusal, world.check end
		return world.owner
	end }
	return world
end

--- Builds a port over a fresh module and world.
--- @return table port
--- @return table world
--- @return table Source
--- @return table errors
local function open_port()
	local Source, errors = fresh_source()
	local world = new_world()
	world.resolutions = 0
	local port = Source.new({
		timer = world.timer,
		shell = { spawn = function() return { shell = true } end },
		codec = { encode = function() return "{}" end },
		resolve = function()
			world.resolutions = world.resolutions + 1
			return { launcher = LAUNCHER, native = world.native }
		end,
	})
	return port, world, Source, errors
end

--- Opens a stream handle over a fresh port.
--- @param settings table|nil World fields to set first.
--- @param on_chunk function|nil Consumer.
--- @param on_done function|nil Exit observer; defaults to recording the codes.
--- @return table stream { handle, world, errors, exits }
local function open_stream(settings, on_chunk, on_done)
	local port, world, _, errors = open_port()
	for key, value in pairs(settings or {}) do world[key] = value end
	local stream = { world = world, errors = errors, exits = {} }
	if on_done == nil then on_done = function(code) stream.exits[#stream.exits + 1] = code end end
	stream.handle = port.spawn(LAUNCHER, { "--installed-physical-source" }, on_done or nil, on_chunk)
	return stream
end

return { APP_LAUNCHER = LAUNCHER, fresh_source = fresh_source, new_world = new_world,
	open_port = open_port, open_stream = open_stream }
