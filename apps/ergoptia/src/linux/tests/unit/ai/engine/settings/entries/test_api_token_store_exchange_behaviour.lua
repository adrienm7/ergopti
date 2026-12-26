--- tests/unit/ai/engine/settings/entries/test_api_token_store_exchange_behaviour.lua

--- ==============================================================================
--- MODULE: API Token Store Exchange Behaviour
--- DESCRIPTION:
--- Revisions, references and every failure of the exchange with secret-tool:
--- each one is a refusal that leaves no result file behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.token_store_world")

local UNAVAILABLE_FILES = "secret-tool result files are unavailable"

--- Stores one key in a world a case broke, and returns the refusal.
local function refused(break_world)
	local world = World.new_world()
	break_world(world)
	local reference, reason
	World.with_store(world, function(store) reference, reason = store.store("entry", "key") end)
	helpers.assert_eq(reference, nil)
	return reason, world
end

helpers.describe("api_token_store: references and revisions", function()
	helpers.it("names a stored item by a 16 byte random revision and feeds the key on standard input", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			local reference, reason = store.store("entry", "csk-CANARY")
			helpers.assert_eq(reason, nil)
			helpers.assert_eq(reference, World.REFERENCE)
			helpers.assert_eq(world.random_sizes[1], 16)
			helpers.assert_eq(world.written[1], "csk-CANARY")
			local command = world.commands[1].command
			helpers.assert_eq(world.commands[1].mode, "w")
			helpers.assert_eq(command:find("CANARY", 1, true), nil)
			helpers.assert_true(command:find("<" .. World.TOOL_PATH .. "> <store>", 1, true) == 1, command)
			helpers.assert_true(command:find("<api_key> <entry#" .. World.HEX .. ">", 1, true) ~= nil, command)
			helpers.assert_true(command:find(">/dev/null 2></fake/tmp/dir/stderr>", 1, true) ~= nil, command)
			helpers.assert_eq(store.APPLICATION_ATTRIBUTES[1], "application")
			helpers.assert_true(command:find("<application> <" .. store.APPLICATION_ATTRIBUTES[2] .. ">", 1, true) ~= nil)
			helpers.assert_eq(#world.removed, 2)
			helpers.assert_eq(world.rmdirs[1], "/fake/tmp/dir")
		end)
	end)

	helpers.it("refuses to store without a secure random source, and runs nothing", function()
		local cases = {
			function(world) world.uv.random = nil end,
			function(world) world.uv = "not a table" end,
			function(world) world.uv.random = function() return "short" end end,
			function(world) world.uv.random = function() error("no entropy") end end,
		}
		for index, break_random in ipairs(cases) do
			local world = World.new_world()
			break_random(world)
			World.with_store(world, function(store)
				local called, reference, reason = pcall(store.store, "entry", "key")
				helpers.assert_eq(called, true, "case " .. index)
				helpers.assert_eq(reference, nil, "case " .. index)
				helpers.assert_eq(reason, "secure random revision unavailable", "case " .. index)
				helpers.assert_eq(#world.commands, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("accepts as a reference only a prefixed string that names something", function()
		World.with_store(World.new_world(), function(store)
			helpers.assert_eq(store.is_reference("secret-service:x"), true)
			helpers.assert_eq(store.is_reference("secret-service:"), false)
			helpers.assert_eq(store.is_reference("plain-key-that-is-long-enough"), false)
			helpers.assert_eq(store.is_reference(nil), false)
		end)
	end)

	helpers.it("refuses a missing id or key without touching the service", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			for _, case in ipairs({ { 7, "key" }, { "", "key" }, { "entry", 7 }, { "entry", "" } }) do
				local reference, reason = store.store(case[1], case[2])
				helpers.assert_eq(reference, nil)
				helpers.assert_eq(reason, "an entry id and a key are required")
			end
			helpers.assert_eq(#world.commands, 0)
			helpers.assert_eq(#world.has, 0)
		end)
	end)

	helpers.it("stores a key of exactly the input capacity and refuses one byte more", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			helpers.assert_true(store.store("entry", string.rep("k", 8192)) ~= nil)
			local reference, reason = store.store("entry", string.rep("k", 8193))
			helpers.assert_eq(reference, nil)
			helpers.assert_eq(reason, "API key exceeds secret-tool input capacity")
			helpers.assert_eq(#world.commands, 1)
		end)
	end)
end)

helpers.describe("api_token_store: a failed exchange is a refusal", function()
	helpers.it("says so when no private result directory can be made", function()
		local reason, world = refused(function(world) world.uv.fs_mkdtemp = function() return nil end end)
		helpers.assert_eq(reason, "secret-tool result directory unavailable")
		helpers.assert_eq(#world.commands, 0)
	end)

	helpers.it("runs nothing and leaves no file when a result file cannot be reserved", function()
		local breakers = {
			{ removed = 0, open = function() return nil, nil, nil, function() return true end end },
			{ removed = 0, open = function() error("exists") end },
			{ removed = 2, close = function() return false end },
			{ removed = 2, close = function() error("close failed") end },
			{ removed = 0, no_remove = true, close = function() return true end },
		}
		for index, case in ipairs(breakers) do
			local removed = 0
			local reason, world = refused(function(world)
				world.open = case.open or function()
					local remove = function() removed = removed + 1 return true end
					if case.no_remove then remove = nil end
					return { close = case.close }, nil, nil, remove
				end
			end)
			helpers.assert_eq(reason, UNAVAILABLE_FILES, "case " .. index)
			helpers.assert_eq(#world.commands, 0, "case " .. index)
			helpers.assert_eq(removed, case.removed, "case " .. index)
			helpers.assert_eq(#world.rmdirs, 1, "case " .. index)
		end
	end)

	helpers.it("removes the one reserved file when the other cannot be reserved", function()
		for _, failing in ipairs({ "/stderr", "/status" }) do
			local removed = {}
			local reason, world = refused(function(world)
				world.open = function(path)
					if path:sub(-#failing) == failing then return nil end
					return { close = function() return true end }, nil, nil,
						function() removed[#removed + 1] = path return true end
				end
			end)
			helpers.assert_eq(reason, UNAVAILABLE_FILES)
			helpers.assert_eq(#removed, 1, failing)
			helpers.assert_true(removed[1]:sub(-#failing) ~= failing)
			helpers.assert_eq(#world.commands, 0)
		end
	end)

	helpers.it("removes both files and the directory when the shell cannot start", function()
		for _, popen in ipairs({ function() return nil end, function() error("no shell") end }) do
			local reason, world = refused(function(world) world.popen = popen end)
			helpers.assert_eq(reason, "the shell could not be started")
			helpers.assert_eq(#world.removed, 2)
			helpers.assert_eq(#world.rmdirs, 1)
		end
	end)
end)

helpers.describe("api_token_store: a failed exchange is a refusal (part 2)", function()
	helpers.it("never reports success when the pipe or a result file fails", function()
		local function pipe_with(write, close)
			return function() return { write = write, close = close } end
		end
		local function good_write(pipe) return pipe end
		local function good_close() return true end
		local cases = {
			function(world) world.popen = pipe_with(function() return nil end, good_close) end,
			function(world) world.popen = pipe_with(function() return "text" end, good_close) end,
			function(world) world.popen = pipe_with(function() error("epipe") end, good_close) end,
			function(world) world.popen = pipe_with(good_write, function() return false end) end,
			function(world) world.popen = pipe_with(good_write, function() error("close") end) end,
			function(world) world.uv.fs_rmdir = function() return nil end end,
			function(world)
				world.read = function(path)
					if path:match("/status$") then return "0", "error" end
					return "", "ok"
				end
			end,
			function(world)
				world.read = function(path)
					if path:match("/stderr$") then return nil, "error" end
					return "0", "ok"
				end
			end,
			function(world)
				world.open = function()
					return { close = function() return true end }, nil, nil, function() return false end
				end
			end,
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(refused(case), UNAVAILABLE_FILES, "case " .. index)
		end
	end)

	helpers.it("accepts a pipe that acknowledges a write with true", function()
		local world = World.new_world()
		world.popen = function()
			return { write = function() return true end, close = function() return true end }
		end
		World.with_store(world, function(store) helpers.assert_eq(store.store("entry", "key"), World.REFERENCE) end)
	end)

	helpers.it("reports the tool's message on one line, or its exit status when it said nothing", function()
		helpers.assert_eq(refused(function(world)
			world.status, world.stderr = "1", "  cannot\n\treach   the service \n"
		end), "cannot reach the service")
		helpers.assert_eq(refused(function(world) world.status = "3" end), "exit status 3")
	end)

	helpers.it("turns a backend that raises into a refusal", function()
		World.with_store(World.new_world(), function(store)
			store._set_backend_for_test({
				unavailable = function() return nil end,
				store = function() error("backend boom") end,
				clear = function() error("backend boom") end,
			})
			local reference, reason = store.store("entry", "key")
			helpers.assert_eq(reference, nil)
			helpers.assert_true(reason:find("backend boom", 1, true) ~= nil, reason)
			local cleared, why = store.clear(World.REFERENCE)
			helpers.assert_eq(cleared, false)
			helpers.assert_true(why:find("backend boom", 1, true) ~= nil, why)
		end)
	end)
end)

helpers.describe("api_token_store: a failed exchange is a refusal (part 3)", function()
	helpers.it("names the package to install when secret-tool is not trusted-installed", function()
		local world = World.new_world()
		world.has_command = function(name, trusted)
			world.has[#world.has + 1] = { name = name, trusted = trusted }
			return false
		end
		World.with_store(world, function(store)
			local reference, reason = store.store("entry", "key")
			helpers.assert_eq(reference, nil)
			helpers.assert_eq(reason, store.TOOL_MISSING)
			helpers.assert_eq(world.has[1].name, "secret-tool")
			helpers.assert_eq(world.has[1].trusted, true)
			local tokens, reasons = store.lookup_many({ World.REFERENCE, "secret-service:other#1" })
			helpers.assert_eq(next(tokens), nil)
			helpers.assert_eq(reasons[World.REFERENCE], store.TOOL_MISSING)
			helpers.assert_eq(reasons["secret-service:other#1"], store.TOOL_MISSING)
			local cleared, why = store.clear(World.REFERENCE)
			helpers.assert_eq(cleared, false)
			helpers.assert_eq(why, store.TOOL_MISSING)
			local async_reason, async_cleared, async_why
			store.store_async("entry", "key", 10, function(_, text) async_reason = text end)
			store.clear_async(World.REFERENCE, 10, function(ok, text) async_cleared, async_why = ok, text end)
			helpers.assert_eq(async_reason, store.TOOL_MISSING)
			helpers.assert_eq(async_cleared, false)
			helpers.assert_eq(async_why, store.TOOL_MISSING)
			helpers.assert_eq(#world.commands, 0)
		end, true)
	end)
end)
