--- tests/unit/metrics/adapters/test_transfer_host_ports.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Host Ports
--- DESCRIPTION:
--- What each macOS port of the transfer service answers when a program fails,
--- a folder is not its own or a dialog is refused, so a failed copy is never
--- reported as done and only a work folder is ever removed.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "metrics.adapters.transfer_host", "core.logger.engine.logger", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "settings.engine.paths", "core.crypto.engine.random_source",
	"metrics.engine.transfer.transfer_service", "core.fs.engine.file_head", "core.fs.engine.dir",
	"core.ui.engine.dialog_util", "core.ui.adapters.file_panel", "clipboard.adapters.clipboard",
	"core.i18n.engine.i18n", "metrics.engine.privacy.vault" }

--- Replaces the native ports and hands the body the host's own port table.
local function with_host(body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { commands = {}, errors = {}, warnings = {}, succeed = true, vault_absent = false,
			ticks = 0, copies = 0, task_starts = true, exit = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) table.insert(world.errors, string.format(format, ...)) end
		logger.warn = function(_, format, ...) table.insert(world.warnings, string.format(format, ...)) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = {
			write = function() return world.write_answer end,
			directory_status = function() return world.status end,
		}
		package.loaded["core.process.adapters.shell_runner"] = {
			exec_checked = function(command)
				table.insert(world.commands, command)
				return world.succeed and "" or nil
			end,
			spawn = function(executable, argv, done)
				world.spawned = { executable, argv }
				return { start = function()
					if not world.task_starts then return false end
					done(world.exit, "out", "why it failed")
					return true
				end }
			end,
		}
		package.loaded["settings.engine.paths"] = { cache_dir = function() return "/cache" end,
			metrics_dir = function() return "/metrics" end, get_config_dir = function() return "/config/" end }
		package.loaded["core.crypto.engine.random_source"] = { bytes = function(count)
			world.bytes = count
			return world.random
		end }
		package.loaded["core.fs.engine.dir"] = { entries = function() return { "a" } end,
			try_entries = function() return { "a" }, world.listed end }
		package.loaded["metrics.engine.transfer.transfer_service"] = { owner = function(build)
			world.build = build
			return {
				vault_absent = function() return world.vault_absent end,
				service = function()
					return { keeper = { tick = function() world.ticks = world.ticks + 1 end },
						backup = { daily = function() world.copies = world.copies + 1 end } }
				end,
			}
		end }
		local Host = helpers.load_with_stubs("metrics.adapters.transfer_host")
		body(world.build(function() end), world, Host)
	end)
end

helpers.describe("work folders a killed process left", function()
	helpers.it("are removed at the first attach, and nothing else is", function()
		with_host(function(_, world, Host)
			world.status = "present"
			package.loaded["core.fs.engine.dir"].entries = function(folder)
				helpers.assert_eq(folder, "/cache")
				return { "transfer-00ff", "db.sqlite", "not-transfer-1" }
			end
			Host.attach({})
			helpers.assert_eq(#world.commands, 1)
			helpers.assert_true(world.commands[1]:find("/bin/rm -rf", 1, true) ~= nil)
			helpers.assert_true(world.commands[1]:find("/cache/transfer-00ff", 1, true) ~= nil)
			Host.attach({})
			helpers.assert_eq(#world.commands, 1, "a folder made since then may be in use")
		end)
	end)
end)

helpers.describe("transfer host programs", function()
	helpers.it("answers each step's success and names a failure's own words", function()
		with_host(function(ports, world)
			local answers = {}
			local function done(ok, out) table.insert(answers, { ok, out }) end
			ports.run("script", { "a", "b" }, done)
			helpers.assert_eq(world.spawned, { "/bin/sh", { "-c", "script", "sh", "a", "b" } })
			helpers.assert_eq(#world.errors, 0)
			world.exit = 1
			ports.run("script", {}, done)
			helpers.assert_true(world.errors[1]:find("why it failed", 1, true) ~= nil)
			world.task_starts = false
			ports.run("script", {}, done)
			helpers.assert_eq(answers, { { true, "out" }, { false, "out" }, { false, "" } })
			helpers.assert_eq(#world.errors, 2)
		end)
	end)

	helpers.it("answers the program paths and refuses an unknown one", function()
		with_host(function(ports, _, Host)
			helpers.assert_eq(ports.tool("gzip"), "/usr/bin/gzip")
			helpers.assert_eq(Host.PROGRAMS.gzip, "/usr/bin/gzip")
			helpers.assert_eq(pcall(ports.tool, "curl"), false)
		end)
	end)
end)

helpers.describe("transfer host files", function()
	helpers.it("makes a private work folder, or none at all", function()
		with_host(function(ports, world)
			helpers.assert_nil(ports.work_folder(), "no random name, no folder")
			helpers.assert_eq(#world.commands, 0)
			world.random = "\1\171"
			helpers.assert_eq(ports.work_folder(), "/cache/transfer-01ab")
			helpers.assert_eq(world.bytes, 8)
			helpers.assert_eq(world.commands[1], "/bin/mkdir -p '/cache' && /bin/mkdir -m 700 '/cache/transfer-01ab'")
			helpers.assert_eq(ports.make_folder("/cache/transfer-01ab/files"), true, "a silent success is one")
			helpers.assert_eq(world.commands[2], "/bin/mkdir -m 700 '/cache/transfer-01ab/files'")
			world.succeed = false
			helpers.assert_nil(ports.work_folder())
			helpers.assert_eq(ports.make_folder("/cache/transfer-01ab/files"), false)
		end)
	end)

	helpers.it("removes its own work folders only, and says when it cannot", function()
		with_host(function(ports, world)
			for _, foreign in ipairs({ "/metrics", "/cache", "/cache/other", "/tmp/transfer-1" }) do
				helpers.assert_eq(pcall(ports.remove_work, foreign), false, foreign)
			end
			helpers.assert_eq(#world.commands, 0)
			ports.remove_work("/cache/transfer-1")
			helpers.assert_eq(world.commands, { "/bin/rm -rf '/cache/transfer-1'" })
			helpers.assert_eq(#world.warnings, 0)
			world.succeed = false
			ports.remove_work("/cache/transfer-1")
			helpers.assert_eq(#world.warnings, 1)
		end)
	end)

	helpers.it("answers a write, a size and a listing from the file system", function()
		with_host(function(ports, world)
			world.write_answer = nil
			helpers.assert_eq(ports.write("/x", "text"), false)
			world.write_answer = true
			helpers.assert_eq(ports.write("/x", "text"), true)
			local previous = hs.fs.attributes
			local answer
			hs.fs.attributes = function() return answer end
			local ok, err = pcall(function()
				helpers.assert_nil(ports.size("/x"))
				answer = { mode = "directory", size = 96 }
				helpers.assert_nil(ports.size("/x"))
				answer = { mode = "file", size = 7 }
				helpers.assert_eq(ports.size("/x"), 7)
			end)
			hs.fs.attributes = previous
			if not ok then error(err, 0) end
			for _, case in ipairs({ { "absent", nil, {}, true }, { "error", nil, {}, false },
				{ "present", true, { "a" }, true }, { "present", false, { "a" }, false } }) do
				world.status, world.listed = case[1], case[2]
				helpers.assert_eq({ ports.list("/x") }, { case[3], case[4] }, "a refused folder is no empty one")
			end
		end)
	end)
end)

helpers.describe("transfer host daily upkeep and dialogs", function()
	helpers.it("copies each day only once a vault exists", function()
		with_host(function(_, world, Host)
			world.vault_absent = true
			Host.maintain()
			helpers.assert_eq({ world.ticks, world.copies }, { 1, 0 })
			world.vault_absent = false
			Host.maintain()
			helpers.assert_eq({ world.ticks, world.copies }, { 2, 1 })
		end)
	end)

	helpers.it("answers a confirmation and a typed text only on OK", function()
		with_host(function(_, world)
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
			package.loaded["core.ui.engine.dialog_util"] = {
				block_alert = function() return world.button end,
				text_prompt = function() return world.button, "typed" end,
			}
			package.loaded["clipboard.adapters.clipboard"] = { write_transient = function() return false end }
			-- The dialog modules are read when the port table is built
			local rebuilt = world.build(function() end).dialogs
			local answers = {}
			for _, button in ipairs({ "common.ok", "common.cancel" }) do
				world.button = button
				rebuilt.confirm("t", "b", function(yes) table.insert(answers, yes) end)
				rebuilt.ask("t", "q", function(text) table.insert(answers, text or "none") end)
			end
			helpers.assert_eq(answers, { true, "typed", false, "none" })
			rebuilt.copy("secret")
			helpers.assert_eq(#world.errors, 1, "a refused clipboard is reported")
			helpers.assert_nil(world.errors[1]:find("secret", 1, true))
		end)
	end)
end)
