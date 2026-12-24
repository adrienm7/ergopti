--- tests/unit/layouts/test_installed_physical_source_edges.lua

--- ==============================================================================
--- MODULE: Installed Physical Source Port, Edge Behaviour
--- DESCRIPTION:
--- Covers what the nominal tests of layouts/adapters/installed_physical_source.lua
--- leave open: how the bundled native module is really loaded, what a resolution
--- may return, what an idle, stopping or re-entered stream pump must not do, and
--- that observers and owners are released exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "layouts.adapters.installed_physical_source"
local APP = require("core.text.engine.repo_paths").products["app.file_stem"]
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





-- =======================================
-- =======================================
-- ======= 1/ The Bundled Module =========
-- =======================================
-- =======================================

--- Resolves through the production resolver over a stubbed launcher and loader.
--- @param launcher string|nil What the launcher lookup answers.
--- @param why string|nil Its reason.
--- @param loadlib function Replacement for package.loadlib.
--- @return boolean available
--- @return string|nil reason
--- @return string|nil resolved_launcher
local function resolve_bundle(launcher, why, loadlib)
	local Source = fresh_source()
	local helper_name = "keyboard.adapters.karabiner.lease_helper"
	local previous_helper, previous_loadlib = package.loaded[helper_name], package.loadlib
	package.loaded[helper_name] = { resolve = function() return launcher, why end }
	package.loadlib = loadlib
	local ran, available, reason, held = pcall(function()
		local port = Source.new({ timer = {}, shell = {}, codec = {} })
		local ok, failure = port.available()
		return ok, failure, (port.launcher())
	end)
	package.loaded[helper_name], package.loadlib = previous_helper, previous_loadlib
	assert(ran, available)
	return available, reason, held
end

helpers.describe("installed source port: loading the bundled module", function()
	helpers.it("loads the bundle's module by its entry symbol and keeps the launcher", function()
		local asked
		local relative = fresh_source().MODULE_RELATIVE
		helpers.assert_contains(relative, "/adapters/native/installed_physical_source.so")
		local available, reason, launcher = resolve_bundle(LAUNCHER, nil, function(path, entry)
			asked = { path, entry }
			return function() return { acquire = function() end } end
		end)
		helpers.assert_eq({ available, reason, launcher }, { true, nil, LAUNCHER })
		helpers.assert_eq(asked, { "/Apps/E.app" .. relative, "luaopen_ergopti_installed_source_native" })
	end)

	helpers.it("answers unavailable, with a cause, at each step that fails", function()
		local function loads(loader) return function() return loader, "dlopen says no" end end
		local cases = {
			{ label = "no launcher", launcher = nil, why = "no helper", expected = "no helper" },
			{ label = "not a bundle", launcher = "/usr/bin/launcher" },
			{ label = "load failure", launcher = LAUNCHER, loadlib = loads(nil), expected = "dlopen says no" },
			{ label = "raising entry", launcher = LAUNCHER, loadlib = loads(function() error("boom") end) },
			{ label = "no table", launcher = LAUNCHER, loadlib = loads(function() return true end) },
		}
		for _, case in ipairs(cases) do
			local available, reason, launcher = resolve_bundle(case.launcher, case.why,
				case.loadlib or function() error("must not load") end)
			helpers.assert_eq(available, false, case.label)
			helpers.assert_nil(launcher, case.label)
			helpers.assert_true(type(reason) == "string" and reason ~= "", case.label)
			if case.expected then helpers.assert_true(reason:find(case.expected, 1, true) ~= nil, case.label) end
		end
	end)

	helpers.it("says why a launcher path names no bundle module", function()
		local Source = fresh_source()
		local path, reason = Source.module_path("/usr/bin/launcher")
		helpers.assert_nil(path)
		helpers.assert_type(reason, "string")
	end)
end)

helpers.describe("installed source port: what a resolution may answer", function()
	helpers.it("accepts only a resolution naming both the launcher and the module", function()
		local cases = { "text", { native = {} }, { launcher = LAUNCHER }, { launcher = 1, native = {} } }
		for index, value in ipairs(cases) do
			local Source = fresh_source()
			local port = Source.new({ timer = {}, shell = {}, codec = {}, resolve = function() return value end })
			local available, reason = port.available()
			helpers.assert_eq(available, false, "case " .. index)
			helpers.assert_true(type(reason) == "string", "case " .. index)
			local held, why, transient = port.acquire()
			helpers.assert_eq({ held, transient }, { false, false }, "case " .. index)
			helpers.assert_true(type(why) == "string", "case " .. index)
		end
	end)

	helpers.it("resolves the bundle once and builds on the production ports by default", function()
		local port, world = open_port()
		port.available()
		port.launcher()
		port.acquire()
		helpers.assert_eq(world.resolutions, 1)
		local Source = fresh_source()
		helpers.assert_type(Source.new().spawn, "function")
	end)

	helpers.it("diagnoses the installed tree only for the runtime proof", function()
		local port, world = open_port()
		local asked = 0
		local name = "keyboard.adapters.runtime.custody_diagnostic"
		local previous = package.loaded[name]
		package.loaded[name] = { run_once = function() asked = asked + 1 end }
		world.refusal, world.check = "identity", "app_signature"
		local ran, held = pcall(port.acquire)
		package.loaded[name] = previous
		helpers.assert_eq({ ran, held, asked }, { true, false, 0 })
	end)

	helpers.it("names a distinct cause for every native refusal", function()
		local Source = fresh_source()
		local seen = { [Source.ACQUIRE_REFUSED] = true }
		for _, code in ipairs({ "retiring", "held", "reclaim_refused", "identity", "allocation" }) do
			local reason = Source.ACQUIRE_REASONS[code]
			helpers.assert_true(type(reason) == "string" and not seen[reason], code)
			seen[reason] = true
		end
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Settled Tasks =======
-- ================================
-- ================================

helpers.describe("installed source port: handles that settle", function()
	helpers.it("gives a refused task a handle that is finished in every respect", function()
		local port = open_port()
		local handle = port.spawn("/bin/sh", {})
		local seen = 0
		helpers.assert_eq(handle.onSettled(function() seen = seen + 1 end), true)
		helpers.assert_eq(seen, 1)
		helpers.assert_eq(handle.set_input("x"), false)
		helpers.assert_eq(handle.close_input(), false)
		helpers.assert_eq({ handle.terminate() }, { true, "settled" })
		helpers.assert_eq(port.spawn("/usr/bin/codesign", nil).isSettled(), true)
	end)

	helpers.it("notifies every observer although one raises, before or after settlement", function()
		local stream = open_stream()
		local seen = {}
		stream.handle.onSettled(function() error("first observer") end)
		stream.handle.onSettled(function() seen[#seen + 1] = "second" end)
		stream.handle.terminate()
		helpers.assert_eq(seen, { "second" })
		helpers.assert_eq(#stream.errors, 1)
		helpers.assert_eq(stream.handle.onSettled(function() error("late") end), true)
		helpers.assert_eq(#stream.errors, 2)
	end)

	helpers.it("logs no error for observers that succeed", function()
		local stream = open_stream()
		stream.handle.onSettled(function() end)
		stream.handle.terminate()
		stream.handle.onSettled(function() end)
		helpers.assert_eq(stream.errors, {})
	end)

	helpers.it("settles a failed clock query nobody observes", function()
		local port, world = open_port()
		world.owner.clock = function() return nil end
		local handle = port.spawn(LAUNCHER, { "--hs274-clock" })
		handle.start()
		world.tick()
		helpers.assert_eq(handle.isSettled(), true)
	end)
end)

helpers.describe("installed source port: clock queries and owners", function()
	helpers.it("asks the next run-loop turn for the clock and cancels nothing it does not own", function()
		local port, world = open_port()
		local handle = port.spawn(LAUNCHER, { "--hs274-clock" })
		helpers.assert_eq(handle.set_input("x"), false)
		helpers.assert_eq(handle.close_input(), false)
		helpers.assert_eq({ handle.terminate() }, { true, "settled" })
		helpers.assert_eq(world.cancelled, {})
		local second = port.spawn(LAUNCHER, { "--hs274-clock" })
		second.start()
		helpers.assert_eq(world.delays, { 0 })
		world.tick()
		helpers.assert_eq(second.isSettled(), true)
		second.terminate()
		helpers.assert_eq(world.cancelled, {}, "a fired query holds no timer")
	end)

	helpers.it("cancels the pending clock answer once", function()
		local port, world = open_port()
		local handle = port.spawn(LAUNCHER, { "--hs274-clock" })
		handle.start()
		handle.terminate()
		handle.terminate()
		helpers.assert_eq(world.cancelled, { world.armed[1] })
	end)

	helpers.it("drops the owner of a discarded port from the final shutdown", function()
		local Source = fresh_source()
		local function acquire_and_drop()
			local world = new_world()
			local port = Source.new({ timer = world.timer, shell = {}, codec = {},
				resolve = function() return { launcher = LAUNCHER, native = world.native } end })
			port.acquire()
		end
		acquire_and_drop()
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_eq(Source.shutdown_all(), 0)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ The Stream Pump ========
-- ===================================
-- ===================================

helpers.describe("installed source port: what the pump leaves alone", function()
	helpers.it("pumps every 25 ms, and an idle turn writes nothing and awaits no retirement", function()
		local stream = open_stream({ retired = true })
		helpers.assert_eq(stream.handle.wasStartAttempted(), false)
		helpers.assert_eq(stream.handle.isSettled(), false)
		stream.handle.start()
		stream.world.tick()
		helpers.assert_eq(stream.world.delays, { 0.025 })
		helpers.assert_eq(stream.world.log, { "start", "read", "completion" })
		helpers.assert_eq(stream.handle.isSettled(), false)
	end)

	helpers.it("answers an unstarted or settled terminate as already settled", function()
		local stream = open_stream()
		helpers.assert_eq({ stream.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(stream.world.cancelled, {})
		helpers.assert_eq({ stream.handle.terminate() }, { true, "settled" })
		helpers.assert_eq(stream.world.log, {})
	end)

	helpers.it("consumes an acknowledgement written one byte at a time exactly once", function()
		local stream = open_stream({ accept = 1 })
		stream.handle.start()
		stream.handle.set_input("ab\n")
		stream.world.accept = math.huge
		stream.world.tick()
		helpers.assert_eq(stream.world.log, { "start", "write:ab\n", "write:b\n", "write:b\n",
			"read", "completion" })
		helpers.assert_eq(stream.handle.set_input(12), false)
	end)
end)

helpers.describe("installed source port: a stopping stream", function()
	helpers.it("revokes a stream whose write answers no byte count", function()
		local stream = open_stream({ write_answer = false })
		stream.handle.start()
		helpers.assert_eq(stream.handle.set_input("a\n"), false)
		stream.world.tick()
		helpers.assert_eq(stream.world.count("request_stop"), 1)
		helpers.assert_eq(stream.world.count("read"), 0)
	end)

	helpers.it("stops reading and writing once a stop is requested", function()
		local stream = open_stream()
		stream.handle.start()
		helpers.assert_eq({ stream.handle.terminate() }, { true, "pending" })
		helpers.assert_eq(stream.handle.set_input("late\n"), false)
		stream.world.tick()
		helpers.assert_eq(stream.world.count("read"), 0)
		helpers.assert_eq(stream.exits, {})
	end)

	helpers.it("reports the exit a requested stop produces, once, when it is observed", function()
		local stream = open_stream()
		stream.handle.start()
		stream.handle.terminate()
		stream.world.tick()
		helpers.assert_eq(stream.exits, {}, "no code yet, nothing to report")
		stream.world.code = 0
		stream.world.tick()
		stream.world.tick()
		helpers.assert_eq(stream.exits, { 0 })
	end)

	helpers.it("retires an exited child in the same turn when nobody observes the exit", function()
		local stream = open_stream({ code = 3, retired = true }, nil, false)
		stream.handle.start()
		stream.world.tick()
		helpers.assert_eq(stream.handle.isSettled(), true)
		helpers.assert_eq(stream.errors, {})
	end)

	helpers.it("reports a stopping child's exit to no observer without failing", function()
		local stream = open_stream({ retired = false }, nil, false)
		stream.handle.start()
		stream.handle.terminate()
		stream.world.code, stream.world.retired = 3, true
		stream.world.tick()
		helpers.assert_eq(stream.handle.isSettled(), true)
		helpers.assert_eq(stream.errors, {})
	end)
end)

helpers.describe("installed source port: re-entry and native failures", function()
	helpers.it("does not read again while a consumer is still inside the pump", function()
		local stream
		stream = open_stream({ chunk = "line\n" }, function()
			stream.world.chunk = ""
			stream.world.tick()
		end)
		stream.handle.start()
		stream.world.tick()
		helpers.assert_eq(stream.world.count("read"), 1)
		stream.world.tick()
		helpers.assert_eq(stream.world.count("read"), 2, "the pump is released after the turn")
	end)

	helpers.it("does not stop an owner again when the exit observer settles then raises", function()
		local stream
		stream = open_stream(nil, nil, function()
			stream.world.retired = true
			stream.handle.terminate()
			error("observer broke")
		end)
		stream.handle.start()
		stream.world.code = 1
		stream.world.tick()
		helpers.assert_eq(stream.world.count("request_stop"), 1)
		helpers.assert_eq(stream.handle.isSettled(), true)
	end)

	helpers.it("contains a native failure that also breaks the revocation", function()
		local stream = open_stream({ read_raises = true, stop_raises = true })
		stream.handle.start()
		stream.world.tick()
		helpers.assert_eq(#stream.errors, 2)
		helpers.assert_eq(stream.handle.isSettled(), false)
	end)

	helpers.it("reports a failed read alone when the revocation succeeds", function()
		local stream = open_stream({ read_raises = true })
		stream.handle.start()
		stream.world.tick()
		helpers.assert_eq(#stream.errors, 1)
		helpers.assert_eq(stream.world.count("request_stop"), 1)
	end)

	helpers.it("stays unsettled when an unschedulable stream is not yet retired", function()
		local stream = open_stream({ commits = false })
		helpers.assert_eq(stream.handle.start(), false)
		helpers.assert_eq(stream.handle.isSettled(), false)
		helpers.assert_eq(stream.world.count("request_stop"), 1)
		helpers.assert_eq(stream.handle.wasStartAttempted(), true)
	end)
end)
