--- tests/unit/ai/engine/agent/test_connectors_tools_behaviour.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors Tools (Linux)
--- DESCRIPTION:
--- Lists and runs the user's own tools over faked boundaries: what the folder
--- admits, how long a listing is reused, and which operation each tool owns.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("ai.engine.agent.agent")
local Shell = require("core.process.adapters.shell_runner")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local TOOLS_DIR = World.TOOLS_DIR
local TOOL = World.TOOL
local config = World.config
local patched = World.patched
local new_operation = World.new_operation
local with_connectors = World.with_connectors
local fakes = World.fakes





-- =============================
-- =============================
-- ======= 1/ Tools list =======
-- =============================
-- =============================

--- Lists the tools through the shipped folder boundary with a scripted shell.
--- @param script table { mkdir = boolean, find = { ok, output } }
local function listed_through_shell(script, body)
	local seen = { run = {}, find = {}, warnings = {} }
	patched({
		{ Shell, "run", function(command) seen.run[#seen.run + 1] = command; return script.mkdir ~= false end },
		{ Shell, "exec_checked", function(command)
			seen.find[#seen.find + 1] = command
			return script.ok ~= false, script.output or "", script.error
		end },
		{ Logger, "warn", function(_, format, ...) seen.warnings[#seen.warnings + 1] = string.format(format, ...) end },
	}, function()
		local deps = fakes()
		deps.list_executables = nil
		with_connectors(deps, function(Connectors) body(Connectors, seen) end)
	end)
end

helpers.describe("agent connectors: the tools folder", function()
	helpers.it("is created when missing, then only its own executable files are listed", function()
		listed_through_shell({ output = "beta\0alpha\0" }, function(Connectors, seen)
			helpers.assert_eq(Connectors.tools(config()), { "alpha", "beta" })
			helpers.assert_eq(seen.run, { helpers.program("mkdir") .. " -p " .. Shell.quote(TOOLS_DIR) .. " 2>/dev/null" })
			helpers.assert_eq(seen.find, { helpers.program("find") .. " " .. Shell.quote(TOOLS_DIR)
				.. " -mindepth 1 -maxdepth 1 -type f -perm -u+x -printf '%f\\0' 2>/dev/null" })
			helpers.assert_eq(seen.warnings, {})
		end)
	end)

	for _, case in ipairs({
		{ name = "a folder that cannot be created", mkdir = false, output = "a\0",
			reason = "the tools folder could not be created", finds = 0 },
		{ name = "a failed listing", ok = false, output = "a\0", error = "find refused", reason = "find refused", finds = 1 },
		{ name = "a truncated listing", output = "a\0bcd", reason = "the tools listing is incomplete", finds = 1 },
	}) do
		helpers.it("offers nothing after " .. case.name .. ", and says why", function()
			listed_through_shell(case, function(Connectors, seen)
				helpers.assert_eq(Connectors.tools(config()), {})
				helpers.assert_eq(#seen.find, case.finds)
				helpers.assert_eq(seen.warnings, { "The agent's tools could not be listed: " .. case.reason .. "." })
			end)
		end)
	end

	helpers.it("really lists the executable files at the top of the folder, nothing else", function()
		local uv = require("luv")
		local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-tools-XXXXXX"))
		local dir = root .. "/agent_tools"
		local ok, why = xpcall(function()
			local deps = fakes({ tools_dir = function() return dir end })
			deps.list_executables = nil
			with_connectors(deps, function(Connectors)
				helpers.assert_eq(Connectors.tools(config()), {})
				helpers.assert_eq(assert(uv.fs_stat(dir)).type, "directory", "the missing folder is created")
				for name, mode in pairs({ run = 448, plain = 384 }) do
					local file = assert(io.open(dir .. "/" .. name, "wb")); file:close()
					assert(uv.fs_chmod(dir .. "/" .. name, mode))
				end
				assert(uv.fs_mkdir(dir .. "/sub", 448))
				local file = assert(io.open(dir .. "/sub/nested", "wb")); file:close()
				assert(uv.fs_chmod(dir .. "/sub/nested", 448))
				Connectors.refresh_tools()
				helpers.assert_eq(Connectors.tools(config()), { "run" })
			end)
		end, debug.traceback)
		os.execute("rm -rf -- " .. Shell.quote(root))
		if not ok then error(why, 0) end
	end)

	helpers.it("comes from the configuration folder's agent_tools", function()
		local asked, listed = {}, {}
		local paths = package.loaded["settings.engine.paths"]
		package.loaded["settings.engine.paths"] = { config = function(leaf)
			asked[#asked + 1] = leaf; return "/cfg/" .. leaf
		end }
		local ok, why = xpcall(function()
			local deps = fakes({ list_executables = function(dir) listed[#listed + 1] = dir; return {} end })
			deps.tools_dir = nil
			with_connectors(deps, function(Connectors) Connectors.tools(config()) end)
		end, debug.traceback)
		package.loaded["settings.engine.paths"] = paths
		if not ok then error(why, 0) end
		helpers.assert_eq(asked, { "agent_tools" })
		helpers.assert_eq(listed, { "/cfg/agent_tools" })
	end)
end)

helpers.describe("agent connectors: the tools folder: listing age", function()
	helpers.it("ages against the wall clock: kept for 599 s, read again at 600 s", function()
		local now = 1000
		patched({ { os, "time", function() return now end } }, function()
			local deps, world = fakes()
			deps.clock = nil
			with_connectors(deps, function(Connectors)
				Connectors.tools(config())
				now = 1599
				Connectors.tools(config())
				helpers.assert_eq(world.listed, 1)
				now = 1600
				Connectors.tools(config())
				helpers.assert_eq(world.listed, 2)
			end)
		end)
	end)

	helpers.it("keeps plain names only, up to exactly max_tools", function()
		local deps = fakes({ list_executables = function()
			return { ".", "..", "a\nb", "a/b", "", ".hidden", "a", "b", "c" }
		end })
		with_connectors(deps, function(Connectors)
			helpers.assert_eq(Connectors.tools({ max_tools = 3 }), { ".hidden", "a", "b" })
			Connectors.refresh_tools()
			helpers.assert_eq(Connectors.tools({ max_tools = 9 }), { ".hidden", "a", "b", "c" })
		end)
	end)

	helpers.it("ignores an entry which is not a name", function()
		local names = { 7 }
		local deps = fakes({ list_executables = function() return names end })
		with_connectors(deps, function(Connectors)
			helpers.assert_eq(Connectors.tools(config()), {})
		end)
	end)

	helpers.it("warns once about names which are not UTF-8", function()
		local warnings = {}
		patched({ { Logger, "warn", function(_, message) warnings[#warnings + 1] = message end } }, function()
			local deps = fakes({ list_executables = function() return { "ok", "bad\255", "worse\254" } end })
			with_connectors(deps, function(Connectors)
				helpers.assert_eq(Connectors.tools(config()), { "ok" })
			end)
		end)
		helpers.assert_eq(warnings, { "Agent tools with invalid UTF-8 filenames were ignored." })
	end)

	helpers.it("hands every caller its own copy, on the first read and from the cache", function()
		with_connectors((fakes()), function(Connectors)
			local first = Connectors.tools(config())
			first[1] = "changed"
			local second = Connectors.tools(config())
			helpers.assert_eq(second, { "tool" })
			second[1] = "changed"
			helpers.assert_eq(Connectors.tools(config()), { "tool" })
		end)
	end)

	helpers.it("runs a tool only while a fresh listing still names it", function()
		local names = { "tool" }
		local deps, world = fakes()
		deps.list_executables = function() return names end
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.tools(config())
			names = {}
			helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
			helpers.assert_eq(#world.tools, 0)
			helpers.assert_eq(outcomes, { { ok = false, reason = "the tool is no longer in the tools folder" } })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Running tools =======
-- ================================
-- ================================

helpers.describe("agent connectors: one owned tool", function()
	helpers.it("has a 120 s deadline and an owner of its own, authorised only while it lives", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), TOOL, done)
			Connectors.run(config(), TOOL, done)
			local first, second = world.tools[1].options, world.tools[2].options
			helpers.assert_eq(first.timeout_ms, 120000)
			helpers.assert_eq(first.owner:sub(1, 16), "agent_connector:")
			helpers.assert_true(first.owner ~= second.owner)
			helpers.assert_eq(first.authorized(), true)
			world.tools[1].operation.answer({ ok = true, code = 0 })
			world.tools[1].operation.close()
			helpers.assert_eq(first.authorized(), false, "a retired tool is no longer authorised")
			helpers.assert_eq(second.authorized(), true)
			Connectors.shutdown()
			helpers.assert_eq(second.authorized(), false, "nothing is authorised once stopping")
		end)
	end)

	for _, case in ipairs({
		{ name = "an exit status", result = { ok = false, code = 3 }, reason = "the tool failed: exit code 3" },
		{ name = "a named error", result = { ok = false, code = 3, error = "boom" }, reason = "the tool failed: boom" },
		{ name = "a truthy ok", result = { ok = 1, code = 0 }, reason = "the tool failed: exit code 0" },
		{ name = "a bare answer", result = "gone", reason = "the tool failed: gone" },
	}) do
		helpers.it("reports " .. case.name .. " as a failure with its reason", function()
			local deps, world = fakes()
			with_connectors(deps, function(Connectors, outcomes, done)
				Connectors.run(config(), TOOL, done)
				world.tools[1].operation.answer(case.result)
				world.tools[1].operation.close()
				helpers.assert_eq(outcomes, { { ok = false, reason = case.reason } })
			end)
		end)
	end

	helpers.it("retains a tool whose settlement check throws", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), TOOL, done)
			local operation = world.tools[1].operation
			operation.check_throws = true
			operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(outcomes, {})
			helpers.assert_eq(Connectors.shutdown(), false)
			operation.check_throws = false
			operation.close()
			helpers.assert_true(Connectors.shutdown())
		end)
	end)

	helpers.it("logs a completion callback which raises, without raising itself", function()
		local errors = {}
		patched({ { Logger, "error", function(_, message) errors[#errors + 1] = message end } }, function()
			local deps, world = fakes()
			with_connectors(deps, function(Connectors)
				local calls = 0
				Connectors.run(config(), TOOL, function() calls = calls + 1; error("caller bug") end)
				world.tools[1].operation.answer({ ok = true, code = 0 })
				world.tools[1].operation.close()
				helpers.assert_eq(calls, 1)
				helpers.assert_true(Connectors.shutdown())
			end)
		end)
		helpers.assert_eq(errors, { "Agent connector completion callback failed." })
	end)

	helpers.it("says why a refused tool did not start, and keeps nothing", function()
		local deps = fakes({ run_tool = function() return nil, "no slot" end })
		with_connectors(deps, function(Connectors, outcomes, done)
			helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
			helpers.assert_eq(outcomes, { { ok = false, reason = "the tool could not start: no slot" } })
			helpers.assert_true(Connectors.shutdown())
		end)
	end)
end)

helpers.describe("agent connectors: one owned tool: unusable operations", function()
	for _, case in ipairs({
		{ name = "no cancel", shape = function(operation) operation.cancel = nil end },
		{ name = "no settlement check", shape = function(operation) operation.is_settled = nil end },
		{ name = "no subscription", shape = function(operation) operation.on_settled = nil end },
		{ name = "a refused subscription", shape = function(operation)
			local subscribe = operation.on_settled
			operation.on_settled = function(self, listener) subscribe(self, listener); return false end
		end },
		{ name = "a raising subscription", shape = function(operation)
			operation.on_settled = function() error("refused") end
		end },
	}) do
		helpers.it("never reports a tool with " .. case.name .. " as started or retired", function()
			local deps, world = fakes()
			world.shape = case.shape
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
				local operation = world.tools[1].operation
				operation.answer({ ok = true, code = 0 })
				operation.close()
				helpers.assert_eq(outcomes, {})
				helpers.assert_eq(Connectors.shutdown(), false)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "did not start", shape = function(operation) operation.started = false end },
		{ name = "started with an error", shape = function(operation) operation.error = "exec refused" end },
	}) do
		helpers.it("answers false for a tool which " .. case.name, function()
			local deps, world = fakes()
			world.shape = case.shape
			with_connectors(deps, function(Connectors, _, done)
				helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
				world.tools[1].operation.close()
			end)
		end)
	end

	helpers.it("publishes once when the result and the close both report a settled process", function()
		-- The owned backend marks itself settled, answers, then tells its listeners.
		local world
		local deps = fakes({ run_tool = function(_, _, _, callback)
			local listeners, done_flag = {}, false
			local operation = { started = true }
			function operation:cancel() return true end
			function operation:is_settled() return done_flag end
			function operation:on_settled(listener) listeners[#listeners + 1] = listener; return true end
			function operation.finish()
				done_flag = true
				callback({ ok = true, code = 0 })
				for _, listener in ipairs(listeners) do listener() end
			end
			world = operation
			return operation
		end })
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), TOOL, done)
			world.finish()
			helpers.assert_eq(outcomes, { { ok = true } })
		end)
	end)
end)

helpers.describe("agent connectors: one owned tool: closed operations", function()
	helpers.it("retires on its own an operation which closed before it was returned", function()
		local deps = fakes({ run_tool = function(_, _, _, callback)
			local operation = new_operation(callback)
			operation.answer({ ok = true, code = 0 })
			operation.close()
			return operation -- its subscription never calls back
		end })
		with_connectors(deps, function(Connectors, outcomes, done)
			helpers.assert_true(Connectors.run(config(), TOOL, done))
			helpers.assert_eq(outcomes, { { ok = true } })
			helpers.assert_true(Connectors.shutdown())
		end)
	end)

	helpers.it("cancels a tool returned after a stop, and retires it at the next shutdown", function()
		local operation
		local Connectors
		local deps = fakes({ run_tool = function(_, _, _, callback)
			Connectors.shutdown()
			operation = new_operation(callback)
			return operation
		end })
		with_connectors(deps, function(module, _, done)
			Connectors = module
			helpers.assert_eq(module.run(config(), TOOL, done), false)
			helpers.assert_true(operation.cancels >= 1)
			operation.close()
			helpers.assert_true(module.shutdown())
		end)
	end)

	helpers.it("retires a tool whose close its subscription never announced", function()
		local deps, world = fakes()
		world.shape = function(operation) operation.on_settled = function() return true end end
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), TOOL, done)
			world.tools[1].operation.close()
			helpers.assert_true(Connectors.shutdown())
			helpers.assert_eq(outcomes, {})
		end)
	end)
end)
