--- tests/unit/platform/input/synthetic_input/test_owner.lua

--- ==============================================================================
--- MODULE: Starting the Clipboard Owner
--- DESCRIPTION:
--- The command line of the owner child, the private file its snapshot crosses in
--- and what the daemon learns from its exit. No child starts.
--- ==============================================================================

local h = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local SystemCommands = require("core.process.engine.system_commands")
local Worker = require("clipboard.adapters.owner_worker")

local OWNER = "clipboard.adapters.owner"
local SHELL, DISPLAY, LOGGER = "core.process.adapters.shell_runner", "core.ui.engine.display_server", "core.logger.engine.shim"
local RUNTIME, REPORT = "_generated.native_runtime", "clipboard.adapters.paste_report"
local TARGETS = { { name = "TEXT", data = "a\0b" }, { name = "text/html", data = "<b>" } }
local END = " </dev/null >/dev/null 2>&1"

--- Runs a case over a scripted session.
--- @param script table { session, exepath, luv, private, answer, runtime_dir, ffi }; false makes one absent.
--- @param body function Receives (owner, world).
local function with_owner(script, body)
	local world = { commands = {}, asked = {}, errors = {}, snapshots = {} }
	local names = { SHELL, DISPLAY, LOGGER, RUNTIME, "luv", "ffi" }
	local restore, getenv, preload = h.keep_loaded(names), os.getenv, package.preload.ffi
	local session = script.session == nil and "x11" or script.session
	local shell = require(SHELL)
	package.loaded[SHELL] = {
		quote = shell.quote,
		run = function(command)
			world.commands[#world.commands + 1] = command
			local file = world.private and io.open(world.private, "rb")
			if file then world.snapshots[#world.snapshots + 1] = file:read("*a"); file:close() end
			if world.on_run then world.on_run() end
			if script.answer ~= nil then return script.answer end
			return true
		end,
		exec_checked = function(command)
			world.asked[#world.asked + 1] = command
			if script.private ~= nil then return script.private ~= false, script.private or "" end
			world.private = os.tmpname()
			return true, world.private .. "\n"
		end,
	}
	package.loaded[DISPLAY] = { is_wayland = function() return session == "wayland" end, is_x11 = function() return session == "x11" end }
	package.loaded[RUNTIME] = { x11 = "libX11.so.6", optional = { wayland_client = "libwayland-client.so.0" } }
	local logger = h.make_logger_stub()
	logger.error = function(source, text) world.errors[#world.errors + 1] = source .. ": " .. text end
	package.loaded[LOGGER] = logger
	package.loaded.luv = script.luv or { exepath = function() if script.exepath ~= nil then return script.exepath end; return "/run time/luajit" end }
	package.loaded.ffi = {}
	if script.ffi == false then package.loaded.ffi, package.preload.ffi = nil, function() error("no FFI") end end
	os.getenv = function(name)
		if name == "XDG_RUNTIME_DIR" then return script.runtime_dir end
		return getenv(name)
	end
	local ok, err = pcall(function() body(h.fresh_module(OWNER), world) end)
	os.getenv, package.preload.ffi = getenv, preload
	restore()
	if world.private then os.remove(world.private) end
	if not ok then error(err, 0) end
end

--- The child's command line up to its arguments.
local function child()
	return SystemCommands.fill("@{timeout}") .. " 3 '/run time/luajit' '" .. Paths.driver_root() .. "/" .. ("clipboard.adapters.owner_worker"):gsub("%.", "/") .. ".lua' "
end

h.describe("clipboard owner availability", function()
	h.it("is the exit of a probe on the session's own library", function()
		for session, words in pairs({ x11 = "probe x11 'libX11.so.6'", wayland = "probe wayland 'libwayland-client.so.0'" }) do
			with_owner({ session = session }, function(owner, world)
				h.assert_eq(owner.available(), true)
				h.assert_eq(world.commands, { child() .. words .. END })
			end)
		end
		for _, answer in ipairs({ false, 1 }) do
			with_owner({ answer = answer }, function(owner) h.assert_eq(owner.available(), false) end)
		end
	end)

	h.it("is no without a session, FFI or the daemon's own interpreter", function()
		for name, script in pairs({ session = { session = "tty" }, ffi = { ffi = false }, ["old luv"] = { luv = {} },
			["no path"] = { exepath = 7 }, relative = { exepath = "luajit" } }) do
			with_owner(script, function(owner, world)
				h.assert_eq({ owner.available(), world.commands }, { false, {} }, name)
			end)
		end
		with_owner({}, function(owner, world)
			local restore, preload = h.keep_loaded({ "luv" }), package.preload.luv
			package.loaded.luv, package.preload.luv = nil, function() error("no luv") end
			local ok, available = pcall(owner.available)
			package.preload.luv = preload
			restore()
			h.assert_eq({ ok, available, world.commands }, { true, false, {} })
		end)
	end)
end)

h.describe("clipboard owner write", function()
	h.it("hands every byte over in a private file, removed after the child", function()
		with_owner({}, function(owner, world)
			h.assert_eq({ owner.write(TARGETS) }, { true })
			h.assert_eq(world.commands, { child() .. "own x11 'libX11.so.6' '" .. world.private .. "'" .. END })
			h.assert_eq(world.snapshots, { Worker.encode(TARGETS) })
			h.assert_nil(io.open(world.private, "rb"))
			h.assert_eq(world.errors, {})
		end)
	end)

	h.it("makes the file in the session's own folder when there is one", function()
		local mktemp = SystemCommands.path("mktemp")
		for _, case in ipairs({ { "/run/user 1", mktemp .. " -p '/run/user 1' ergopti-clipboard.XXXXXX" }, { "", mktemp }, { nil, mktemp } }) do
			with_owner({ runtime_dir = case[1] }, function(owner, world)
				owner.write(TARGETS)
				h.assert_eq(world.asked, { case[2] })
			end)
		end
	end)

	h.it("answers the report it asked for", function()
		with_owner({}, function(owner, world)
			world.on_run = function()
				local file = assert(io.open(world.private .. ".taken", "wb"))
				file:write("TEXT\n"); file:close()
			end
			local taken, report = owner.write(TARGETS, true)
			h.assert_eq(taken, true)
			h.assert_eq(world.commands, { child() .. "own x11 'libX11.so.6' '" .. world.private .. "' '" .. world.private .. ".taken'" .. END })
			h.assert_eq(report.taken(), { "TEXT" })
			report.close()
			h.assert_nil(io.open(world.private .. ".taken", "rb"))
		end)
		with_owner({}, function(owner) h.assert_eq({ owner.write(TARGETS, true) }, { true }, "an owner that wrote none") end)
	end)

	h.it("says when the selection was not taken, and closes the report", function()
		local closed = 0
		local restore = h.keep_loaded({ REPORT })
		package.loaded[REPORT] = { open = function() return { close = function() closed = closed + 1 end } end }
		local ok, err = pcall(function()
			for _, reported in ipairs({ false, true }) do
				with_owner({ answer = false }, function(owner, world)
					h.assert_eq({ owner.write(TARGETS, reported) }, { false })
					h.assert_eq(world.errors, { "clipboard.adapters.owner: The clipboard owner did not take the selection back." })
					h.assert_nil(io.open(world.private, "rb"))
				end)
			end
		end)
		restore()
		if not ok then error(err, 0) end
		h.assert_eq(closed, 1)
	end)
end)

h.describe("clipboard owner write refusals", function()
	h.it("starts no child without a private file or a whole snapshot", function()
		local none = "clipboard.adapters.owner: No private file for the clipboard snapshot."
		local refused = "clipboard.adapters.owner: The clipboard owner did not take the selection back."
		for name, case in pairs({ refused = { false, none }, relative = { "file\n", none }, two = { "/a\n/b\n", none }, empty = { "", none },
			folder = { "/proc", refused }, full = { "/dev/full", refused } }) do
			with_owner({ private = case[1] }, function(owner, world)
				local remove = os.remove
				os.remove = function() end -- These paths are the system's own.
				local ok, taken = pcall(owner.write, TARGETS)
				os.remove = remove
				h.assert_eq({ ok, taken, world.commands, world.errors }, { true, false, {}, { case[2] } }, name)
			end)
		end
	end)

	h.it("starts no child where the owner cannot run", function()
		with_owner({ session = "tty" }, function(owner, world)
			h.assert_eq({ owner.write(TARGETS), world.commands, #world.errors }, { false, {}, 1 })
		end)
	end)

	h.it("needs a format to serve", function()
		with_owner({}, function(owner, world)
			for _, targets in ipairs({ {}, "text" }) do
				local ok, err = pcall(owner.write, targets)
				h.assert_eq(ok, false)
				h.assert_contains(err, "clipboard owner needs at least one target")
			end
			h.assert_eq({ owner.write({ TARGETS[1] }), #world.commands }, { true, 1 })
		end)
	end)
end)
