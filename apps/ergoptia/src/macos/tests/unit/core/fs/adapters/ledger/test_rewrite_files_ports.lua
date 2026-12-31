--- tests/unit/core/fs/adapters/ledger/test_rewrite_files_ports.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite File Ports
--- DESCRIPTION:
--- The bounded reads, the verified stage writes, the flush before publication
--- and the discard of a ledger rewrite. The stage replaces all of a user's
--- statistics, so a write that did not land byte for byte must answer false.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local returns = World.assert_returns
local pack = table.pack
local refuse = World.refuse
local LEDGER, STAGE = LedgerWorld.LEDGER, LedgerWorld.LEDGER .. ".migrating"
local RUNNER = "core.process.adapters.shell_runner"

--- Loads the ports over a task double: `tasks` records each spawned command.
local function with_files(scenario, options)
	options = options or {}
	LedgerWorld.with(function(world, Ledger)
		local tasks = {}
		package.loaded[RUNNER] = { spawn = function(command, arguments, on_exit)
			tasks[#tasks + 1] = { command = command, arguments = arguments, exit = on_exit, starts = 0 }
			if options.no_task then return nil end
			return { start = function()
				tasks[#tasks].starts = tasks[#tasks].starts + 1
				return options.start == nil or options.start
			end }
		end }
		local Files = require("core.fs.adapters.ledger_rewrite_files")
		local idle = { value = true }
		scenario(world, Files.new(LEDGER, function() return idle.value end, options.suffix), tasks, idle, Files, Ledger)
	end, { modules = { "core.fs.adapters.ledger_rewrite_files", RUNNER } })
end


helpers.describe("LedgerRewriteFiles.identity", function()
	helpers.it("names a regular file by device and inode", function()
		with_files(function(world, _, _, _, Files)
			local node = world.nodes[LEDGER]
			returns(pack(Files.identity(LEDGER)), "7:" .. node.ino)
			world.edit(LEDGER, "BASE+")
			returns(pack(Files.identity(LEDGER)), "7:" .. node.ino)
			returns(pack(Files.identity("/w/l")), nil)
			returns(pack(Files.identity("/w/none")), nil)
		end)
	end)
end)


helpers.describe("LedgerRewriteFiles streams", function()
	helpers.it("reads a bounded range, empty at the end, nil on a refusal", function()
		with_files(function(world, files)
			local modes = {}
			world.before.open = function(_, mode) modes[#modes + 1] = mode end
			returns(pack(files.read(0, 2)), "BA")
			returns(pack(files.read(1, 9)), "ASE")
			returns(pack(files.read(4, 2)), "")
			returns(pack(files.read(-1, 2)), nil)
			helpers.assert_eq(modes, { "rb", "rb", "rb", "rb" })
			world.before.seek = refuse(3)
			returns(pack(files.read(1, 2)), nil)
			world.before = {}
			world.nodes[LEDGER] = nil
			returns(pack(files.read(0, 2)), nil)
		end)
	end)

	helpers.it("starts a stage, extends it, and writes a stopped part again", function()
		with_files(function(world, files, _, _, Files)
			helpers.assert_eq({ files.stage, Files.STAGE_SUFFIX }, { STAGE, ".migrating" })
			world.file(STAGE, "left by another rewrite")
			returns(pack(files.write(0, "abc")), true)
			returns(pack(files.write(3, "def")), true)
			helpers.assert_eq(world.bytes(STAGE), "abcdef")
			returns(pack(files.write(3, "DEF")), true)
			helpers.assert_eq(world.bytes(STAGE), "abcDEF")
			returns(pack(files.write(7, "gap")), false)
			helpers.assert_eq(world.bytes(STAGE), "abcDEF")
			helpers.assert_eq(world.take_trace(), "open w+b " .. STAGE .. "\nwrite 3 " .. STAGE .. "\nopen r+b " .. STAGE
				.. "\nwrite 3 " .. STAGE .. "\nopen r+b " .. STAGE .. "\nwrite 3 " .. STAGE .. "\nopen r+b " .. STAGE)
			returns(pack(files.discard()))
			helpers.assert_eq({ world.bytes(STAGE), world.ledger() }, { nil, "BASE" })
			returns(pack(files.write(3, "x")), false)
			helpers.assert_eq(world.bytes(STAGE), nil, "a missing stage is not started in its middle")
			returns(pack(files.write(0, "a")), true)
			returns(pack(files.write(1, "b")), true)
			helpers.assert_eq(world.bytes(STAGE), "ab")
		end)
	end)

	helpers.it("keeps the stage when its stream is refused once", function()
		with_files(function(world, files)
			world.file(STAGE, "abc")
			local opens = 0
			world.before.open = function()
				opens = opens + 1
				if opens == 1 then return world.reply(nil, "Too many open files") end
			end
			returns(pack(files.write(3, "def")), false)
			helpers.assert_eq({ opens, world.bytes(STAGE) }, { 1, "abc" }, "a refused extension must not empty the stage")
			returns(pack(files.write(3, "def")), true)
		end)
	end)

	-- { operation, which call, its answer }: each step of the verified write.
	for _, case in ipairs({
		{ "open", 1, refuse(nil, "denied") }, { "seek", 1, refuse(0) }, { "seek", 2, refuse(2) }, { "seek", 3, refuse(2) },
		{ "write", 1, refuse(nil, "full") }, { "write", 1, refuse(true) }, { "flush", 1, refuse(nil, "full") },
		{ "read", 1, refuse("deX") }, { "read", 1, refuse(nil) }, { "close", 1, refuse(nil, "full") }, { "close", 1, refuse("closed") },
	}) do
		helpers.it("answers false when " .. case[1] .. " " .. case[2] .. " does not confirm the bytes", function()
			with_files(function(world, files)
				world.file(STAGE, "abc")
				local calls = 0
				world.before[case[1]] = function()
					calls = calls + 1
					if calls == case[2] then return case[3]() end
				end
				returns(pack(files.write(3, "def")), false)
				helpers.assert_eq(calls >= case[2], true)
			end)
		end)
	end
end)


local NOT_FLUSHED = "the new ledger could not be flushed to disk"

helpers.describe("LedgerRewriteFiles.publish", function()
	helpers.it("flushes once without blocking, then replaces the ledger", function()
		with_files(function(world, files, tasks, idle)
			world.file(STAGE, "REWRITTEN")
			idle.value = false
			returns(pack(files.publish(4, 9)), "wait")
			helpers.assert_eq(#tasks, 0, "no flush is asked while a batch waits")
			idle.value = true
			returns(pack(files.publish(4, 9)), "wait")
			returns(pack(files.publish(4, 9)), "wait")
			helpers.assert_eq({ #tasks, tasks[1].command, tasks[1].arguments, tasks[1].starts }, { 1, "/bin/sync", {}, 1 })
			helpers.assert_eq(world.ledger(), "BASE")
			tasks[1].exit(0)
			idle.value = false
			returns(pack(files.publish(4, 9)), "wait")
			idle.value = true
			returns(pack(files.publish(4, 9)), "done", nil)
			helpers.assert_eq({ world.ledger(), world.bytes(STAGE), world.log, #tasks }, { "REWRITTEN", nil, {}, 1 })
		end)
	end)

	helpers.it("flushes again when the stage was written after the last flush", function()
		with_files(function(world, files, tasks)
			returns(pack(files.write(0, "REW")), true)
			files.publish(4, 3)
			tasks[1].exit(0)
			returns(pack(files.write(3, "RITTEN")), true)
			returns(pack(files.read_stage(2, 3)), "WRI")
			returns(pack(files.publish(4, 9)), "wait")
			helpers.assert_eq({ #tasks, world.ledger() }, { 2, "BASE" })
			tasks[2].exit(0)
			returns(pack(files.publish(4, 9)), "done", nil)
			helpers.assert_eq(world.ledger(), "REWRITTEN")
		end)
	end)

	helpers.it("replaces nothing when the flush fails, and says why", function()
		with_files(function(world, files, tasks)
			world.file(STAGE, "REWRITTEN")
			files.publish(4, 9)
			tasks[1].exit(1)
			returns(pack(files.publish(4, 9)), nil, NOT_FLUSHED)
			helpers.assert_eq({ world.ledger(), world.bytes(STAGE) }, { "BASE", "REWRITTEN" })
		end)
		for _, options in ipairs({ { no_task = true }, { start = false }, { start = "yes" } }) do
			with_files(function(world, files, tasks)
				world.file(STAGE, "REWRITTEN")
				returns(pack(files.publish(4, 9)), nil, NOT_FLUSHED)
				helpers.assert_eq({ #tasks, world.ledger() }, { 1, "BASE" })
			end, options)
		end
	end)

	helpers.it("passes the refusal of the replacement through", function()
		with_files(function(world, files, tasks)
			world.file(STAGE, "REWRITTEN")
			files.publish(4, 9)
			tasks[1].exit(0)
			returns(pack(files.publish(4, 8)), nil, "stage-not-verified")
			returns(pack(files.publish(3, 9)), "wait", nil)
			helpers.assert_eq(world.ledger(), "BASE")
		end)
	end)

	helpers.it("keeps two rewrites on their own stages", function()
		with_files(function(world, files)
			helpers.assert_eq(files.stage, LEDGER .. ".sealing")
			returns(pack(files.write(0, "abc")), true)
			helpers.assert_eq({ world.bytes(LEDGER .. ".sealing"), world.bytes(STAGE) }, { "abc" })
		end, { suffix = ".sealing" })
	end)
end)

return true
