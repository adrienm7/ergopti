--- tests/unit/platform/input/synthetic_input/test_x11_selection_stamp.lua

--- ==============================================================================
--- MODULE: The X11 Clipboard Owner's Timestamp
--- DESCRIPTION:
--- Each question asked of the X server about the clipboard's owner, over a server
--- double: every connection is closed, every wait is bounded, and an answer that
--- is no timestamp is unreadable.
--- ==============================================================================

local h = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.platform.input.synthetic_input.native_double")
local X11 = require("tests.support.platform.input.synthetic_input.x11_double")

local STAMP, SLEEP = "clipboard.adapters.x11_selection_stamp", "core.timing.engine.native_sleep"
local RUNTIME = "_generated.native_runtime"

--- Asks one question of a fresh reader.
--- @param changes table|nil The server's; `missing` = "library", "sleep" or "ffi"; `world` changes the native calls.
--- @param question function Receives the reader.
--- @return table answers, table server, table world
local function ask(changes, question)
	changes = changes or {}
	local server = X11.new(changes)
	local world = Native.new(changes.missing == "library" and {} or { [X11.SONAME] = server.library })
	for name, value in pairs(changes.world or {}) do world[name] = value end
	world.naps = {}
	local restore = h.keep_loaded({ STAMP, SLEEP, RUNTIME, "ffi" })
	local preload = package.preload.ffi
	package.loaded[RUNTIME] = { x11 = X11.SONAME }
	package.loaded[SLEEP] = { bind = function(ffi)
		assert(ffi == world.ffi, "the reader's own FFI")
		if changes.missing == "sleep" then return nil end
		return function(seconds) world.naps[#world.naps + 1] = seconds; if world.sleep_fails then error("refused") end end
	end }
	local answers
	local ok, err = pcall(function()
		local Stamp = h.fresh_module(STAMP)
		if changes.missing == "ffi" then
			package.loaded.ffi = nil
			package.preload.ffi = function() error("no FFI") end
			answers = { question(Stamp) }
		else
			Native.run(world, function() answers = { question(Stamp) } end)
		end
	end)
	package.preload.ffi = preload
	restore()
	if not ok then error(err, 0) end
	return answers, server, world
end

local function owned(stamp) return stamp.owned() end
local function disown(stamp) return stamp.disown() end
local function read(stamp) return stamp.read(0.01) end

h.describe("X11 clipboard owner", function()
	h.it("is there or not, asked on a connection of its own", function()
		for _, case in ipairs({ { 0, false }, { 9, true } }) do
			local answers, server = ask({ owner = case[1] }, owned)
			h.assert_eq({ answers, server.closes }, { { case[2] }, 1 })
		end
	end)

	h.it("is removed at the server's own time, and stays when it refuses", function()
		local answers, server = ask({ owner = 9 }, disown)
		h.assert_eq({ answers, server.acquired, server.flushes, server.closes }, { { true }, { "CLIPBOARD", 0, 0 }, 1, 1 })
		answers, server = ask({ owner = 9, refuses_owner = true }, disown)
		h.assert_eq({ answers, server.closes }, { { false, "owned" }, 1 })
	end)

	h.it("cannot be asked without FFI, its library, a clock or a display", function()
		for name, changes in pairs({ ffi = { missing = "ffi" }, library = { missing = "library" }, sleep = { missing = "sleep" },
			display = { no_display = true }, declaration = { world = { refuse_cdef = "syntax" } } }) do
			h.assert_eq((ask(changes, owned)), { nil, "unsupported" }, name)
			h.assert_eq((ask(changes, disown)), { false, "unsupported" }, name)
			h.assert_eq((ask(changes, read)), { nil, "unsupported" }, name)
		end
		h.assert_eq((ask({ owner = 9, world = { refuse_cdef = "attempt to redefine 'XFree'" } }, owned)), { true },
			"another module may have declared the same call")
	end)

	h.it("binds the library once", function()
		local answers, _, world = ask({ owner = 9 }, function(stamp)
			stamp.owned()
			return stamp.owned()
		end)
		local first = #world.declared
		h.assert_eq(answers, { true })
		_, _, world = ask({ owner = 9 }, owned)
		h.assert_eq(first, #world.declared)
	end)
end)

h.describe("X11 clipboard timestamp", function()
	h.it("is what the owner answers, read from a window of its own", function()
		local answers, server = ask({ owner = 9, answer_property = 55 }, read)
		h.assert_eq(answers, { 4242 })
		h.assert_eq(server.created, { X11.ROOT, 0, 0, 1, 1, 0, 0, 0 })
		h.assert_eq(server.converted, { "CLIPBOARD", "TIMESTAMP", "ERGOPTI_SELECTION_STAMP", X11.WINDOW, 0 })
		h.assert_eq(server.read, { X11.WINDOW, server.atom("ERGOPTI_SELECTION_STAMP"), 0, 1, 1, 0 })
		h.assert_eq({ server.flushes, server.frees, server.destroyed, server.closes }, { 1, 1, X11.WINDOW, 1 })
		h.assert_eq((ask({ owner = 9, stamp = 4294967296 + 7 }, read)), { 7 }, "a timestamp has 32 bits")
	end)

	h.it("is zero for a clipboard nobody owns", function()
		local answers, server = ask(nil, read)
		h.assert_eq({ answers, server.created, server.closes }, { { 0 }, nil, 1 })
	end)

	h.it("is awaited in short steps for the caller's time and no longer", function()
		local answers, server, world = ask({ owner = 9, silent_polls = 2 }, read)
		h.assert_eq({ answers, world.naps, server.polls }, { { 4242 }, { 0.002, 0.002 }, 3 })
		answers, server, world = ask({ owner = 9, silent_polls = 100 }, read)
		h.assert_eq({ answers, server.destroyed, server.closes }, { { nil, "unreadable" }, X11.WINDOW, 1 })
		h.assert_true(#world.naps >= 5 and #world.naps <= 6, tostring(#world.naps))
		answers, server = ask({ owner = 9, silent_polls = 100 }, function(stamp) return stamp.read(0) end)
		h.assert_eq({ answers, server.polls }, { { nil, "unreadable" }, 1 }, "it is always asked once")
	end)

	h.it("is unreadable when the owner refuses or answers something else", function()
		for name, case in pairs({
			refused = { { answer_property = 0 }, 0 }, failed = { { read_status = 1 }, 0 }, empty = { { no_data = true }, 0 },
			bytes = { { stamp_format = 8 }, 1 }, none = { { stamp_count = 0 }, 1 }, clock = { { silent_polls = 1, world = { sleep_fails = true } }, 0 },
		}) do
			case[1].owner = 9
			local answers, server = ask(case[1], read)
			h.assert_eq({ answers, server.frees, server.destroyed, server.closes }, { { nil, "unreadable" }, case[2], X11.WINDOW, 1 }, name)
		end
		h.assert_eq((ask({ owner = 9, stamp_count = 2 }, read)), { 4242 })
	end)
end)
