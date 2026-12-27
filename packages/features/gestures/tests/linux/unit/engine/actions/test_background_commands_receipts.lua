--- tests/unit/gestures/engine/actions/test_background_commands_receipts.lua

--- ==============================================================================
--- MODULE: Observed background command receipts
--- DESCRIPTION:
--- What the collector trusts and repeats from the receipt files: no two daemons
--- share a receipt name, a receipt left by a dead daemon is never a result, and a damaged receipt puts a bounded text in the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "gestures.engine.background_commands"

--- Runs a case with its own result folder, a shell that starts nothing and a
--- chosen process id.
--- @param body function body(world) `world.load()` returns a fresh runner.
local function in_world(body)
	local uv = require("luv")
	local saved_env = os.getenv("XDG_RUNTIME_DIR")
	local saved_loop, cached = package.loaded["core.events.loop"], package.loaded[MODULE]
	local execute, getpid = os.execute, uv.os_getpid
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-receipts-XXXXXX"))
	uv.os_setenv("XDG_RUNTIME_DIR", root)
	local world = { commands = {}, errors = {}, pid = 1 }
	package.loaded["core.events.loop"] = { defer = function() return true end }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	os.execute = function(command)
		world.commands[#world.commands + 1] = command
		return true
	end
	uv.os_getpid = function() return world.pid end
	function world.load()
		return helpers.load_module_with_dependency(MODULE, "core.logger.engine.shim", logger)
	end
	--- @return string The path, without extension, of one started command's receipts.
	function world.prefix(index)
		return assert(world.commands[index]:match("'([^']*)%.status'"), "no status path")
	end
	local ok, failure = pcall(body, world)
	os.execute, uv.os_getpid = execute, getpid
	if saved_env then uv.os_setenv("XDG_RUNTIME_DIR", saved_env) else uv.os_unsetenv("XDG_RUNTIME_DIR") end
	package.loaded["core.events.loop"], package.loaded[MODULE] = saved_loop, cached
	execute("/bin/rm -rf '" .. root .. "'")
	if not ok then error(failure, 0) end
end

helpers.describe("Background command receipts", function()
	helpers.it("never gives two daemons the same receipt name", function()
		in_world(function(world)
			local first = world.load()
			for _ = 1, 23 do first.run("true", "first") end
			world.pid = 12
			local second = world.load()
			for _ = 1, 3 do second.run("true", "second") end
			local seen = {}
			for index = 1, #world.commands do
				local prefix = world.prefix(index)
				helpers.assert_eq(seen[prefix], nil, "one receipt name for two commands")
				seen[prefix] = true
			end
		end)
	end)

	helpers.it("does not take an earlier daemon's receipt for its own command", function()
		in_world(function(world)
			local probe = world.load()
			probe.run("true", "probe")
			local prefix = world.prefix(1)
			-- A daemon that died before collecting left this; process ids come back.
			local handle = assert(io.open(prefix .. ".status", "wb"))
			handle:write("7")
			handle:close()
			local runner = world.load()
			runner.run("true", "fresh")
			runner._collect_now()
			helpers.assert_eq(runner.pending_count(), 1)
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("repeats at most sixteen bytes of a damaged status receipt", function()
		in_world(function(world)
			local runner = world.load()
			runner.run("true", "damaged")
			local handle = assert(io.open(world.prefix(1) .. ".status", "wb"))
			handle:write("0123456789abcdefTAIL")
			handle:close()
			runner._collect_now()
			helpers.assert_contains(world.errors[1], "(exit 0123456789abcdef)")
		end)
	end)
end)
