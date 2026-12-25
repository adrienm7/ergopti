--- tests/unit/platform/input/synthetic_input/test_owner_worker_snapshot.lua

--- ==============================================================================
--- MODULE: The Clipboard Owner's Snapshot and Command Line
--- DESCRIPTION:
--- The file a saved clipboard crosses in, its refusals, and the exit status of
--- each command line that serves nothing.
--- ==============================================================================

local h = require("tests.helpers")
local Worker = require("clipboard.adapters.owner_worker")

local MAGIC = "ERGOPTI-CLIPBOARD-1\n"

h.describe("clipboard owner snapshot", function()
	h.it("carries every format and byte in order", function()
		local targets = { { name = "UTF8_STRING", data = "a\nb" }, { name = "image/png", data = "\0\1\n2 3\n" }, { name = "x", data = "" } }
		h.assert_eq(Worker.encode(targets), MAGIC .. "11 3\nUTF8_STRINGa\nb9 7\nimage/png\0\1\n2 3\n1 0\nx")
		h.assert_eq(Worker.decode(Worker.encode(targets)), targets)
		h.assert_eq(Worker.decode(MAGIC .. "1 0\nx"), { { name = "x", data = "" } })
	end)

	h.it("is refused unless it is whole", function()
		for index, blob in ipairs({ MAGIC, "", "1 1\nab", MAGIC:sub(1, -2) .. "x1 1\nab", MAGIC .. "1 2\nab", MAGIC .. "2 0\na", MAGIC .. "0 1\nb",
			MAGIC .. "1 1\nabc", MAGIC .. "1 1 ab", MAGIC .. "2 1\na\nb", MAGIC .. "2 1\na\0b", MAGIC .. "1 1\nab1 1\nac", " " .. MAGIC .. "1 1\nab",
			MAGIC .. "-1 1\nab" }) do
			h.assert_nil(Worker.decode(blob), "blob " .. index)
		end
		h.assert_nil(Worker.decode(nil))
		h.assert_nil(Worker.decode(7))
	end)
end)

h.describe("clipboard owner command line", function()
	h.it("is run by the interpreter alone, never by an import", function()
		local script = "/" .. ("clipboard.adapters.owner_worker"):gsub("%.", "/")
		local start = require("tests.support.core.network.probe_script").run
		h.assert_eq(start(script, { arguments = { [0] = "/opt/owner_worker.lua", "probe" }, chunkname = "@/opt/owner_worker.lua" }).exit, 64)
		for _, arguments in ipairs({ { [0] = "/opt/daemon.lua", "probe" }, { "probe" } }) do
			local outcome = start(script, { arguments = arguments, chunkname = "@/opt/owner_worker.lua" })
			h.assert_eq({ outcome.exit, outcome.error }, {})
		end
	end)

	h.it("is refused unless it says what to serve, and where", function()
		for index, argv in ipairs({ {}, { "serve", "x11", "lib" }, { "probe" }, { "probe", "mir", "lib" }, { "probe", "x11" }, { "probe", "x11", "" },
			{ "probe", "x11", 7 }, { "probe", "x11", "lib", "/snapshot" }, { "own", "x11", "lib" }, { "own", "wayland", "lib" },
			{ "probe", "wayland", "lib", nil, "/report" } }) do
			h.assert_eq(Worker.run(argv), 64, "arguments " .. index)
		end
	end)

	h.it("needs LuaJIT's native calls", function()
		local restore, preload = h.keep_loaded({ "ffi" }), package.preload.ffi
		package.loaded.ffi, package.preload.ffi = nil, function() error("no FFI") end
		local ok, status = pcall(Worker.run, { "probe", "x11", "lib" })
		package.preload.ffi = preload
		restore()
		h.assert_eq({ ok, status }, { true, 69 })
	end)
end)

-- The rest needs the native half, which plain Lua does not have.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.platform.input.synthetic_input.native_double")
local X11 = require("tests.support.platform.input.synthetic_input.x11_double")
local Wayland = require("tests.support.platform.input.synthetic_input.wayland_double")

h.describe("clipboard owner probe and bad snapshots", function()
	--- Runs one command line over both doubles.
	local function run(argv, changes)
		local server, compositor = X11.new({ records = true }), Wayland.new()
		for name, value in pairs(changes or {}) do server[name], compositor[name] = value, value end
		local world = Native.new({ [X11.SONAME] = server.library, [Wayland.SONAME] = compositor.library })
		world.refuse_cdef = changes and changes.refuse_cdef
		return Native.run(world, function() return Worker.run(argv) end), server, compositor, world
	end

	h.it("a probe only finds the display and the protocol", function()
		local status, server, _, world = run({ "probe", "x11", X11.SONAME })
		h.assert_eq({ status, server.created, server.next_atom, world.forks }, { 0, nil, 300, 0 })
		h.assert_eq((run({ "probe", "x11", X11.SONAME }, { no_display = true })), 69)
		h.assert_eq((run({ "probe", "x11", "libgone" })), 69)
		local compositor
		status, _, compositor, world = run({ "probe", "wayland", Wayland.SONAME })
		h.assert_eq({ status, compositor.requests, world.forks }, { 0, {}, 0 })
		h.assert_eq((run({ "probe", "wayland", "libgone" })), 69)
		h.assert_eq((run({ "probe", "wayland", Wayland.SONAME }, { globals = {} })), 69)
	end)

	h.it("a call another module declared is no failure, any other refusal is", function()
		h.assert_eq((run({ "probe", "x11", X11.SONAME }, { refuse_cdef = "attempt to redefine 'fork'" })), 0)
		local ok, err = pcall(run, { "probe", "x11", X11.SONAME }, { refuse_cdef = "syntax" })
		h.assert_eq({ ok, err }, { false, "syntax" })
	end)

	h.it("closes the snapshot it read", function()
		local open, closed = io.open, 0
		io.open = function(path, ...)
			if path ~= "/private/snapshot" then return open(path, ...) end
			return { read = function() return "broken" end, close = function() closed = closed + 1 end }
		end
		local ok, status = pcall(run, { "own", "x11", X11.SONAME, "/private/snapshot" })
		io.open = open
		h.assert_eq({ ok, status, closed }, { true, 65, 1 })
	end)

	h.it("a snapshot that is absent or broken serves nothing, and is removed", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write("broken"); file:close()
		h.assert_eq((run({ "own", "x11", X11.SONAME, path })), 65)
		h.assert_nil(io.open(path, "rb"))
		h.assert_eq((run({ "own", "x11", X11.SONAME, path })), 65)
	end)
end)
